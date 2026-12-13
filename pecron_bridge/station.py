"""One station: its transports in the order they are tried, its readings, and
writes confirmed by a reading."""

import os
import time

from .bluetooth import BleTransport
from .cloud import (
    CLOUD_CONFIRM_ATTEMPTS,
    CLOUD_CONFIRM_DELAY,
    CLOUD_WRITE_ATTEMPTS,
    CloudTransport,
    has_internet_route,
)
from .common import rounded, vendored
from .config import (
    ADDRESS_FIELDS,
    REQUIRED_FIELDS,
    load_yaml,
    read_auth_key,
    read_yaml,
    transport_mode,
)
from .errors import BridgeError, NotConfigured
from .readings import (
    FAULT_CODE,
    POWER_FIELDS,
    PROTECTION_STATUS,
    device_status,
    model_key,
    model_specs,
    reading_marker,
    snapshot,
    spec_grid,
    station_switches,
)
from .tsl import station_settings
from .wifi import (
    CONNECT_TIMEOUT,
    PACKET_TIMEOUT,
    local_transport_class,
    on_station_network,
)

# A switch or setting keeps the session it went over for the confirming
# reads, spaced this far apart: a new Bluetooth session costs about 8 s, and
# the station refuses new Wi-Fi sessions in quick succession. Over Wi-Fi a
# read right after the write already shows the new value.
SESSION_CONFIRM_DELAY = {"wifi": 0.0, "bluetooth": 1.0}
# The station refuses the handshake after a few sessions in a row and recovers
# within seconds, so retries are spaced well apart. Measured on an F3000LFP:
# sessions 12 s apart all succeed, 1-3 s apart most are refused after the third.
RETRY_DELAY = 5.0
READ_ATTEMPTS = 3
# A click often lands right after a poll, so a write outlasts a refusal streak.
WRITE_ATTEMPTS = 8
# With Bluetooth behind it, Wi-Fi gets fewer tries before handing over.
WIFI_ATTEMPTS_BEFORE_BLE = 2
# A Bluetooth session that connected but brought an incomplete reading gets
# one more try this soon, within the same read: the station is nearby, and
# one just switched on often needs a second session.
BLE_RETRY_DELAY = 1.0
CONFIRM_ATTEMPTS = 6


class Station:
    """One device, opened with a fresh session for every exchange."""

    @classmethod
    def from_config(cls, config_path, grid=None):
        if not os.path.exists(config_path):
            raise NotConfigured("no station connected yet")
        device = read_yaml(load_yaml(), config_path)
        missing = [key for key in REQUIRED_FIELDS if not device.get(key)]
        if not any(device.get(key) for key in ADDRESS_FIELDS):
            missing.append(" or ".join(ADDRESS_FIELDS))
        if missing:
            raise BridgeError(f"{config_path} is missing {', '.join(missing)}")
        return cls(device, read_auth_key(config_path, device), config_path=config_path, grid=grid)

    def __init__(self, device, auth_key, modes=None, config_path=None, grid=None):
        """modes limits the transports, such as ("wifi",) for a network search.
        The cloud needs config_path, for the account in the secret store. grid
        is the panel's Grid voltage setting, "110" or "230", for the specs."""
        constants, monitor_data = vendored("constants", "monitor_data")
        LocalTransport = local_transport_class()
        BATTERY_CAPACITY_WH = constants.BATTERY_CAPACITY_WH
        extract_soc = monitor_data.extract_soc

        self.device = device
        self.auth_key = auth_key
        self.started = time.monotonic()
        self.trace = []
        self.unanswered = None
        self.name = device.get("name") or device.get("device_key") or "Pecron"
        self.controls = device["tsl_cache"]
        # The settings the panel may change on this station; see station_settings.
        self.offered = station_settings(self.controls)
        # {output: code} for its AC and DC switches; see station_switches.
        self.switches = station_switches(self.controls)
        self.marker = reading_marker(self.controls)
        key = model_key(device.get("name"))
        self.model = {
            "capacity_wh": rounded(BATTERY_CAPACITY_WH.get(key)),
            **model_specs(key, spec_grid(grid, device)),
        }
        self.extract_soc = extract_soc
        mode = transport_mode(device)
        wanted = modes or (("wifi", "bluetooth", "cloud") if mode == "auto" else (mode,))
        # (name, transport) in the order they are tried.
        self.transports = []
        # Why Wi-Fi was left out, for the error when nothing answers.
        self.skipped = ""
        if "wifi" in wanted and device.get("lan_ip") and not on_station_network(device["lan_ip"]):
            self.skipped = "wifi: not on the station's network"
            self.note("wifi left out: not on the station's network")
        elif "wifi" in wanted and device.get("lan_ip"):
            self.transports.append(("wifi", LocalTransport(
                device["lan_ip"],
                auth_key,
                timeout=CONNECT_TIMEOUT,
                device_key=device.get("device_key"),
                controls=self.controls,
                multi_packet_timeout=PACKET_TIMEOUT,
            )))
        if "bluetooth" in wanted and device.get("ble_address"):
            self.transports.append(("bluetooth", BleTransport(
                device["ble_address"], device.get("ble_address_type"), auth_key, self.controls,
                marker=self.marker,
            )))
        signed_in = config_path and device.get("cloud") and device.get("product_key")
        if "cloud" in wanted and signed_in and not has_internet_route():
            self.skipped = "; ".join(filter(None, [self.skipped, "cloud: no internet connection"]))
            self.note("cloud left out: no internet connection")
        elif "cloud" in wanted and signed_in:
            self.transports.append(("cloud", CloudTransport(config_path, device)))
        elif mode == "cloud" and not modes:
            self.skipped = "cloud: not signed in to the cloud"

    def attempts_for(self, name, attempts):
        """Wi-Fi retries less when Bluetooth is there to take over."""
        if name == "wifi" and len(self.transports) > 1:
            return min(attempts, WIFI_ATTEMPTS_BEFORE_BLE)
        if name == "bluetooth":
            return 1
        if name == "cloud":
            return min(attempts, CLOUD_WRITE_ATTEMPTS)
        return attempts

    def read(self, attempts=READ_ATTEMPTS, cloud=None, skip=None):
        """Return a complete reading, or None when no transport got one.
        cloud=False tries only the station's own links, cloud=True only the
        cloud; None tries all. skip names a transport left out."""
        for name, transport in self.transports:
            if cloud is not None and (name == "cloud") != cloud:
                continue
            if name == skip:
                continue
            tries = self.attempts_for(name, attempts)
            attempt = 0
            while attempt < tries:
                if attempt:
                    if getattr(transport, "no_network", False):
                        break  # No way out: another try fails the same.
                    time.sleep(BLE_RETRY_DELAY if name == "bluetooth" else RETRY_DELAY)
                attempt += 1
                if not transport.connect():
                    self.note(f"{name}: not connected: {getattr(transport, 'last_error', '') or '?'}")
                    continue
                detail = getattr(transport, "detail", "")
                self.note(f"{name}: connected" + (f" ({detail})" if detail else ""))
                try:
                    kv = transport.read_status()
                finally:
                    transport.disconnect()
                reading = self.reading(kv, name, getattr(transport, "read_at", None))
                if reading is not None:
                    self.note(f"{name}: reading, {len(kv)} fields")
                    return reading
                # Connected, yet nothing usable: say so, or the error
                # leaves this link out as if it had not been tried.
                if not getattr(transport, "last_error", ""):
                    transport.last_error = "connected, but the reading was incomplete"
                self.note(f"{name}: no reading: {transport.last_error}")
                # A poll gives such a Bluetooth session a second try; a
                # single read, as when confirming a switch, does not.
                if name == "bluetooth" and attempts > 1 and attempt == tries == 1 and not getattr(transport, "asleep", False):
                    tries = 2
        return None

    def reading(self, kv, name, read_at=None):
        """The widget's reading from a raw one, or None if it is incomplete.
        read_at is when the station sent it, for one relayed by the cloud."""
        # A station sends its reading in more than one packet; see
        # reading_marker for the code that tells the last one has come.
        if "host_packet_data_jdb" in kv and (self.marker is None or self.marker in kv):
            # How the reading arrived, for the panel's connection mark.
            reading = {**snapshot(kv, self.extract_soc, self.model, self.switches, self.declared), "transport": name}
            reading.update(self.faults(kv))
            reading["settings"] = {code: kv[code] for code in self.offered if code in kv}
            reading["setting_specs"] = [{"code": code, **spec} for code, spec in self.offered.items()]
            if read_at is not None:
                reading["read_at"] = round(read_at, 3)
            return reading
        return None

    def faults(self, kv):
        """Active fault alarms by name, and whether the station is in
        protection mode."""
        raw = kv.get(FAULT_CODE)
        codes =raw if isinstance(raw, list) else [] if raw in (None, "") else [raw]
        labels = self.device.get("fault_labels") or {}
        names = []
        for code in codes:
            try:
                code = int(code)
            except (TypeError, ValueError):
                pass
            # Not "code": the station's screen shows its own, other numbers.
            names.append(labels.get(str(code)) or f"Unknown fault (alarm {code})")
        return {"faults": names, "protection": device_status(kv) == PROTECTION_STATUS}

    def write(self, changes):
        """Send {code: value} in one packet through the first transport that
        takes it. Another transport is tried only when this one never
        connected: after a send with no answer the command may have landed,
        and the reading in change() says.

        Returns (name, transport) for change() to confirm on that same
        transport: Wi-Fi or Bluetooth still connected, or the cloud. Otherwise
        None, with self.unanswered naming the transport that took the
        command and then went silent, if one did."""
        self.unanswered = None
        items = []
        for code, value in changes.items():
            control = self.controls.get(code)
            if not control or "W" not in str(control.get("access", "")).upper():
                raise BridgeError(f"{code} is not writable on this device")
            items.append((code, control["id"], value, control.get("type") or "BOOL"))
        for name, transport in self.transports:
            connected = False
            for attempt in range(self.attempts_for(name, WRITE_ATTEMPTS)):
                if attempt:
                    if getattr(transport, "no_network", False):
                        break  # No way out: another try fails the same.
                    time.sleep(RETRY_DELAY)
                if not transport.connect():
                    self.note(f"{name}: not connected for the write: {getattr(transport, 'last_error', '') or '?'}")
                    continue
                connected = True
                held = False
                try:
                    # Repeating a write on the same transport is harmless.
                    if transport.send_controls(items):
                        self.note(f"sent over {name}")
                        # Kept open to confirm on: a fresh session would have
                        # to wait out the station's limit on new ones.
                        held = name in ("wifi", "bluetooth")
                        return (name, transport)
                finally:
                    if not held:
                        transport.disconnect()
                if getattr(transport, "unanswered", False):
                    # Sent, then nothing back: the link died with it, and the
                    # command may well have landed. Sending again would only
                    # wait on the dead link; the other transports confirm.
                    self.note(f"sent over {name}, no answer")
                    self.unanswered = name
                    return None
                self.note(f"not sent over {name}")
            if name == "cloud":
                # The cloud always "connects"; a send it never took is not sent.
                raise BridgeError(f"command not sent: {transport.last_error or 'the cloud refused it'}")
            if connected:
                return None
        raise BridgeError("station unreachable, command not sent")

    def declared(self, code):
        """Whether the station's TSL has code; True for a tsl_cache that has
        no reading groups at all, such as the vendored DEFAULT_CONTROLS."""
        if not any(group in self.controls for group, _ in POWER_FIELDS.values()):
            return True
        return code in self.controls

    def apply(self, outputs, on):
        """Switch outputs, a list such as ["ac", "dc"], all in one write."""
        missing = [output for output in outputs if output not in self.switches]
        if missing:
            raise BridgeError(f"this station has no {' or '.join(o.upper() for o in missing)} switch")
        codes = {output: self.switches[output] for output in dict.fromkeys(outputs)}
        return self.change(
            {code: on for code in codes.values()},
            lambda reading: [code for output, code in codes.items() if reading[f"{output}_on"] != on],
            {code: f"{output.upper()} {'on' if on else 'off'}" for output, code in codes.items()},
        )

    def settings(self, pairs):
        """Change this station's settings, given as CODE=VALUE, in one write,
        and confirm each in a reading."""
        changes, what = {}, {}
        for pair in pairs:
            code, _, value = pair.partition("=")
            setting = self.offered.get(code)
            if setting is None:
                raise BridgeError(f"{code} is not a setting the panel changes on this station")
            if setting["type"] == "BOOL":
                if value not in ("on", "off"):
                    raise BridgeError(f"{code} takes on or off")
                changes[code] = value == "on"
            else:
                try:
                    changes[code] = int(value)
                except ValueError as error:
                    raise BridgeError(f"{code} takes a number") from error
                if changes[code] not in setting["values"]:
                    raise BridgeError(f"{code} takes one of {', '.join(map(str, setting['values']))}")
            label = setting["desc"]
            what[code] = f"{label} {value}" if setting["type"] == "BOOL" else f"{label} to {value}"
        if not changes:
            raise BridgeError("no settings given")
        return self.change(
            changes,
            lambda reading: [c for c, v in changes.items() if reading.get("settings", {}).get(c) != v],
            what,
        )

    def change(self, changes, missing, what):
        """Write changes, {code: value}, then read until missing(reading),
        the codes not yet showing their new value, is empty: on the session
        or through the cloud the write went over, else with fresh sessions.
        A session that goes silent after the write is left for fresh ones on
        the other transports: switching AC off can cut the power to the
        router, and Wi-Fi with it, while Bluetooth still reaches the station.
        what names each change for an error, such as "ECO on"."""
        sent = self.write(changes)
        reading = None
        silent = self.unanswered

        def done(reading):
            return reading is not None and not missing(reading)

        if sent is not None and sent[0] == "cloud":
            cloud = sent[1]
            cloud.fresh = True
            for _ in range(CLOUD_CONFIRM_ATTEMPTS):
                time.sleep(CLOUD_CONFIRM_DELAY)
                reading = self.reading(cloud.read_status(), "cloud", cloud.read_at) or reading
                if done(reading):
                    return {"ok": True, "name": self.name, **reading}
            return self.unconfirmed(changes, missing, what, reading)
        if sent is not None:
            name, held = sent
            # Confirm on the session the command went over.
            try:
                for _ in range(CONFIRM_ATTEMPTS):
                    time.sleep(SESSION_CONFIRM_DELAY.get(name, 1.0))
                    kv = held.read_status()
                    if not kv and reading is None:
                        # Silent since the write: Wi-Fi gone with the router,
                        # so the other transports; or a station waking up
                        # over Bluetooth, so fresh sessions on it.
                        self.note(f"{name} silent after the write")
                        silent = name
                        break
                    reading = self.reading(kv, name) or reading
                    if done(reading):
                        return {"ok": True, "name": self.name, **reading}
            finally:
                held.disconnect()
            if silent is None:
                return self.unconfirmed(changes, missing, what, reading)
            if silent == "bluetooth":
                silent = None
        if silent is not None and not any(other != silent for other, _ in self.transports):
            return self.unconfirmed(changes, missing, what, reading)
        for attempt in range(CONFIRM_ATTEMPTS):
            # The spacing is for new sessions on the link the write went
            # over; after a silent one, another link goes at once.
            if attempt or silent is None:
                time.sleep(RETRY_DELAY)
            reading = self.read(attempts=1, skip=silent) or reading
            self.note(f"confirming read: {reading['transport'] if reading else 'nothing'}")
            if done(reading):
                return {"ok": True, "name": self.name, **reading}
        return self.unconfirmed(changes, missing, what, reading)

    def note(self, step):
        """A step of the latest write, with the seconds since the Station
        was made, for the bridge's log; see cli.log_run."""
        self.trace.append([round(time.monotonic() - self.started, 1), step])

    def unconfirmed(self, changes, missing, what, reading):
        """A failed change, naming each part not confirmed in "failed". With
        no reading after the write, "sent" says it went out all the same."""
        if reading is None:
            # The write may well have landed; the station just stopped talking,
            # as when the switch cut the power to the router in between.
            names = ", ".join(what[c] for c in changes)
            return {"ok": False, "sent": True, "error": f"{names}: sent but not confirmed", "failed": list(changes)}
        failed = missing(reading)
        error = "did not switch: " + ", ".join(what[c] for c in failed)
        return {"ok": False, "error": error, "failed": failed, "name": self.name, **reading}
