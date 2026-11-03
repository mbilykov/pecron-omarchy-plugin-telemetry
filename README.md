# Pecron for Omarchy

Bar widget for a Pecron power station: charge in the bar, and a panel with
telemetry and AC/DC switches. It talks to the station over the local network
only (TCP 6607). Built and tested on an F3000LFP.

## Requirements

A working [pecron-monitor](https://github.com/attractify-logan/pecron-monitor)
checkout with a `.venv` and a `config.yaml` from `--setup`. The first device in
that file is used, and it needs `lan_ip`, `auth_key` and `tsl_cache`. Credentials
stay there; this plugin stores none.

## Install

```bash
ln -s "$PWD" ~/.config/omarchy/plugins/michael.pecron
omarchy-shell shell rescanPlugins
omarchy plugin enable michael.pecron --section right
```

## Use

- Left click opens the panel, middle click refreshes.
- Arrow keys and Enter work on the switches.
- Turning off an output that is carrying a load takes a second click within 5 s.
- `omarchy-shell michael.pecron toggle` toggles the panel from a keybinding.

Settings, in the widget's entry in `~/.config/omarchy/shell.json`:

| Key | Default | Meaning |
|-----|---------|---------|
| `pollSeconds` | `30` | Refresh interval, minimum 15. The open panel refreshes every 15 s. |
| `monitorPath` | `~/Work/pecron-monitor` | pecron-monitor checkout |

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
