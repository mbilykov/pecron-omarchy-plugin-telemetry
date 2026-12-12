# Part 4: Bluetooth and cloud transports

Status: done. Requires [encrypted secrets](01-secrets.md) and
[device onboarding](02-onboarding.md).

## Transports

The bridge reaches the station over Wi-Fi, Bluetooth LE or the Pecron cloud,
chosen by `transport` in `config.yaml`:

| Value | Behaviour |
|-------|-----------|
| `auto` (default) | Wi-Fi, then Bluetooth, then the IP search, then the cloud if it is on |
| `wifi`, `bluetooth`, `cloud` | Use only that one |

All three share one small interface: connect, read the status, send a switch,
disconnect. The panel's header shows which one gave the current reading, and
settings switch the mode.

## Comparison

| | Wi-Fi | Bluetooth | Cloud |
|---|---|---|---|
| Needs | Same network | About 10 m range | Internet on both ends |
| Keeps a password | No | No | Yes |
| One read | 2-3 s | About 12 s | 0.2-0.5 s, from the cloud's copy |
| Poll interval | 15 s or more | 30 s works | 75 s, 5 min past 1000 requests a day |
| Switch confirmed by reading | Yes, 4-6 s, on the same session | Yes, 14-19 s | Yes, 10-14 s |

## Write results

Over Wi-Fi and Bluetooth the station answers a write with a 0x7036 result,
encrypted like any other payload: field 1 is 0 when it took the write. A
packet of several fields gets one result, within about 0.3 s on the
F3000LFP, followed by a 0x0014 echo of each written field. A nonzero result
is reported as a refusal at once, without retries or confirming reads; with
no result in 8 s, the reads decide. pecron-monitor decrypts the result
since 0.8.8 (issue #125); the bridge still reads it itself, to keep the
result code for the error and to let an unreadable result through to the
confirming reads.

The F3000LFP answers 0 even to writes it should not take: `key_light_us` 9,
out of its 0-3, was stored as 9, and the read-only `battery_percentage` was
"accepted" too (written with its own value, so nothing changed). A refusal
has not been seen from it, so the bridge checks values itself before
writing, against the values in the station's TSL (`station_settings`).

## Bluetooth

Not vendored: pecron-monitor's `ble_transport.py` drives the deprecated
`gatttool` through `pexpect`, and resets the adapter with `hciconfig`, which
needs root. The bridge's own `BleTransport` (`pecron_bridge/bluetooth.py`) speaks ATT over a plain L2CAP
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

Off until `pecron-bridge cloud enable`, or Use the Pecron cloud under the cog,
signs in with the account. Anyone holding the account can switch outputs from
anywhere, so it is opt-in.

- **Account.** The email, password and session token go to the secret store
  under `cloud_email`, `cloud_password` and `cloud_token`. The token is a JWT
  valid for 30 days, and the API has no refresh, so the password is kept to
  sign in again when it expires or is refused. `cloud disable` deletes all
  three and turns `transport: cloud` back into `auto`.
- **REST only.** Reads use `getDeviceBusinessAttributes` and switches
  `batchControlDevice`, the endpoints of the vendored `cloud_api.py`, called by
  the bridge's own `CloudTransport` (`pecron_bridge/cloud.py`) so it sees error codes and timestamps that
  the vendored functions drop. No MQTT, so no `paho-mqtt`.
- **Age.** The cloud keeps what the station last reported. Every property
  carries `createTime`, when the station sent it, and the newest becomes the
  reading's `read_at`; the panel shows that age, not the poll's. The station
  reports within 1-4 s of a change and otherwise rarely, sometimes 10 minutes
  apart, so an old reading is normal.
- **Online.** Past 5 minutes without a report, the bridge asks the account's
  device list for `onlineStatus`, at most every 10 minutes. Only an explicit
  offline there makes the poll fail. `getDeviceOnlineStatus` answers 404 in the
  EU region.
- **Daily limit.** Pecron allows an account about 1280 requests a day and
  answers `4026` past it; the bridge then leaves the cloud alone for an hour.
  To stay under it, the cloud is asked at most every 75 s, with the answer
  cached in `$XDG_RUNTIME_DIR/pecron-cloud-<uid>.json` (mode 600, no secrets)
  for the polls in between. Requests are counted per local day; from 1000 the
  interval becomes 5 minutes and the panel shows a banner. A simulated day
  stays under 1100 requests, even with the station offline throughout.
- **Switches.** A send is tried at most twice with a 10 s timeout, so a slow
  network fails in seconds rather than minutes; a send the cloud never took is
  reported as not sent. It is then confirmed by up to three fresh reads, 5 s
  apart. Measured from home: send 0.2 s, confirmed on the first read.

## Failover

- `auto` tries the station's own links first, Wi-Fi then Bluetooth, then the
  IP search, and the cloud last: a station found nearby, even at a new IP,
  beats a copy of what it last reported.
- A write goes through one transport. Another is tried only when the first
  never connected, never after a send with an unknown result.
- Offline means every enabled transport failed. A failed poll names each
  one's reason, such as `cloud: station offline; last reported 38 min ago`.

## Open questions

- When the cloud's daily limit resets: at midnight in some time zone, or over a
  rolling 24 hours. The panel counts per local day.
- Whether the Pecron app's own requests count against the same limit. The
  panel counts only this computer's.
- Whether a station without Wi-Fi set up at all can be connected: setup still
  needs the cloud for the key.
