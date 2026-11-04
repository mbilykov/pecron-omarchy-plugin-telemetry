# Part 4: Bluetooth and cloud transports

Status: Bluetooth done; cloud planned. Requires [encrypted secrets](01-secrets.md)
and [device onboarding](02-onboarding.md).

## Today

The bridge reaches the station over Wi-Fi or Bluetooth LE, chosen by
`transport` in `config.yaml`: `auto` (the default), `wifi` or `bluetooth`. The
panel's header shows which one gave the current reading, and settings switch
the mode.

## Plan

A `transport` setting selects the connection:

| Value | Behaviour |
|-------|-----------|
| `auto` | Try Wi-Fi, then Bluetooth, then the cloud (not built yet) |
| `wifi`, `bluetooth`, `cloud` | Use only that one |

The bridge gets one small interface for all three: read a reading, write a
switch. The panel shows which transport produced the current reading.

## Comparison

| | Wi-Fi | Bluetooth | Cloud |
|---|---|---|---|
| Needs | Same network | About 10 m range | Internet on both ends |
| Keeps a password | No | No | Yes |
| One read | 2-3 s | About 12 s | |
| Poll interval | 15 s or more | 30 s works | 70 s recommended, 63 s minimum |
| Switch confirmed by reading | Yes | Yes, 14-19 s | Delayed reading |

## Bluetooth

Not vendored: pecron-monitor's `ble_transport.py` drives the deprecated
`gatttool` through `pexpect`, and resets the adapter with `hciconfig`, which
needs root. The bridge's own `BleTransport` speaks ATT over a plain L2CAP
socket instead, with no extra packages. LE addresses in Python's `socket` need
Python 3.14 (`cid` and `bdaddr_type`, `BDADDR_LE_PUBLIC`). The packets,
encryption and parsing are the vendored `protocol.py`'s, the same as over TCP.

BlueZ's D-Bus API, and so `bleak`, can't be used for the session: it refuses
GATT writes with `NotAuthorized` unless the device pairs, and the station
won't pair (pecron-monitor issue #21). It is used only to find the address and
to drop the link.

A session:

1. Drop any link BlueZ still holds to the station (`Device1.Disconnect`). On a
   link left from an earlier session the station refuses a second MTU
   exchange and answers no handshake.
2. Connect to ATT (CID 4), exchange MTU 256, so the 77-byte login fits one
   write, and enable indications by writing `0200` to the CCCD, handle
   `0x0013`.
3. Write TTLV packets to handle `0x0012`: random request `0x7032` for the IV,
   login `0x7034`, status `0x0011`, control `0x0013`. Replies come as
   indications; a reply is complete once none has come for 1.5 s, 2.5 s for
   status.
4. Close the socket and drop the link again.

A switch keeps one session from the command to its confirmation: send, then
read every second until the reading shows the new state. Opening a session
costs about 8 s, so a session per confirming read took about 36 s.

Measured on an F3000LFP at about 3 m: connect 1.5-3 s, handshake 3.5 s, status
4 s; with the link drops a poll takes about 12 s. Bluetooth and Wi-Fi sessions
can run at the same time. AC and DC writes are accepted and confirmed by the
next reading.

- The address is found by name, `QUEC_BLE_` and the last four characters of
  the device key, in BlueZ's cache or with a 10 s LE scan, and saved as
  `ble_address` and `ble_address_type`. Setup looks for it, and so does
  `pecron-bridge transport` when a mode needs it and none is saved.
- When setup's network search finds nothing, Bluetooth is tried; a station
  found only there is saved without `lan_ip`.
- Wi-Fi is tried only when the station's IP is on this computer's subnet,
  reached without a gateway (`ip route get`, which sends nothing). With the
  router off, Wi-Fi off or on another network it is skipped, and `auto` goes
  straight to Bluetooth: 12 s instead of 23 s. A station that is off keeps its
  route, so it still gets the Wi-Fi tries.
- In `auto`, Wi-Fi gets two tries before Bluetooth takes over. A write moves on
  to Bluetooth only when Wi-Fi never connected; after a send with no answer the
  next reading says whether it landed.
- The plugin never powers Bluetooth on. Off, or no adapter: Bluetooth is
  skipped, and a failed poll names the reason, such as `bluetooth: no IV from
  the station`.

## Cloud

- Vendor the rest of the cloud code. `get_device_properties_rest` and
  `set_device_property_rest` in `cloud_api.py` work over REST and need no MQTT.
  Start with REST to avoid the `paho-mqtt` dependency.
- Requires the stored account password, since tokens expire after 2 hours.
- Pecron limits an account to about 1280 polls a day, and error `4026` means the
  limit was reached. Local polling does not count, so the cloud must use a
  longer interval than Wi-Fi.
- This lets anyone holding the account switch outputs from anywhere, so it stays
  off until you enable it.

## Failover

- A write goes through one transport. Retry another only when the first clearly
  did not send, never after a send with an unknown result.
- Show a cloud reading's real age. Cloud data can lag behind the station.
- Offline means every enabled transport failed. The time to detect that grows
  with each transport, so the attempts need an overall limit.

## Open questions

- Whether a station without Wi-Fi set up at all can be connected: setup still
  needs the cloud for the key.
