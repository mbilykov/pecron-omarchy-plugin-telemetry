# Pecron for Omarchy

Bar widget for a Pecron power station: charge in the bar, and a panel with
telemetry and AC/DC switches. It talks to the station over the local network
only (TCP 6607). Built and tested on an F3000LFP.

## Requirements

- `python-pycryptodome` and `python-yaml`
- A `config.yaml` from one run of
  [pecron-monitor](https://github.com/attractify-logan/pecron-monitor) `--setup`.
  The station's `auth_key` can only be fetched from the Pecron cloud, so this
  step needs internet once. The first device in the file must have `lan_ip`,
  `auth_key` and `tsl_cache`.

## Install

```bash
sudo pacman -S --needed python-pycryptodome python-yaml
git clone <this repository> ~/.config/omarchy/plugins/michael.pecron
~/.config/omarchy/plugins/michael.pecron/pecron-bridge import-config ~/Work/pecron-monitor/config.yaml
omarchy-shell shell rescanPlugins
omarchy plugin enable michael.pecron --section right
```

`import-config` writes `~/.config/pecron/config.yaml` with mode 600. It keeps
only what local access needs and leaves your Pecron account password behind.
The file still holds the station's `auth_key`, so keep it private. Rerun the
command if the station's IP address changes.

## Use

- Left click opens the panel, middle click refreshes.
- Arrow keys and Enter work on the switches.
- Turning off an output that is carrying a load takes a second click within 5 s.
- `omarchy-shell michael.pecron toggle` toggles the panel from a keybinding.

Settings, in the widget's entry in `~/.config/omarchy/shell.json`:

| Key | Default | Meaning |
|-----|---------|---------|
| `pollSeconds` | `30` | Refresh interval, minimum 15. The open panel refreshes every 15 s. |

## Session limit

The station refuses handshakes after a few sessions in a row, then recovers
within seconds. Sessions 12 s apart all succeeded; at 1-3 s apart most were
refused. `pecron-bridge` spaces its retries 5 s apart, so a switch usually takes
about 10 s and can take up to a minute. Anything else polling the station, such
as a running `pecron-monitor`, shares this limit.

## Command line

```bash
./pecron-bridge import-config ~/Work/pecron-monitor/config.yaml
./pecron-bridge status
./pecron-bridge set ac on
./pecron-bridge set dc off
```

Each run prints one JSON object and exits non-zero on failure.

## Development

A symlink into `~/.config/omarchy/plugins` works for development, but the shell
keeps the loaded QML cached, so run `omarchy restart shell` after changing
`Panel.qml` or `Model.js`. `pecron-bridge` is picked up on its next run.

## Vendored code

`vendor/pecron_monitor` holds the protocol code from pecron-monitor, MIT licensed.
See its `VENDORED.md` for the version and how to update it.
