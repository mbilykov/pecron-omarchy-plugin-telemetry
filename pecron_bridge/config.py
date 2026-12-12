"""The station's config.yaml: reading and writing it, importing one from
pecron-monitor, and moving its secrets between stores."""

import os
import tempfile

from .common import missing_module
from .errors import BridgeError, NotConfigured, StoreError
from .store import (
    CLOUD_SECRETS,
    SECRET_FIELDS,
    device_id,
    new_store,
    save_secrets,
    saved_store,
    stores,
)

DEFAULT_CONFIG = os.path.join(
    os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"),
    "pecron",
    "config.yaml",
)
REQUIRED_FIELDS = ("tsl_cache",)
# A station needs at least one of these to be reached.
ADDRESS_FIELDS = ("lan_ip", "ble_address")
OPTIONAL_FIELDS = ("name", "device_key")
IP_MODES = ("auto", "fixed")
TRANSPORT_MODES = ("auto", "wifi", "bluetooth", "cloud")


def load_yaml():
    try:
        import yaml
    except ImportError as error:
        raise missing_module(error) from error
    return yaml


def read_yaml(yaml, path):
    try:
        with open(path, encoding="utf-8") as handle:
            return yaml.safe_load(handle) or {}
    except OSError as error:
        raise BridgeError(f"cannot read {path}: {error.strerror}") from error


def write_config(yaml, target, config):
    """Replace the config file in one step, private from the first byte."""
    folder = os.path.dirname(target)
    os.makedirs(folder, mode=0o700, exist_ok=True)
    descriptor, staging = tempfile.mkstemp(dir=folder, prefix=".config-", suffix=".yaml")
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            yaml.safe_dump(config, handle, sort_keys=False)
        os.replace(staging, target)
    except BaseException:
        os.unlink(staging)
        raise


def import_config(source, target):
    """Copy the first device's local-access fields into a private config file,
    and its auth_key into the secret store."""
    yaml = load_yaml()
    devices = read_yaml(yaml, source).get("devices") or []
    if not devices:
        raise BridgeError(f"no devices in {source}")
    device = devices[0]
    missing = [key for key in REQUIRED_FIELDS + SECRET_FIELDS if not device.get(key)]
    if missing:
        raise BridgeError(f"{source} is missing {', '.join(missing)}; run --setup there")

    store = new_store(target)
    save_secrets(store, device, {key: str(device[key]) for key in SECRET_FIELDS})
    config = {key: device[key] for key in OPTIONAL_FIELDS + REQUIRED_FIELDS if key in device}
    config["secret_store"] = store.name
    write_config(yaml, target, config)
    return {"ok": True, "config": target, "secret_store": store.name}


def migrate_secrets(target):
    """Move secrets left in config.yaml into the store, then drop them from it."""
    yaml = load_yaml()
    config = read_yaml(yaml, target)
    secrets = {key: str(config[key]) for key in SECRET_FIELDS if config.get(key)}
    if not secrets:
        if not config.get("secret_store"):
            raise BridgeError(f"{target} has no secrets to migrate and no secret_store")
        return {"ok": True, "config": target, "secret_store": config["secret_store"], "migrated": []}

    store = saved_store(target, config) if config.get("secret_store") else new_store(target)
    save_secrets(store, config, secrets)
    for key in secrets:
        del config[key]
    config["secret_store"] = store.name
    write_config(yaml, target, config)
    return {"ok": True, "config": target, "secret_store": store.name, "migrated": sorted(secrets)}


def move_secrets(config_path, target_name):
    """Move this station's secrets to another store: copy, read back, switch
    config.yaml over, and only then delete them from the old one."""
    if not os.path.exists(config_path):
        raise NotConfigured("no station connected yet")
    config = read_yaml(load_yaml(), config_path)
    source = saved_store(config_path, config)
    if source.name == target_name:
        return {"ok": True, "secret_store": target_name, "moved": []}
    target = next(store for store in stores(config_path) if store.name == target_name)
    if not target.available():
        raise StoreError("unavailable", f"secret store {target_name} is not available")
    owner = device_id(config)
    secrets = {}
    for kind in SECRET_FIELDS + CLOUD_SECRETS:
        value = source.get(owner, kind)
        if value:
            secrets[kind] = value
    save_secrets(target, config, secrets)
    update_config(config_path, secret_store=target.name)
    for kind in secrets:
        source.delete(owner, kind)
    return {"ok": True, "secret_store": target.name, "encrypted": target.encrypted(), "moved": sorted(secrets)}


def read_auth_key(config_path, device):
    if device.get("auth_key"):
        raise StoreError(
            "missing", f"auth_key is still in plain text in {config_path}; run pecron-bridge migrate-secrets"
        )
    if not device.get("secret_store"):
        raise StoreError("missing", f"{config_path} names no secret_store; run pecron-bridge import-config")
    auth_key = saved_store(config_path, device).get(device_id(device), "auth_key")
    if not auth_key:
        raise StoreError("missing", "auth_key is not in the secret store; run pecron-bridge import-config")
    return auth_key


def transport_mode(device):
    mode = device.get("transport")
    return mode if mode in TRANSPORT_MODES else "auto"


def update_config(config_path, **changes):
    """Rewrite config.yaml with some fields changed, keeping the rest."""
    yaml = load_yaml()
    config = read_yaml(yaml, config_path)
    config.update(changes)
    write_config(yaml, config_path, config)


def ip_mode(device):
    mode = device.get("lan_ip_mode")
    return mode if mode in IP_MODES else "auto"
