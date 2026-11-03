# Part 2: Device onboarding

Status: planned. Requires [encrypted secrets](01-secrets.md).

## Today

Connecting needs a separate pecron-monitor install, its `--setup` wizard and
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

## Open questions

- Google and Apple sign-in accounts have no password until one is set in the
  Pecron app. The form should say so when sign-in fails.
- Which devices the device list returns for a shared station, and whether that
  account can fetch `auth_key`. Needs testing.
- Supporting several stations. The first version keeps one.
