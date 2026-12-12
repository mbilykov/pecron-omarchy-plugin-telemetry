"""Connecting a station from the panel, signing in to the cloud and out, and
forgetting it. See docs/02-onboarding.md."""

import ipaddress
import json
import os
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor

from .bluetooth import bluetooth_address, find_bluetooth
from .cloud import cloud_cache_path
from .common import progress, session_lock, vendored
from .config import load_yaml, read_yaml, transport_mode, update_config, write_config
from .discovery import find_station, gateway_mac, search_reset
from .errors import BridgeError, NotConfigured, SetupError, StoreError
from .readings import region_grid
from .station import Station
from .store import (
    CLOUD_SECRETS,
    SECRET_FIELDS,
    SESSION_KIND,
    SESSION_OWNER,
    UNLOCK_TIMEOUT,
    SecretService,
    device_id,
    helper,
    new_store,
    save_secrets,
    saved_store,
    stores,
)
from .tsl import fault_labels, product_properties, with_option_names

# Requests in flight while matching a device key against the product catalog.
CATALOG_WORKERS = 8


def text_field(request, key):
    value = request.get(key)
    return value.strip() if isinstance(value, str) else ""


def cloud_call(function, *args):
    """Call the cloud API, turning a network failure into a setup error."""
    try:
        return function(*args)
    except (urllib.error.URLError, TimeoutError, ConnectionError) as error:
        raise SetupError("network", "cannot reach the Pecron cloud; check the internet connection") from error


def account_devices(devices):
    return [
        {"name": d.get("name") or d["device_key"], "device_key": d["device_key"], "product_key": d["product_key"]}
        for d in devices
    ]


def set_ip_mode(config_path, mode):
    if not os.path.exists(config_path):
        raise NotConfigured("no station connected yet")
    changes = {"lan_ip_mode": mode}
    if mode == "auto":
        search_reset()
    update_config(config_path, **changes)
    return {"ok": True, "lan_ip_mode": mode}


def set_transport(config_path, mode):
    """Save the transport mode, looking the Bluetooth address up when it is
    needed and not saved yet."""
    if not os.path.exists(config_path):
        raise NotConfigured("no station connected yet")
    device = read_yaml(load_yaml(), config_path)
    changes = {"transport": mode}
    if mode == "cloud" and not device.get("cloud"):
        raise BridgeError("not signed in to the cloud; sign in first")
    if mode in ("auto", "bluetooth") and not device.get("ble_address"):
        found = find_bluetooth(device.get("device_key"))
        if found:
            changes["ble_address"], changes["ble_address_type"] = found
        elif mode == "bluetooth":
            raise BridgeError("station not found over Bluetooth; is it on and nearby?")
    if mode == "wifi" and not device.get("lan_ip"):
        raise BridgeError("no IP saved for this station; connect it over Wi-Fi first")
    update_config(config_path, **changes)
    return {
        "ok": True,
        "transport_mode": mode,
        "bluetooth": bool(changes.get("ble_address") or device.get("ble_address")),
        "cloud": bool(device.get("cloud")),
    }


class Setup:
    """The panel's sign-in, one step per bridge run."""

    def __init__(self, config_path):
        self.config_path = config_path
        self.cloud, self.constants = vendored("cloud_api", "constants")
        self.store = new_store(config_path)

    def run(self, request):
        step = request.get("step")
        if step == "login":
            return self.login(request)
        if step == "find":
            return self.find(request)
        if step == "connect":
            return self.connect(request)
        raise SetupError("input", f"unknown setup step {step!r}")

    def login(self, request):
        email = text_field(request, "email")
        password = request.get("password") if isinstance(request.get("password"), str) else ""
        region_id = text_field(request, "region") or "na"
        regions = self.constants.REGIONS
        if not email or not password:
            raise SetupError("input", "enter the email and password of your Pecron account")
        if region_id not in regions:
            raise SetupError("input", f"unknown region {region_id!r}")
        region = regions[region_id]

        try:
            token = cloud_call(self.cloud.login, email, password, region)
        except RuntimeError as error:
            raise SetupError(
                "login",
                f"{error}. An account made with Google or Apple sign-in needs a "
                "password set in the Pecron app first.",
            ) from error
        session = {"token": token["token"], "region": region_id, "expires_at": token.get("expires_at", 0)}
        if request.get("cloud") is True:
            # Kept until connect saves it for the cloud transport; without
            # this choice the password is not kept at all.
            session.update(email=email, password=password)
        self.store.put(SESSION_OWNER, SESSION_KIND, json.dumps(session))
        devices = cloud_call(self.cloud.get_user_devices, token["token"], region)
        return {"ok": True, "devices": account_devices(devices)}

    def session(self):
        raw = self.store.get(SESSION_OWNER, SESSION_KIND)
        try:
            session = json.loads(raw) if raw else None
        except ValueError:
            session = None
        expires = (session or {}).get("expires_at") or 0
        if not session or (expires and expires < time.time()):
            raise SetupError("session", "sign-in expired; sign in again")
        self.account = session
        return session["token"], session["region"]

    def find(self, request):
        """Match a device key against every product, as pecron-monitor's
        auto-detect does, for stations the account does not list."""
        device_key = text_field(request, "device_key").replace(":", "").upper()
        if len(device_key) != 12 or any(c not in "0123456789ABCDEF" for c in device_key):
            raise SetupError("input", "a Device Key is 12 hex characters, such as AABBCCDDEEFF")
        token, region_id = self.session()
        region = self.constants.REGIONS[region_id]
        catalog = cloud_call(self.cloud.get_product_catalog, token, region)
        if not catalog:
            raise SetupError("network", "could not fetch the product list from the Pecron cloud")

        def check(product):
            info = self.cloud.verify_device(token, region, product[0], device_key)
            return (product, info) if info else None

        with ThreadPoolExecutor(CATALOG_WORKERS) as pool:
            found = [hit for hit in pool.map(check, catalog.items()) if hit]
        if not found:
            raise SetupError("devices", f"no station with Device Key {device_key} on this account")
        return {
            "ok": True,
            "devices": [
                {"name": info.get("productName", name), "device_key": device_key, "product_key": pk}
                for (pk, name), info in found
            ],
        }

    def connect(self, request):
        device_key = text_field(request, "device_key")
        product_key = text_field(request, "product_key")
        lan_ip = text_field(request, "lan_ip")
        if not device_key or not product_key:
            raise SetupError("input", "choose a station first")
        if lan_ip or request.get("force"):
            try:
                ipaddress.ip_address(lan_ip)
            except ValueError as error:
                raise SetupError("input", "enter the station's IP address, such as 192.168.0.200") from error
        token, region_id = self.session()
        region = self.constants.REGIONS[region_id]

        progress("Fetching the station's key")
        controls = cloud_call(self.cloud.get_product_tsl, token, region, product_key)
        properties = product_properties(token, region, product_key)
        faults = fault_labels(properties)
        if controls:
            with_option_names(controls, properties)
        try:
            auth_key = cloud_call(self.cloud.get_auth_key, token, region, product_key, device_key)
        except RuntimeError as error:
            raise SetupError("devices", f"the Pecron cloud gave no key for this station: {error}") from error

        device = {
            "name": text_field(request, "name") or device_key,
            "device_key": device_key,
            "product_key": product_key,
            "lan_ip": lan_ip,
            "region": region_id,
            "tsl_cache": controls or self.constants.DEFAULT_CONTROLS,
        }
        if faults:
            device["fault_labels"] = faults
        reading = {}
        if not lan_ip:
            try:
                with session_lock():
                    device["lan_ip"], reading = find_station(device, auth_key)
            except SetupError:
                # Not on this network: Bluetooth may still reach it.
                reading = self.over_bluetooth(device, auth_key)
                if reading is None:
                    raise
        elif not request.get("force"):
            progress(f"Checking {lan_ip}")
            station = Station(device, auth_key)
            with session_lock():
                reading = station.read()
            if reading is None:
                raise SetupError("unreachable", f"no answer from the station at {lan_ip}")

        if not device.get("ble_address"):
            progress("Looking for its Bluetooth address")
            found = bluetooth_address(device_key)
            if found:
                device["ble_address"], device["ble_address_type"] = found
        if not device.get("lan_ip"):
            device.pop("lan_ip", None)

        secrets = {"auth_key": auth_key}
        account = getattr(self, "account", {})
        if account.get("email") and account.get("password"):
            # Signed in with "Also use the Pecron cloud": the cloud starts on.
            secrets.update(
                cloud_email=account["email"],
                cloud_password=account["password"],
                cloud_token=json.dumps({"token": token, "expires_at": account.get("expires_at", 0)}),
            )
            device["cloud"] = True
        save_secrets(self.store, device, secrets)
        device["secret_store"] = self.store.name
        device["transport"] = "auto"
        device["lan_ip_mode"] = "auto"
        # The station answered, so this is its network. One saved unseen is
        # recorded on its first good poll instead.
        gateway = gateway_mac() if reading and device.get("lan_ip") else None
        if gateway:
            device["home_gateway"] = gateway
        write_config(load_yaml(), self.config_path, device)
        self.store.delete(SESSION_OWNER, SESSION_KIND)
        return {
            "ok": True,
            "name": device["name"],
            "lan_ip": device.get("lan_ip"),
            "bluetooth": bool(device.get("ble_address")),
            "cloud": bool(device.get("cloud")),
            # The panel sets its Grid voltage and Temperature from these
            # once, when the station connects; the user may change them after.
            "grid": region_grid(region_id),
            "region": region_id,
            **reading,
        }

    def over_bluetooth(self, device, auth_key):
        """Find the station over Bluetooth and read it there, or None."""
        progress("Not on this network; looking for it over Bluetooth")
        found = bluetooth_address(device["device_key"])
        if not found:
            return None
        device["ble_address"], device["ble_address_type"] = found
        with session_lock():
            return Station(device, auth_key, modes=("bluetooth",)).read()


def read_credentials():
    """Email and password: a JSON line on stdin, or asked for on a terminal
    with the password hidden."""
    if sys.stdin.isatty():
        import getpass
        print("Pecron account email: ", end="", file=sys.stderr, flush=True)
        email = sys.stdin.readline().strip()
        password = getpass.getpass("Pecron account password: ")
        return {"email": email, "password": password}
    return read_request()


def cloud_enable(config_path, request):
    """Sign in once to check the account, then keep it for the cloud transport."""
    if not os.path.exists(config_path):
        raise NotConfigured("no station connected yet")
    config = read_yaml(load_yaml(), config_path)
    email = text_field(request, "email")
    password = request.get("password") if isinstance(request.get("password"), str) else ""
    if not email or not password:
        raise SetupError("input", "enter the email and password of your Pecron account")
    cloud, constants = vendored("cloud_api", "constants")
    region_id = config.get("region") or "na"
    if region_id not in constants.REGIONS:
        raise SetupError("input", f"unknown region {region_id!r} in the config")
    try:
        token = cloud_call(cloud.login, email, password, constants.REGIONS[region_id])
    except RuntimeError as error:
        raise SetupError("login", str(error)) from error
    store = saved_store(config_path, config)
    session = {"token": token["token"], "expires_at": token.get("expires_at", 0)}
    save_secrets(store, config, {"cloud_email": email, "cloud_password": password,
                                 "cloud_token": json.dumps(session)})
    update_config(config_path, cloud=True)
    return {"ok": True, "cloud": True, "region": region_id, "token_expires_at": session["expires_at"]}


def cloud_disable(config_path):
    if not os.path.exists(config_path):
        raise NotConfigured("no station connected yet")
    config = read_yaml(load_yaml(), config_path)
    store = saved_store(config_path, config)
    for kind in CLOUD_SECRETS:
        store.delete(device_id(config), kind)
    changes = {"cloud": False}
    if transport_mode(config) == "cloud":
        changes["transport"] = "auto"
    update_config(config_path, **changes)
    # Only today's count outlives the cloud: it is still spent if it comes back.
    try:
        with open(cloud_cache_path(), encoding="utf-8") as handle:
            cache = json.load(handle)
        keep = {key: cache[key] for key in ("device_key", "day", "requests") if key in cache}
        with open(cloud_cache_path(), "w", encoding="utf-8") as handle:
            json.dump(keep, handle)
    except (OSError, ValueError, TypeError):
        pass
    return {"ok": True, "cloud": False, "transport_mode": changes.get("transport", transport_mode(config))}


def read_request():
    try:
        request = json.loads(sys.stdin.readline() or "{}")
    except ValueError as error:
        raise SetupError("input", "setup expects one JSON object on stdin") from error
    if not isinstance(request, dict):
        raise SetupError("input", "setup expects one JSON object on stdin")
    return request


def forget(config_path):
    """Remove the config, its station's secrets and any unfinished sign-in.

    Only what this config names is deleted, so a second config, such as one
    used for testing, never takes another station's key with it."""
    config = read_yaml(load_yaml(), config_path) if os.path.exists(config_path) else {}
    if config.get("secret_store"):
        store = saved_store(config_path, config)
        for kind in SECRET_FIELDS + CLOUD_SECRETS:
            store.delete(device_id(config), kind)
    for store in stores(config_path):
        if store.available():
            store.delete(SESSION_OWNER, SESSION_KIND)
    search_reset()
    for path in (cloud_cache_path(), config_path):
        try:
            os.unlink(path)
        except FileNotFoundError:
            pass
    try:
        # systemd-creds' folder, once nothing is left in it.
        os.rmdir(os.path.join(os.path.dirname(config_path), "secrets"))
    except OSError:
        pass
    return {"ok": True, "configured": False}


def unlock(config_path):
    """Ask the keyring to unlock, which shows its password prompt. Only ever
    run on a click: a background poll must never raise a prompt."""
    if not os.path.exists(config_path):
        raise NotConfigured("no station connected yet")
    config = read_yaml(load_yaml(), config_path)
    if config.get("secret_store") != SecretService.name:
        raise BridgeError("only a Secret Service keyring can be unlocked from here")
    store = SecretService()
    if store.locked():
        # The search's output, which holds the secret, is dropped here.
        helper(["secret-tool", "search", "--unlock", *store.attributes(device_id(config), "auth_key")],
               timeout=UNLOCK_TIMEOUT)
        if store.locked():
            raise StoreError("locked", "keyring is still locked")
    return {"ok": True, "locked": False}
