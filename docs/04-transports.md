# Part 4: Bluetooth and cloud transports

Status: planned. Requires [encrypted secrets](01-secrets.md) and
[device onboarding](02-onboarding.md).

## Today

The bridge talks to the station only over local Wi-Fi.

## Plan

A `transport` setting selects the connection:

| Value | Behaviour |
|-------|-----------|
| `auto` | Try Wi-Fi, then Bluetooth, then the cloud |
| `wifi`, `bluetooth`, `cloud` | Use only that one |

The bridge gets one small interface for all three: read a reading, write a
switch. The panel shows which transport produced the current reading.

## Comparison

| | Wi-Fi | Bluetooth | Cloud |
|---|---|---|---|
| Needs | Same network | About 10 m range | Internet on both ends |
| Keeps a password | No | No | Yes |
| Poll interval | 15 s or more | To be measured | 70 s recommended, 63 s minimum |
| Switch confirmed by reading | Yes | To be tested | Delayed reading |

## Bluetooth

- Vendor `ble_transport.py`.
- It drives `gatttool` through `pexpect`. Neither is installed here: `gatttool`
  comes from `bluez-deprecated-tools`, and `pexpect` from `python-pexpect`.
- `gatttool` is deprecated, so a later move to `bleak` is worth considering.
  That would mean changing vendored code or replacing the module.
- Bluetooth must be powered on, and the plugin should not turn it on by itself.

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

- Whether the F3000LFP's Bluetooth accepts AC/DC writes. The upstream project
  says yes in general, but this plugin has not tested it on this model.
- Whether Bluetooth and Wi-Fi sessions can run at the same time on the station.
