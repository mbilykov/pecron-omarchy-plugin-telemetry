# Pecron for Omarchy

Bar widget for a Pecron power station: charge in the bar, and a panel with
telemetry and AC/DC switches. Built and tested on an F3000LFP.

It works over local Wi-Fi only (TCP 6607), and the first connection still needs
a one-time run of pecron-monitor. The station's key is kept encrypted in your
keyring. Sign-in from the panel, automatic discovery, Bluetooth and cloud are
planned: see the [roadmap](docs/roadmap.md).

## Connect a station

You need the station on your Wi-Fi, its Device Key (Pecron app: Device → ⚙️ →
Device Info) and your Pecron account. Internet is needed only for this setup,
because the station's `auth_key` can only be fetched from the Pecron cloud.

1. Install the plugin:

   ```bash
   sudo pacman -S --needed python-pycryptodome python-yaml
   git clone <this repository> ~/.config/omarchy/plugins/michael.pecron
   ```

2. Run pecron-monitor's setup once to get the key:

   ```bash
   git clone https://github.com/attractify-logan/pecron-monitor.git ~/Work/pecron-monitor
   cd ~/Work/pecron-monitor
   python -m venv .venv
   .venv/bin/pip install -e .
   .venv/bin/pecron-monitor --setup
   ```

3. Import what the plugin needs, and check the connection:

   ```bash
   cd ~/.config/omarchy/plugins/michael.pecron
   ./pecron-bridge import-config ~/Work/pecron-monitor/config.yaml
   ./pecron-bridge status
   ```

   `status` should print `"ok": true`.

4. Enable the widget:

   ```bash
   omarchy-shell shell rescanPlugins
   omarchy plugin enable michael.pecron --section right
   ```

### What is stored

`import-config` writes `~/.config/pecron/config.yaml` with mode 600. It holds the
station's IP, name, device key and control map, and the name of the secret store,
but not your account email or password.

The station's `auth_key` gives control of the station on your network, so it goes
to an encrypted secret store instead, the first one available:

1. The Secret Service keyring (gnome-keyring, which Omarchy ships, KWallet or
   KeePassXC), through `secret-tool`. Look for "Pecron … auth_key" in Seahorse.
2. `systemd-creds --user`, as files in `~/.config/pecron/secrets/`, tied to this
   machine.

The choice is saved in `secret_store` and never changes by itself. With neither
available, `import-config` refuses rather than write the key in plain text.

A config from an earlier version still has `auth_key` in plain text, and the
widget shows Key missing until you move it:

```bash
./pecron-bridge migrate-secrets
```

It removes the key from `config.yaml` only after reading it back from the store.

pecron-monitor's own `config.yaml` does contain your email and password in plain
text. The plugin does not use that file after the import. To remove them, delete
the `email` and `password` lines or the whole file; you would need `--setup` again
only for a new key.

## Use

- Left click opens the panel, middle click refreshes.
- Arrow keys and Enter work on the switches.
- Turning AC off always takes a second click within 5 s, because the station
  reads small loads as 0 W. DC asks for one only when it is carrying a load.
- `omarchy-shell michael.pecron toggle` toggles the panel from a keybinding.

Settings, in the widget's entry in `~/.config/omarchy/shell.json`. All but
`pollSeconds` can be changed from the cog on the panel:

| Key | Default | Meaning |
|-----|---------|---------|
| `pollSeconds` | `30` | Refresh interval, minimum 15. The open panel refreshes every 15 s. |
| `layout` | `"a2"` | Panel layout. Only `a2`, Battery first, exists so far. |
| `powerUnit` | `"W"` | `W` or `kW`, for the bar and the samples in settings. |
| `gridVoltage` | `"230"` | Mains standard: `230` for 220–230 V, `110` for 110–120 V. Sets the normal voltage band, 207–253 V or 99–127 V, outside which bypass shows a warning. |
| `barItems` | `["soc", "time"]` | What the bar shows, from `soc`, `time`, `power`, `energy` and `runtime`. An empty list leaves the icon. |

The widget shows Offline after two failed polls in a row, usually within about
a minute. Until then the bar and panel keep showing the last reading; after that
the panel dims it and disables the switches.

## If the widget shows Offline

Check that the station is on and has Wi-Fi, then run `./pecron-bridge status` from
the plugin folder.

| Output | Meaning | Fix |
|--------|---------|-----|
| `"ok": true` | Connection works | Wait for the next poll, or middle-click the widget |
| `station unreachable` | No answer at the saved IP | See below |
| `cannot read ...config.yaml` | Not connected yet | Follow [Connect a station](#connect-a-station) |
| `keyring is locked` | The panel shows Keyring locked | Unlock the login keyring, for example by logging in again or in Seahorse. The widget never asks for the password itself |
| `auth_key is still in plain text` | Config from an earlier version | Run `./pecron-bridge migrate-secrets` |
| `auth_key is not in the secret store` | The key was deleted from the keyring | Run `import-config` again |
| `no Secret Service keyring` / `not available` | The saved store can't be reached | Start gnome-keyring, or install the one named in `secret_store` |
| `missing Python module` | Dependency not installed | Install the packages from step 1 |

### If the IP changed

The router normally gives the station an address by DHCP, and it may change, for
example after the router restarts or the station stays off for a long time. The
plugin does not search for it yet, so `station unreachable` is what you will see.

1. Find the station's current IP in your router's client list. Compare it with
   `lan_ip` in `~/.config/pecron/config.yaml`.
2. If they differ, edit `lan_ip` in that file. No restart is needed; the next poll
   uses it.
3. To stop this happening, reserve the IP for the station in your router (DHCP
   reservation).

Running `import-config` again does not help on its own, because it copies the old
IP from pecron-monitor's config.

## Session limit

The station refuses handshakes after a few sessions in a row, then recovers
within seconds. Sessions 12 s apart all succeeded; at 1-3 s apart most were
refused. `pecron-bridge` spaces its retries 5 s apart, so a switch usually takes
about 10 s and can take up to a minute. Anything else polling the station, such
as a running `pecron-monitor`, shares this limit.

## Command line

```bash
./pecron-bridge status
./pecron-bridge set ac on
./pecron-bridge set dc off
```

Each run prints one JSON object and exits non-zero on failure.

## Development

The plugin folder can be a symlink to a working copy in
`~/.config/omarchy/plugins`, but the shell keeps the loaded QML cached, so run `omarchy restart shell` after changing
any `.qml` or `.js` file. `pecron-bridge` is picked up on its next run.

| File | Holds |
|------|-------|
| `Panel.qml` | The bar buttons, the panel window and switching between its pages |
| `Station.qml` | The latest reading, polling the bridge, and the AC/DC switches |
| `Preferences.qml` | The widget's settings, read from and saved to `shell.json` |
| `Model.js` | Formatting and computed values, with no QML |
| `pages/` | The readings page (layout A2) and the settings page |
| `components/` | Building blocks shared by the pages, and `Theme.qml` with their colors and sizes |

## Vendored code

`vendor/pecron_monitor` holds the protocol code from pecron-monitor, MIT licensed.
See its `VENDORED.md` for the version and how to update it.
