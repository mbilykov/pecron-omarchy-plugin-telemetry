"""The station's local TCP link on port 6607: the vendored LocalTransport with
writes of several fields in one packet, and their results."""

import json
import struct
import time

from .common import vendored
from .errors import BridgeError, StoreError, WriteRefused
from .store import helper

# The read loop waits this long for one more packet, so it sets the poll
# latency. The F3000LFP sends its whole snapshot at once.
PACKET_TIMEOUT = 1.0
CONNECT_TIMEOUT = 4.0


def control_payload(control_id, value, ctrl_type):
    """The plain TTLV body of a write. A BOOL rides in the tag's type bits; a
    number has type 2, then the vendored protocol's encoding: a meta byte
    (sign, decimals, byte count less one) and its bytes."""
    if ctrl_type.upper() == "BOOL":
        return struct.pack(">H", (control_id << 3) | (1 if value else 0))
    (protocol,) = vendored("protocol")
    try:
        number = protocol._ttlv_encode_number(int(value))
    except ValueError as error:
        raise BridgeError(str(error)) from error
    return struct.pack(">H", (control_id << 3) | 2) + number


# While a write waits for its result, whether the link is still there is
# checked this often.
LINK_CHECK_EVERY = 1.0
# How long a write waits for the station's 0x7036 result. An F3000LFP answers
# within a third of a second, one result for a packet of several fields.
WRITE_RESULT_TIMEOUT = 8.0


def write_result(payload, decrypt):
    """The result a 0x7036 packet carries: field 1, 0 when the station took
    the write. An F3000LFP encrypts it like any other payload. Unlike the
    vendored _ttlv_check_write_result, this keeps the code for the error.
    None when it cannot be read."""
    (protocol,) = vendored("protocol")
    candidates = []
    if payload and len(payload) % 16 == 0:
        try:
            candidates.append(decrypt(payload))
        except ValueError:
            pass
    candidates.append(payload)
    for plain in candidates:
        try:
            fields = protocol._ttlv_parse_fields(plain)
        except (ValueError, IndexError, struct.error):
            continue
        for field_id, kind, value in fields:
            if field_id == 1 and kind == "NUM":
                return value
    return None


def check_write_result(payload, decrypt):
    """Raise WriteRefused unless the 0x7036 payload says the write took.
    An unreadable one is let through: the confirming reads tell."""
    result = write_result(payload, decrypt)
    if result not in (None, 0):
        raise WriteRefused(f"the station refused the change (result {result})")


def local_transport_class():
    """LocalTransport with control_payload for its writes, several in one
    packet. A write counts as sent once the station's 0x7036 result says it
    took, or, with no result in WRITE_RESULT_TIMEOUT, once it answered at
    all: the confirming reads then tell. A refusal raises WriteRefused."""
    local_transport, protocol = vendored("local_transport", "protocol")

    class Local(local_transport.LocalTransport):
        def _send_control_packet(self, data_point_id, value, ctrl_type):
            return self.send_controls([(None, data_point_id, value, ctrl_type)])

        def send_controls(self, items):
            """Write several (code, id, value, type) in one packet, which the
            station applies field by field, and wait for its result.
            unanswered: sent, but not a packet came back, as when the switch
            cut the power to the router."""
            self.unanswered = False
            with self._lock:
                try:
                    body = b"".join(control_payload(i, v, t) for _, i, v, t in items)
                    self._sock.sendall(protocol._ttlv_build_packet(0x0013, self._encrypt(body), self._next_pid()))
                    answered = self._await_result()
                    self.unanswered = not answered
                    return answered
                except WriteRefused:
                    raise
                except Exception:  # noqa: BLE001 - any failure means the write was not sent
                    self._connected = False
                    return False

        def _await_result(self):
            """Read until the 0x7036 result; the station's echoes of the new
            values (0x0014) go by. True once it answered at all. Stops early
            once this computer is off the station's network: the switch may
            have cut the power to the router."""
            answered = False
            original = self._sock.gettimeout()
            deadline = time.monotonic() + WRITE_RESULT_TIMEOUT
            try:
                while True:
                    remaining = deadline - time.monotonic()
                    if remaining <= 0:
                        break
                    self._sock.settimeout(min(remaining, LINK_CHECK_EVERY))
                    try:
                        packet = protocol._ttlv_parse_packet(self._recv_packet())
                    except TimeoutError:
                        if not on_station_network(self.device_ip):
                            break
                        continue
                    answered = True
                    if packet.get("cmd") == 0x7036:
                        check_write_result(packet.get("payload", b""), self._decrypt)
                        return True
            finally:
                self._sock.settimeout(original)
            return answered

    return Local


# An interface in one of these states carries nothing. Wi-Fi that lost its
# access point goes there at once, while NetworkManager keeps the address
# and the route for half a minute more.
LINK_DOWN_STATES = ("down", "dormant", "lowerlayerdown", "notpresent")


def operstate(interface):
    """The kernel's operational state of an interface, such as "up"; None
    when it cannot be read."""
    try:
        with open(f"/sys/class/net/{interface}/operstate", encoding="ascii") as handle:
            return handle.read().strip()
    except (OSError, ValueError):
        return None


def on_station_network(lan_ip):
    """Whether this computer reaches the IP directly, on the same subnet, over
    an interface with its link up. With no such route, because the router is
    down, Wi-Fi is off or this is another network, Wi-Fi cannot reach the
    station and is not worth a timeout. A station that is off still has its
    route, so it is not mistaken for this. Asks the kernel only; sends
    nothing."""
    try:
        code, out = helper(["ip", "-j", "route", "get", str(lan_ip)])
        route = json.loads(out)[0] if code == 0 else None
    except (StoreError, ValueError, IndexError):
        return True  # Can't tell: let Wi-Fi try, as before.
    if not route or route.get("gateway") or route.get("type", "unicast") != "unicast":
        return False
    return operstate(route.get("dev")) not in LINK_DOWN_STATES
