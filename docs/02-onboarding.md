# Part 2: Device onboarding

Status: done. The station is searched for on the network during setup, or its
IP typed in; finding it again when the IP changes is [discovery](03-discovery.md).

## Before

Connecting needed a separate pecron-monitor install, its `--setup` wizard and
`pecron-bridge import-config`.

## Plan

When no station is configured, the panel shows a sign-in form instead of
telemetry:

1. Enter email, password and region (`na`, `eu` or `cn`).
2. The bridge signs in and lists the account's devices. With one device it is
   selected automatically; with several, you pick one.
3. The bridge fetches the device's `auth_key` and control map, then saves them.
4. If the station is on Wi-Fi, [discovery](03-discovery.md) finds it, or you type
   its IP.
5. The password is discarded unless the cloud transport is enabled.

After this the plugin needs no internet for local use.

## Bridge changes

- Vendor `cloud_api.py`, which already has `login`, `get_user_devices`,
  `get_product_tsl` and `get_auth_key`.
- Add `pecron-bridge setup`, which reads credentials from stdin as JSON. They
  must not be command-line arguments, where other processes can see them.
- Add `pecron-bridge forget`, which removes the config and every stored secret.
- Return specific errors: wrong password, no devices, no internet.

## Panel changes

- Add a form with a masked password field, reusing `TextField` and `Dropdown`
  from the shell's UI kit.
- Clear the password from QML state as soon as the bridge answers.
- Add a "Disconnect station" action backed by `forget`.

## How it works

`pecron-bridge setup` runs once per step, with one JSON request on stdin:

| Step | Request | Does |
|------|---------|------|
| `login` | `email`, `password`, `region` | Signs in, keeps the cloud session in the secret store, and lists the account's stations |
| `find` | `device_key` | Checks the key against every product in the catalog, as `--setup`'s auto-detect does, for a station the account does not list |
| `connect` | `device_key`, `product_key`, `name`, `lan_ip`, `force` | Fetches the control map and `auth_key`, finds the station or reads it at the IP, then saves the config and key and drops the session |

- The session is a secret too: it is filed under `device=account`,
  `kind=session`. Steps after `login` use it, so the panel can forget the
  password as soon as `login` answers. An expired or missing session sends the
  panel back to sign-in.
- `connect` without `lan_ip` searches the network, as below. The panel starts
  there and shows the IP field only when the search fails.
- `connect` saves nothing until the station answers, so a typo can be fixed and
  retried. With `force` and an IP it saves without trying, for a station that is
  off.
- When the product's control map can't be fetched, pecron-monitor's
  `DEFAULT_CONTROLS` are saved instead, as `--setup` does.
- Failures carry a `setup` field: `login`, `network`, `session`, `devices`,
  `unreachable` or `input`. A failed `login` names the Google and Apple sign-in
  case.
- `status` without a config answers `"configured": false`, and the panel shows
  the setup page instead of readings.
- `forget` deletes only what the config names: its station's key and any
  unfinished session. Another config's secrets stay.

### Search

- Only the network of the default route's interface is searched, so Docker
  bridges and VPNs are skipped. It must be a private network, and one wider
  than 1024 addresses is narrowed to the /24 around this computer.
- Every host with TCP 6607 open is a candidate, probed 64 at a time. A candidate
  counts only when it completes the handshake with this station's `auth_key`
  and sends a reading, so another device with the port open is never taken for
  the station.
- On a home /24 with the station on, the search took about 6 s. A
  candidate that refuses the key costs about ten more, for the retry.
- pecron-monitor's `lan_scan.py` is not vendored: it prints to stdout, always
  assumes a /24, and falls back to scanning `192.168.1.0/24` when it can't find
  the local address.

Where the console wizard asks more, the panel asks less:

- Picking several stations at once: the plugin keeps one.
- Choosing auto-detect or a product from a list for a Device Key: the panel
  always auto-detects, and asks only when several products match.
- Poll interval, alerts, Home Assistant and the systemd service: not part of
  the plugin, or already in its settings.

## Open questions

- Google and Apple sign-in accounts have no password until one is set in the
  Pecron app. The form should say so when sign-in fails.
- Which devices the device list returns for a shared station, and whether that
  account can fetch `auth_key`. Needs testing.
- Supporting several stations. The first version keeps one.
