"""The station over Bluetooth LE: ATT on a plain L2CAP socket, and finding the
station's address through BlueZ."""

import base64
import hashlib
import select
import socket
import struct
import time

from .common import missing_module, vendored
from .errors import BridgeError
from .wifi import check_write_result, control_payload

# Bluetooth LE. The station advertises as QUEC_BLE_ and the last four
# characters of its device key, and takes TTLV packets on the ATT handle
# below, answering with indications once its CCCD is set. Measured on an
# F3000LFP: connect 1.5-3 s, handshake 3.5 s, a status read 4 s.
BLE_NAME_PREFIX = "QUEC_BLE_"
BLE_ATT_CID = 4
BLE_WRITE_HANDLE = 0x0012
BLE_CCCD_HANDLE = 0x0013
BLE_MTU = 256
BLE_CONNECT_TIMEOUT = 8.0
# The station sends a reply as several indications; it is complete once
# none has come for this long.
BLE_QUIET = 1.5
# Once the awaited packet is in, a reply is over after this much silence:
# some models split a reading into several packets, sent back to back. A
# reading waits for its marker instead, see read_status.
BLE_TAIL = 0.5
BLE_REPLY_LIMIT = 12.0
# A reading's first notification comes 1.5-1.8 s after the request on an
# F3000LFP. With none in this long the station sleeps (see read_status), and
# waiting out BLE_REPLY_LIMIT only holds up the poll or the switch.
BLE_READ_FIRST = 5.0
# How long to listen for the station's advertisement when its address is
# not cached by BlueZ yet.
BLE_SCAN_SECONDS = 10


class AttributeRefused(OSError):
    """An ATT Error Response."""


class BleTransport:
    """The station over Bluetooth LE, with the same calls as the vendored
    LocalTransport: connect, read_status, send_control, disconnect.

    ATT is spoken directly over an L2CAP socket, which needs Python 3.14 for
    LE addresses. The packets, encryption and parsing are the vendored
    protocol's, the same as over TCP."""

    def __init__(self, address, address_type, auth_key_b64, controls, marker=None):
        """marker: the code that comes last in a reading, see
        readings.reading_marker."""
        (self.protocol,) = vendored("protocol")
        self.address = address
        self.address_type = (
            socket.BDADDR_LE_RANDOM if address_type == "random" else socket.BDADDR_LE_PUBLIC
        )
        self.auth_key = base64.b64decode(auth_key_b64)
        self.controls = controls
        self.marker = marker
        # How the last connect went, for the log: the MTU exchange.
        self.detail = ""
        self.sock = None
        self.mtu = 23
        self.iv = None
        self.packet_id = 0
        self.indications = []
        # Why the last connect failed, for the error the widget shows.
        self.last_error = ""

    # ATT

    def _recv(self, timeout):
        ready, _, _ = select.select([self.sock], [], [], max(0, timeout))
        return self.sock.recv(1024) if ready else None

    def _unsolicited(self, pdu):
        """Take indications, notifications and the station's own MTU request."""
        if pdu[0] in (0x1D, 0x1B):
            self.indications.append(pdu[3:])
            if pdu[0] == 0x1D:
                self.sock.send(b"\x1e")
            return True
        if pdu[0] == 0x02:
            self.sock.send(struct.pack("<BH", 0x03, BLE_MTU))
            return True
        return False

    def _request(self, pdu, response, timeout=5.0):
        self.sock.send(pdu)
        end = time.time() + timeout
        while time.time() < end:
            got = self._recv(end - time.time())
            if got is None:
                break
            if self._unsolicited(got):
                continue
            if got[0] == response:
                return got
            if got[0] == 0x01:
                raise AttributeRefused(f"ATT error {got[1:].hex()}")
        raise TimeoutError("no ATT response")

    def _write(self, handle, value):
        if len(value) > self.mtu - 3:
            raise OSError(f"{len(value)} bytes do not fit the ATT MTU of {self.mtu}")
        self._request(struct.pack("<BH", 0x12, handle) + value, 0x13)

    def _collect(self, quiet=BLE_QUIET, until=(), complete=None, first=BLE_REPLY_LIMIT):
        """The packets of one reply. until names the reply's packet commands:
        the wait lasts until one is in, up to BLE_REPLY_LIMIT, as a station
        just switched on answers slowly; then a short silence ends it.
        complete, given the packets so far, says instead when they are in.
        first: how long to wait for the first notification at all."""
        end = time.time() + BLE_REPLY_LIMIT
        first_by = time.time() + first
        while time.time() < end:
            packets = self._packets(b"".join(self.indications))
            if complete is not None:
                arrived = complete(packets)
            else:
                arrived = until and any(p.get("cmd") in until for p in packets)
            wait = BLE_TAIL if arrived else end - time.time() if until else quiet
            if not self.indications:
                wait = min(wait, first_by - time.time())
            got = self._recv(min(wait, end - time.time()))
            if got is None:
                break
            self._unsolicited(got)
        data = b"".join(self.indications)
        # What came at all, for an error about a reply that did not parse.
        self.received = (len(self.indications), len(data))
        self.indications = []
        return self._packets(data)

    # TTLV

    def _packets(self, raw):
        found, i = [], 0
        while i < len(raw) - 4:
            if raw[i] == 0xAA and raw[i + 1] == 0xAA:
                end = self.protocol._ttlv_stuffed_frame_end(raw, i)
                if end is None:
                    break
                found.append(self.protocol._ttlv_parse_packet(raw[i:end]))
                i = end
            else:
                i += 1
        return found

    def _send(self, cmd, payload=b"", quiet=BLE_QUIET, until=(), complete=None, first=BLE_REPLY_LIMIT):
        self.packet_id = self.packet_id % 65535 + 1
        self._write(BLE_WRITE_HANDLE, self.protocol._ttlv_build_packet(cmd, payload, self.packet_id))
        return self._collect(quiet, until, complete, first)

    def _cipher(self):
        return AES_CBC(self.auth_key, self.iv)

    # Transport

    def connect(self):
        try:
            # A link left from an earlier session answers nothing, so start
            # from a fresh one.
            drop_link(self.address)
            self.sock = socket.socket(socket.AF_BLUETOOTH, socket.SOCK_SEQPACKET, socket.BTPROTO_L2CAP)
            self.sock.bind((socket.BDADDR_ANY, 0, BLE_ATT_CID, socket.BDADDR_LE_PUBLIC))
            self.sock.settimeout(BLE_CONNECT_TIMEOUT)
            self.sock.connect((self.address, 0, BLE_ATT_CID, self.address_type))
            try:
                got = self._request(struct.pack("<BH", 0x02, BLE_MTU), 0x03)
                self.mtu = min(BLE_MTU, struct.unpack("<H", got[1:3])[0])
                self.detail = f"MTU {self.mtu}"
            except AttributeRefused as refused:
                # BlueZ keeps the link up for a while after a session, and
                # the MTU is exchanged once per link: the station refuses a
                # second exchange, and the one before still holds.
                self.mtu = BLE_MTU
                self.detail = f"MTU exchange refused ({refused}), {BLE_MTU} assumed"
            self._write(BLE_CCCD_HANDLE, b"\x02\x00")

            iv = None
            for packet in self._send(0x7032, until=(0x7033,)):
                for fid, _, value in self.protocol._ttlv_parse_fields(packet.get("payload", b"")):
                    if fid == 1 and isinstance(value, bytes):
                        iv = value.decode("utf-8", "replace")
            if not iv:
                raise OSError("no IV from the station")
            digest = hashlib.sha256(f"{self.auth_key.hex()};{iv}".encode()).hexdigest()
            login = self.protocol._ttlv_build_bytes_field(2, digest.encode())
            if not any(p.get("cmd") == 0x7035 for p in self._send(0x7034, login, until=(0x7035,))):
                raise OSError("the station refused the key")
            self.iv = iv.encode()[:16].ljust(16, b"\0")
            self.last_error = ""
            return True
        except AttributeError:
            self.last_error = "this Python has no Bluetooth LE sockets (needs 3.14)"
        except (OSError, ValueError) as error:
            self.last_error = getattr(error, "strerror", None) or str(error) or type(error).__name__
        self.disconnect()
        return False

    def _reading(self, packets):
        """The kv of a reading's packets: of every one with a payload, not
        only 0x0014, as a station with its AC output off has been seen to
        send its reading otherwise."""
        fields = []
        for packet in packets:
            payload = packet.get("payload", b"")
            if len(payload) < 16:
                continue
            try:
                fields.extend(self.protocol._ttlv_parse_fields(self._cipher().decrypt(payload)))
            except ValueError:
                fields.extend(self.protocol._ttlv_parse_fields(payload))
        return self.protocol._fields_to_kv(fields, controls=self.controls) if fields else {}

    def read_status(self):
        """The station's reading. With a marker, the wait lasts until the
        marker is in, up to BLE_REPLY_LIMIT, not only until a short silence:
        with Wi-Fi gone, as when the router went off with AC, the station
        sends the packets of a reading further apart."""
        self.last_error = ""
        self.asleep = False
        complete = None
        if self.marker:
            def complete(packets):
                return self.marker in self._reading(packets)
        try:
            replies = self._send(0x0011, until=(0x0014,), complete=complete, first=BLE_READ_FIRST)
        except OSError as error:
            self.last_error = f"no reading: {getattr(error, 'strerror', None) or error}"
            return {}
        kv = self._reading(replies)
        if not kv and getattr(self, "received", (0, 0))[0] == 0:
            # Logged in, then not a notification: the station sleeps. Seen
            # on an F3000LFP with AC and DC off and 90 s with no session;
            # writes still reach it, and turning an output on wakes it.
            self.asleep = True
            self.last_error = "asleep, sending no readings until an output is turned on"
            return kv
        if self.marker and self.marker not in kv:
            # Which packets came, to tell a slow station from a short reply.
            cmds = ", ".join(f"0x{p.get('cmd', 0):04x}" for p in replies) or "none"
            count, size = getattr(self, "received", (0, 0))
            self.last_error = (f"incomplete reading: {len(kv)} fields, no {self.marker}, packets: {cmds}, "
                               f"{count} notifications of {size} bytes, {self.detail}")
        return kv

    def send_control(self, control_id, on, ctrl_type="BOOL", verify=False):
        """True once the station acknowledged the write; confirmation is the
        caller's reading, as with LocalTransport."""
        return self.send_controls([(None, control_id, on, ctrl_type)])

    def send_controls(self, items):
        """Write several (code, id, value, type) in one packet."""
        payload = b"".join(control_payload(i, v, t) for _, i, v, t in items)
        try:
            replies = self._send(0x0013, self._cipher().encrypt(payload), until=(0x7036, 0x0014))
        except OSError:
            return False
        # A refusal raises WriteRefused, as over Wi-Fi.
        for packet in replies:
            if packet.get("cmd") == 0x7036:
                check_write_result(packet.get("payload", b""), lambda data: self._cipher().decrypt(data))
        return any(p.get("cmd") in (0x7036, 0x0014) for p in replies)

    def disconnect(self):
        if self.sock is not None:
            try:
                self.sock.close()
            except OSError:
                pass
            # Closing the socket leaves the link up: BlueZ attaches to every
            # LE connection and holds it after we are done.
            drop_link(self.address)
        self.sock = None
        self.iv = None


# How long to wait for BlueZ to report a dropped link before going on.
BLE_DROP_WAIT = 3.0


def drop_link(address):
    """Ask BlueZ to disconnect the station if it holds a link to it. Best
    effort: without python-gobject or BlueZ there is nothing to drop."""
    try:
        import gi
        gi.require_version("Gio", "2.0")
        from gi.repository import Gio
        bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)

        def device():
            reply = bus.call_sync("org.bluez", "/", "org.freedesktop.DBus.ObjectManager",
                                  "GetManagedObjects", None, None, 0, 5000, None)
            for path, interfaces in reply.unpack()[0].items():
                found = interfaces.get("org.bluez.Device1")
                if found and str(found.get("Address", "")).upper() == address.upper():
                    return path, found.get("Connected")
            return None, False

        path, connected = device()
        if not path or not connected:
            return
        bus.call_sync("org.bluez", path, "org.bluez.Device1", "Disconnect",
                      None, None, 0, 5000, None)
        end = time.time() + BLE_DROP_WAIT
        while time.time() < end and device()[1]:
            time.sleep(0.1)
    except Exception:  # noqa: BLE001 - best effort, any failure means leave it
        return


class AES_CBC:
    """AES-CBC with PKCS#7 padding, as the station's protocol uses."""

    def __init__(self, key, iv):
        try:
            from Crypto.Cipher import AES
            from Crypto.Util.Padding import pad, unpad
        except ImportError as error:
            raise missing_module(error) from error
        self.new = lambda: AES.new(key, AES.MODE_CBC, iv)
        self.pad, self.unpad = pad, unpad

    def encrypt(self, data):
        return self.new().encrypt(self.pad(data, 16))

    def decrypt(self, data):
        return self.unpad(self.new().decrypt(data), 16)


def find_bluetooth(device_key, scan=True):
    """The station's Bluetooth address and its type ("public" or "random"),
    from BlueZ over D-Bus: its cache first, then a short scan. Never powers the
    adapter on."""
    try:
        import gi
        gi.require_version("Gio", "2.0")
        from gi.repository import Gio, GLib
    except (ImportError, ValueError) as error:
        raise BridgeError("Bluetooth lookup needs python-gobject") from error
    name = BLE_NAME_PREFIX + str(device_key or "")[-4:].upper()

    try:
        bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
    except GLib.Error as error:
        raise BridgeError("cannot reach the system bus for Bluetooth") from error

    def call(path, interface, method, args=None):
        return bus.call_sync("org.bluez", path, interface, method, args, None, 0, 10000, None)

    def objects():
        try:
            return call("/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects").unpack()[0]
        except GLib.Error as error:
            raise BridgeError("Bluetooth is not available (is bluetoothd running?)") from error

    def match():
        for interfaces in objects().values():
            found = interfaces.get("org.bluez.Device1")
            if found and found.get("Name") == name and found.get("Address"):
                return found["Address"], found.get("AddressType") or "public"
        return None

    adapters = [path for path, i in objects().items() if "org.bluez.Adapter1" in i]
    if not adapters:
        raise BridgeError("no Bluetooth adapter")
    known = match()
    if known or not scan:
        return known
    adapter = adapters[0]
    if not objects()[adapter]["org.bluez.Adapter1"].get("Powered"):
        raise BridgeError("Bluetooth is off; turn it on to find the station")
    try:
        call(adapter, "org.bluez.Adapter1", "SetDiscoveryFilter",
             GLib.Variant("(a{sv})", ({"Transport": GLib.Variant("s", "le")},)))
        call(adapter, "org.bluez.Adapter1", "StartDiscovery")
    except GLib.Error as error:
        raise BridgeError("could not start a Bluetooth scan") from error
    try:
        context = GLib.MainContext.default()
        end = time.time() + BLE_SCAN_SECONDS
        while time.time() < end:
            context.iteration(False)
            known = match()
            if known:
                return known
            time.sleep(0.25)
        return None
    finally:
        try:
            call(adapter, "org.bluez.Adapter1", "StopDiscovery")
        except GLib.Error:
            pass


def bluetooth_address(device_key):
    """find_bluetooth for setup, where Bluetooth is a bonus: any failure, such
    as no adapter or Bluetooth off, just means none."""
    try:
        return find_bluetooth(device_key)
    except BridgeError:
        return None
