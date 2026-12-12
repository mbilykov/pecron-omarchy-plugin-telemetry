"""Finding the station on the home network when its IP changes."""

import ipaddress
import json
import os
import socket
import time
from concurrent.futures import ThreadPoolExecutor

from .common import progress
from .config import ip_mode, transport_mode, update_config
from .errors import SetupError, StoreError
from .station import Station
from .store import helper

# Searching the local network for a station: its TCP port, how long a closed
# port is waited on, how many are tried at once, and the most addresses a
# search covers. A wider network is narrowed to the /24 around this computer.
STATION_PORT = 6607
PORT_TIMEOUT = 0.6
SCAN_WORKERS = 64
SCAN_LIMIT = 1024
# Any public address works: `ip route get` only asks the kernel which
# interface it would use, and sends nothing.
ROUTE_PROBE = "1.1.1.1"
# After a search that finds nothing, the next one waits this long, doubling up
# to the cap, so a station that is switched off costs a scan now and then
# rather than on every poll. A found station resets it.
SEARCH_BACKOFF_FIRST = 300
SEARCH_BACKOFF_MAX = 3600


def home_network():
    """The private network of the default route's interface, so a search never
    covers Docker bridges, VPNs or a public network."""
    code, out = helper(["ip", "-j", "route", "get", ROUTE_PROBE])
    try:
        route = json.loads(out)[0] if code == 0 else {}
    except (ValueError, IndexError):
        route = {}
    source, device = route.get("prefsrc"), route.get("dev")
    if not source or not device:
        raise SetupError("not_found", "no network connection to search")
    code, out = helper(["ip", "-j", "-4", "addr", "show", "dev", device])
    prefix = 24
    try:
        for interface in json.loads(out) if code == 0 else []:
            for address in interface.get("addr_info", []):
                if address.get("local") == source:
                    prefix = int(address.get("prefixlen", 24))
    except (ValueError, TypeError):
        pass
    network = ipaddress.ip_network(f"{source}/{prefix}", strict=False)
    if network.num_addresses > SCAN_LIMIT:
        network = ipaddress.ip_network(f"{source}/24", strict=False)
    if not network.is_private:
        raise SetupError("not_found", f"{network} is not a private network; enter the IP instead")
    return network, ipaddress.ip_address(source)


def open_port(address):
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.settimeout(PORT_TIMEOUT)
        return probe.connect_ex((str(address), STATION_PORT)) == 0


# How often the network search reports how far it got.
SCAN_PROGRESS_EVERY = 32


def find_station(device, auth_key):
    """Search the home network: every host with the station's port open is a
    candidate, and only the one that completes the handshake with this
    station's key and sends a reading counts. Returns (ip, reading)."""
    network, own = home_network()
    hosts = [host for host in network.hosts() if host != own]
    progress(f"Scanning {network}")
    candidates = []
    with ThreadPoolExecutor(SCAN_WORKERS) as pool:
        for done, (host, is_open) in enumerate(zip(hosts, pool.map(open_port, hosts)), 1):
            if is_open:
                candidates.append(host)
            if done % SCAN_PROGRESS_EVERY == 0 or done == len(hosts):
                progress(f"Scanning {network}: {done} of {len(hosts)} addresses")
    for host in candidates:
        progress(f"Checking {host}")
        station = Station({**device, "lan_ip": str(host)}, auth_key, modes=("wifi",))
        reading = station.read(attempts=2)
        if reading is not None:
            return str(host), reading
    if candidates:
        message = f"no station on {network} answered with this key; is it on another network?"
    else:
        message = f"no station found on {network}; check that it is on and on this Wi-Fi"
    raise SetupError("not_found", message)


def gateway_mac():
    """The MAC address of the default gateway, which names the home network:
    another network has a different router even when its subnet is the same."""
    try:
        code, out = helper(["ip", "-j", "route", "get", ROUTE_PROBE])
        route = json.loads(out)[0] if code == 0 else {}
        gateway, device = route.get("gateway"), route.get("dev")
        if not gateway or not device:
            return None
        code, out = helper(["ip", "-j", "neigh", "show", gateway, "dev", device])
        entries = json.loads(out) if code == 0 else []
    except (StoreError, ValueError, IndexError):
        return None
    for entry in entries:
        if entry.get("lladdr"):
            return entry["lladdr"].lower()
    return None


def search_state_path():
    runtime = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
    return os.path.join(runtime, f"pecron-search-{os.getuid()}.json")


def search_due(now):
    try:
        with open(search_state_path(), encoding="utf-8") as handle:
            state = json.load(handle)
        return now >= float(state.get("next_at", 0))
    except (OSError, ValueError, TypeError, AttributeError):
        return True


def search_failed(now):
    try:
        with open(search_state_path(), encoding="utf-8") as handle:
            interval = float(json.load(handle).get("interval", 0))
    except (OSError, ValueError, TypeError, AttributeError):
        interval = 0
    interval = min(SEARCH_BACKOFF_MAX, interval * 2) if interval else SEARCH_BACKOFF_FIRST
    with open(search_state_path(), "w", encoding="utf-8") as handle:
        json.dump({"next_at": now + interval, "interval": interval}, handle)


def search_reset():
    try:
        os.unlink(search_state_path())
    except FileNotFoundError:
        pass


def remember_home(config_path, device):
    """Record the home network once the station answers on it, for a config
    from before searching existed or set up away from home."""
    if ip_mode(device) != "auto" or device.get("home_gateway"):
        return
    gateway = gateway_mac()
    if gateway:
        update_config(config_path, home_gateway=gateway)


def relocate(config_path, station):
    """Find a station that stopped answering at its saved IP, if it is allowed,
    on the home network and due. Returns a reading, or None."""
    device = station.device
    if ip_mode(device) != "auto" or not device.get("home_gateway") or transport_mode(device) in ("bluetooth", "cloud"):
        return None
    if gateway_mac() != device["home_gateway"]:
        return None
    now = time.time()
    if not search_due(now):
        return None
    try:
        lan_ip, reading = find_station(device, station.auth_key)
    except SetupError:
        search_failed(now)
        return None
    search_reset()
    if lan_ip != device.get("lan_ip"):
        update_config(config_path, lan_ip=lan_ip)
    return {**reading, "lan_ip": lan_ip, "lan_ip_changed": True}
