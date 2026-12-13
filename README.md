# Pecron for Omarchy

Bar widget for a Pecron power station: charge in the bar, and a panel with
telemetry and AC/DC switches. Built and tested on an F3000LFP.

Other Pecron models should work too, but none has been tried. Their
readings, switches and settings come from the field names in each model's
data model (TSL) in the Pecron cloud, which differ between models; on a model
whose switch is not `ac_switch_hm`/`dc_switch_hm`, such as the F3800LFP or
V3000, switching AC or DC is untested. See
[other models](docs/telemetry-fields.md#other-models-readings).

It reaches the station over local Wi-Fi (TCP 6607) or Bluetooth LE, and, if you
turn it on, through the Pecron cloud from anywhere. You connect a station by
signing in to your Pecron account from the panel once, and its key is kept
encrypted in your keyring. If the station's IP changes, the plugin finds it
again on your home network.

The panel speaks English, Ukrainian, German, Polish and Japanese: it
follows Omarchy's language, or the one picked under LANGUAGE in its
settings. See [Translations](#translations) to add another.

<p align="center">
  <img src="docs/images/panel.png" width="360" alt="The panel open under the bar: an F3000LFP at 88 %, giving 1950 W from AC with 1 h 12 min left, with its battery, input and output, the AC and DC switches, and the folded STATS and STATION SETTINGS blocks">
</p>

## Contents

- [Requirements](#requirements)
- [Connect a station](#connect-a-station)
  - [From pecron-monitor](#from-pecron-monitor)
  - [What is stored](#what-is-stored)
- [Use](#use)
  - [Ask before shutting down](#ask-before-shutting-down)
- [If the widget shows Offline](#if-the-widget-shows-offline)
  - [If the IP changed](#if-the-ip-changed)
- [Wi-Fi, Bluetooth or the cloud](#wi-fi-bluetooth-or-the-cloud)
  - [The cloud](#the-cloud)
- [Session limit](#session-limit)
- [Command line](#command-line)
- [Development](#development)
  - [Rules](#rules)
  - [Tests](#tests)
  - [Translations](#translations)
- [Vendored code](#vendored-code)
- [License](#license)

How it works inside, part by part, is in `docs/`:
[secrets](docs/01-secrets.md), [onboarding](docs/02-onboarding.md),
[discovery](docs/03-discovery.md), [transports](docs/04-transports.md),
the station's [fields](docs/telemetry-fields.md) and each model's
[specs](docs/station-specs.md).

## Requirements

The widget runs in the Omarchy shell; everything that talks to the station is
`pecron-bridge`, a Python script, so the computer needs:

| Package (Arch) | What it is for |
|----------------|----------------|
| `python` 3.14 or newer | Runs `pecron-bridge`. Older Python works over Wi-Fi and the cloud, but has no Bluetooth LE sockets. |
| `python-pycryptodome` | AES, which encrypts every packet to and from the station and the Pecron cloud sign-in. |
| `python-yaml` | Reads and writes `~/.config/pecron/config.yaml`. |
| `python-gobject` | Talks to BlueZ over D-Bus to find the station's Bluetooth address. Bluetooth only. |
| `bluez` | The Bluetooth service, with an adapter that is switched on. Bluetooth only. |
| `libsecret` and a Secret Service keyring, such as `gnome-keyring` | `secret-tool`, to keep the station's key encrypted. Without one, `systemd-creds` is used. |
| `systemd` | `systemd-creds` for the key when no keyring encrypts it, and `busctl` to check the keyring. |
| `iproute2` | `ip`, to find the home network when the plugin searches it for the station. |

The first three are needed by everyone; install them with

```bash
sudo pacman -S --needed python python-pycryptodome python-yaml
```

Omarchy installs `python-gobject`, `bluez`, `gnome-keyring` and `libsecret`
itself, and `systemd` and `iproute2` are part of Arch's base system.
Bluetooth is optional: without it the station is reached over Wi-Fi or the
cloud.

## Connect a station

You need the station on your Wi-Fi, this computer on the same network, and your
Pecron account.
Internet is needed only for this setup, because the station's `auth_key` can
only be fetched from the Pecron cloud.

1. Install the plugin and enable the widget:

   ```bash
   sudo pacman -S --needed python-pycryptodome python-yaml
   git clone https://github.com/mbilykov/pecron-omarchy-plugin-telemetry.git ~/.config/omarchy/plugins/michael.pecron
   omarchy-shell shell rescanPlugins
   omarchy plugin enable michael.pecron --section right
   ```

2. Click the widget. With no station connected, the panel shows Connect a
   station:
   1. **Sign in** with your Pecron app email and password, and pick the region.
      An account made with Google or Apple sign-in needs a password set in the
      Pecron app first. Tick Also use the Pecron cloud to keep the account for
      [the cloud](#the-cloud) right away.
   2. **Station.** With one station on the account this step is skipped. With
      several, you pick one. With none, you enter its Device Key (Pecron app:
      Device → ⚙️ → Device Info) and the plugin looks it up.
   3. **Network.** The plugin fetches the station's key and looks for it on
      this computer's network, and for its Bluetooth address. If it is not on
      the network but Bluetooth reaches it, it is connected over Bluetooth.
      Otherwise enter its IP from your router's client list, or Search again.
      With a typed IP, Save anyway keeps the setup for a station that is off
      right now.

The password is sent once, over the bridge's stdin, and is not saved unless you
ticked Also use the Pecron cloud. Between the steps only the cloud session is
kept, in the secret store, and it is dropped when the station is connected.

To connect another station, or start over, open the cog and use Disconnect
station. It removes the config and the station's key.

### From pecron-monitor

If [pecron-monitor]'s `--setup` already ran, its config can be imported instead:

```bash
cd ~/.config/omarchy/plugins/michael.pecron
./pecron-bridge import-config ~/Work/pecron-monitor/config.yaml
./pecron-bridge status
```

### What is stored

Setup writes `~/.config/pecron/config.yaml` with mode 600. It holds the
station's IP, name, device and product keys, region and control map, and the
name of the secret store, but not your account email or password.

The station's `auth_key` gives control of the station on your network, so it goes
to an encrypted secret store instead, the first one available that encrypts:

1. The Secret Service keyring (gnome-keyring, which Omarchy ships, KWallet or
   KeePassXC), through `secret-tool`. Look for "Pecron … auth_key" in Seahorse.
2. `systemd-creds --user`, as files in `~/.config/pecron/secrets/`, tied to this
   machine and its TPM.

Omarchy's keyring has no password, so you log in without a prompt, and a
keyring with no password is stored as plain text. The plugin notices and uses
`systemd-creds` instead. A config from an earlier version that keeps them in
such a keyring can move them with `./pecron-bridge secret-store systemd-creds`.

The choice is saved in `secret_store` and never changes by itself. With no
store available, setup refuses rather than write the key in plain text.

A config from an earlier version still has `auth_key` in plain text, and the
widget shows Key missing until you move it:

```bash
./pecron-bridge migrate-secrets
```

It removes the key from `config.yaml` only after reading it back from the store.

The cloud, when you turn it on, keeps your account email, password and
session in the same store, as "Pecron … cloud_email", "cloud_password" and
"cloud_token". Turning it off deletes them.

pecron-monitor's own `config.yaml`, if you used it, contains your email and
password in plain text. The plugin does not use that file after the import. To
remove them, delete the `email` and `password` lines or the whole file.

## Use

- Left click opens the panel, middle click refreshes.
- The keyboard works the whole panel. Arrow keys or h/j/k/l move a cursor,
  marked in the accent colour, over the switches, buttons, choices, checks and
  folding blocks: Up and Down go row by row, Left and Right along a row.
  Enter or Space works the one under the cursor. The first key shows the
  cursor, on the AC switch. On the settings page, Left and Right step a bar
  colour's level, Enter opens the language list, and the cloud's fields take
  the keys while the cursor is on them. Esc goes back from the settings, or
  closes the panel. Tab moves to the next panel on the bar, as elsewhere in
  Omarchy.
- Turning AC off always takes a second click within 5 s, because the station
  reads small loads as 0 W. DC asks for one only when it is carrying a load.
- `omarchy-shell michael.pecron toggle` toggles the panel from a keybinding.

Settings, in the widget's entry in `~/.config/omarchy/shell.json`. All but
`pollSeconds` can be changed from the cog on the panel:

| Key | Default | Meaning |
|-----|---------|---------|
| `pollSeconds` | `30` | Refresh interval, minimum 15. The open panel refreshes every 15 s. |
| `language` | `"system"` | `system` follows Setup > Language, falling back to English for a language with no translation; a code such as `en` or `uk` picks the file `i18n/<code>.json`. |
| `layout` | `"a2"` | Panel layout: `a2`, Battery first, or `flow`, the power flow from sources through the battery to the outlets (design B1). Any other value shows A2. |
| `powerUnit` | `"W"` | `W` or `kW`, for the bar and the samples in settings. |
| `gridVoltage` | `"230"` | Mains standard: `230` for 220–230 V, `110` for 110–120 V. Sets the normal voltage band, 207–253 V or 99–127 V, outside which bypass shows a warning, and picks the station's [specs](docs/station-specs.md) for that version of it. Set from the account region when a station connects: `110` for North America, `230` elsewhere. |
| `temperatureUnit` | `"C"` | `C` or `F`, for the battery temperature, the inverter's, battery's and charging board's on models that send them, and the cold-fault advice. The station reports °C; the panel converts. Set from the account region when a station connects, or on the first reading for one connected before: `F` for North America, `C` elsewhere and when the region is unknown. |
| `barItems` | `["soc", "time"]` | What the bar shows, from `soc`, `time`, `power`, `energy` and `runtime`, left to right in this order. Ticking one in settings adds it on the right. An empty list leaves the icon. |
| `chargingColor` | `true` | The bar's icons and values turn the theme's green while the station charges. Under BAR COLOURS in settings. |
| `lowChargeColor` | `true` | The bar's icons and values turn the theme's yellow at `lowCharge` and below, unless the station is charging. |
| `lowCharge` | `20` | Charge in percent where the yellow starts, 5 to 95 in steps of 5. |
| `criticalChargeColor` | `true` | The bar's icons and values turn the bar's urgent red at `criticalCharge` and below, over the yellow, unless the station is charging. |
| `criticalCharge` | `10` | Charge in percent where the red starts, 5 to 95 in steps of 5. |
| `powerGuard` | `false` | Shutdown and Reboot in the Omarchy menu ask first while AC or DC is on. Under COMPUTER in settings; see below. |
| `hiddenBlocks` | `[]` | Panel blocks left out, from `chart`, `stats` and `station_settings`. Unticked under PANEL BLOCKS in settings. A block not listed shows. |
| `chartSpan` | `"1h"` | How far back the CHARGE chart goes: `1h`, `6h` or `24h`. Picked on the chart. |
| `openBlocks` | `["chart"]` | Panel blocks left open, from the same ids. Saved when a block is opened or folded, so it stays as it was left, across restarts too. |

CHARGE, STATS and STATION SETTINGS, under the outputs, open and close on a
click on their title, or on the summary line they show while closed, and
stay as they were left. CHARGE
charts the charge over the last hour, 6 hours or day, picked above it, with
power in and out below on the same time axis. It shades the time on battery,
marks where AC input was lost (▼) or came back (▲), with the latest of the
week in a line below, such as "AC IN lost 3m ago · 20:08", and draws a dashed
forecast at the present rate for half as long again as the span. AC input
counts as there while the station says a charger is plugged in, it reads
above 0 W, or the outlets run in bypass; it counts as lost once two readings
45 s apart or more show none. STATS shows
energy in and out, net, time on battery and full charges for today, the
last 7 days or all the widget has tracked, and the station's own counters
(all time and this session, with rough lifetime losses). The 7 days have a
bar per day, in and out; point at one for its totals. The station reads
loads below about 20 W as 0 W and leaves them out of its counters, so a
faint bar behind out shows the charge drawn from the pack that day, from the
fall of its charge (the line under the bars says "from the pack ≈"), an
estimate from the rated capacity. The station keeps
no history, so the bridge keeps its own on every reading, in
`~/.local/state/pecron/history.json`: every reading of the last hour, a
point a minute for the last day, and energy and time on battery for the last
7 days and in all. Each run that goes to the station adds a line to
`~/.local/state/pecron/bridge.log`, the last 1000 kept: what it did, how it
ended and each step with its seconds, such as which link answered, to tell
where a slow or failed one spent its time. Energy comes from the
station's all-time counters; time on battery counts while the pack gives
power, not its own slow drain. STATION SETTINGS has the station's own settings,
such as ECO, buzzer, screen and key brightness, AC charging speed and when it
turns itself off: those of a fixed list its model has, with the options its
TSL gives (see [Station settings](docs/telemetry-fields.md#station-settings)).
Clicks apply at once in the panel and go to the station together 1.5 s
after the last one, in a single write confirmed by a reading
(`./pecron-bridge settings CODE=on|off|N ...`). A setting the station did not
take returns to its real value, with the reason under the outputs. A page taller than the screen
scrolls.

### Ask before shutting down

With COMPUTER > Ask before shutting down ticked, the widget adds two rows to
the top of the Omarchy menu's user file,
`~/.config/omarchy/extensions/omarchy-menu.jsonc`, between
`// pecron-power-guard` comments, and takes them out again when it is
unticked. They point Shutdown and Reboot at the widget
(`omarchy-shell michael.pecron.power ask shutdown`). The plain
`omarchy-system shutdown` runs after `||` if the shell or the widget is not
there.

If AC or DC is on in the latest reading, a dialog in the middle of the
focused screen asks: turn the outputs off and then shut down or reboot, shut
down or reboot and leave the outputs on, or cancel. Up and Down (or j and k,
Tab and Shift+Tab) move between the buttons, starting on the first, and Enter
or Space presses one. Esc or a click outside the dialog cancels. If turning the
outputs off fails, the dialog shows the reason and asks again. With every
output off, or the station offline, the action runs right away.

Only the menu's rows ask. `systemctl poweroff`, `omarchy-system shutdown` in a
terminal and reboots started by other scripts, such as after an update, do
not. The reading may be up to `pollSeconds` old, so an output turned on at the
station since then is missed. Rows of your own for `system.shutdown` or
`system.reboot` further down the file win over the widget's.

A fault the station reports, such as Fan Failure or Inverter Output Overload,
shows as a red banner at the top of the panel, with what to do about it, and
so does protection mode. The advice for overload and temperature follows the
F3000 manual; the rest is common practice. The fault names are the ones the
station sends, which differ from the alarm codes on its screen. The station
gives no fan state or speed: the screen has a fan symbol, but it is not sent.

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
| `no station connected yet` | Not connected yet | Follow [Connect a station](#connect-a-station) |
| `keyring is locked` | The panel shows Keyring locked | Click Unlock on the panel and enter the keyring password (`./pecron-bridge unlock`). Polls never ask for it by themselves |
| `auth_key is still in plain text` | Config from an earlier version | Run `./pecron-bridge migrate-secrets` |
| `auth_key is not in the secret store` | The key was deleted from the keyring | Disconnect the station from the cog and connect it again |
| `no Secret Service keyring` / `not available` | The saved store can't be reached | Start gnome-keyring, or install the one named in `secret_store` |
| `missing Python module` | Dependency not installed | Install the packages from step 1 |
| `bluetooth: asleep, sending no readings until an output is turned on` (`"asleep": true`) | With AC and DC off and no session for a minute or so, the station sleeps: it takes a Bluetooth login and commands, but sends no readings. Seen on an F3000LFP | The panel says Station asleep and keeps the outputs usable: turn AC or DC on there (`./pecron-bridge set ac on`) or at the station to wake it |
| `cloud: no internet connection` | This computer has no default route, as when the router is off: the cloud is not tried | Wait for the network, or use Wi-Fi or Bluetooth meanwhile |
| `cloud: station offline` | The cloud has not heard from the station either | The station is off or has lost its Wi-Fi |
| `cloud: daily cloud request limit reached` | The account's requests for the day are spent | The cloud is tried again after an hour; use Wi-Fi or Bluetooth meanwhile |
| `cloud: cloud sign-in failed` | The saved password no longer works | Turn Use the Pecron cloud off and on under the cog, and sign in again |

### If the IP changed

The router normally gives the station an address by DHCP, and it may change, for
example after the router restarts or the station stays off for a long time.

When the station stops answering at its saved IP, the plugin searches your home
network for it and saves the new IP, so the widget carries on by itself. That
poll takes about half a minute. It searches only on the network where the
station was connected, recognised by the router's MAC address, so a laptop
away from home never scans someone else's network. A search that finds
nothing waits 5 minutes before the next, then 10, 20, up to an hour, so a
station that is switched off costs little.

If the IP is reserved in your router, the search is not needed: clear Find it
when its IP changes under the cog (`./pecron-bridge ip-mode fixed`).

If the search can't find it, for example because the station moved to another
network:

1. Find the station's current IP in your router's client list. Compare it with
   `lan_ip` in `~/.config/pecron/config.yaml`.
2. If they differ, edit `lan_ip` in that file. No restart is needed; the next poll
   uses it.

Disconnecting the station from the cog and connecting it again works too, but
needs the Pecron account and internet.

## Wi-Fi, Bluetooth or the cloud

Under the cog, Station → Auto, Wi-Fi, Bluetooth or Cloud picks the connection
(`./pecron-bridge transport auto|wifi|bluetooth|cloud`). Auto, the default,
tries Wi-Fi first, Bluetooth when Wi-Fi does not answer, and the cloud last;
the header shows which one gave the reading. Picking Auto or Bluetooth looks
for the station's Bluetooth address first if none is saved, which takes up to
10 s.

Bluetooth needs Python 3.14 or newer, Bluetooth turned on, and the station
within about 10 m. The plugin never turns Bluetooth on. A reading over
Bluetooth takes about 12 s and a switch 14-19 s, against 2-3 s and 4-6 s over
Wi-Fi.

### The cloud

The cloud reaches the station from anywhere, as long as the station has its
Wi-Fi and internet. It is off until you tick Use the Pecron cloud under the cog
and sign in, because it keeps your account password: anyone with the account
can switch the outputs. Cloud appears among the choices once you are signed in.

- Readings show the age of the station's last report to the cloud. The station
  reports within seconds of a change and otherwise rarely, so a few minutes is
  normal.
- Pecron allows an account about 1280 cloud requests a day. The plugin asks at
  most every 75 s, and the header shows today's count, such as `65/1280`. From
  1000 it asks every 5 minutes and shows a banner, so the day's requests last.
- A switch through the cloud takes about 10-15 s to confirm.

## Session limit

The station refuses handshakes after a few sessions in a row, then recovers
within seconds. Sessions 12 s apart all succeeded; at 1-3 s apart most were
refused. `pecron-bridge` spaces its retries 5 s apart, and confirms a switch or
setting on the session that sent it rather than opening another, so a switch
usually takes 4-6 s. Right after a poll the station may refuse it; Auto then
moves on to Bluetooth, about 20 s in all. Anything else polling the station,
such as a running `pecron-monitor`, shares this limit.

## Command line

```bash
./pecron-bridge status
./pecron-bridge --chart-span 6h history # the widget's own history, no station needed; 1h, 6h or 24h
./pecron-bridge set ac on
./pecron-bridge set dc off
./pecron-bridge set ac dc off # both in one write
./pecron-bridge power-guard on # the menu's Shutdown and Reboot ask first; off takes them out
./pecron-bridge settings key_light_us=2 eco_onoff_us=off # station settings, in one write
./pecron-bridge ip-mode fixed # never search for a new IP; auto turns it back on
./pecron-bridge transport auto # or wifi, bluetooth or cloud
./pecron-bridge cloud enable  # asks for the account email and password
./pecron-bridge cloud disable # forget the account
./pecron-bridge forget        # remove the config and the station's key
./pecron-bridge unlock        # show the keyring's password prompt
./pecron-bridge secret-store systemd-creds # move the secrets, e.g. off a keyring with no password
```

Each run prints one JSON object and exits non-zero on failure. `setup` is the
panel's sign-in, one step per run with a JSON request on stdin; see the comment
at the top of `pecron-bridge`.

## Development

The plugin folder can be a symlink to a working copy in
`~/.config/omarchy/plugins`, but the shell keeps the loaded QML cached, so run `omarchy restart shell` after changing
any `.qml` or `.js` file. The bridge is picked up on its next run.

| File | Holds |
|------|-------|
| `Panel.qml` | The bar buttons, the panel window and switching between its pages |
| `Station.qml` | The latest reading, polling the bridge, and the AC/DC switches |
| `Preferences.qml` | The widget's settings, read from and saved to `shell.json` |
| `Model.js` | Formatting and computed values, with no QML |
| `pages/` | The readings pages (`Readings.qml` for layout A2, `FlowReadings.qml` for B1), the settings page and the setup page |
| `components/` | Building blocks shared by the pages, `Theme.qml` with their colors and sizes, and `Strings.qml`, which reads the translations |
| `i18n/` | The widget's text: `en.json`, and a file per other language, such as `uk.json` |
| `pecron-bridge` | The Python bridge the widget runs: setup, polls, switches and settings over Wi-Fi, Bluetooth or the cloud, one JSON object per run. Its commands are listed at the top; the code is in `pecron_bridge/` |
| `pecron_bridge/` | The bridge's modules: `cli` (commands and the JSON out), `station` (one station and its transports), `wifi`, `bluetooth` and `cloud` (the transports), `readings` (a raw reading made into the panel's), `tsl` (settings and fault names from the product's data model), `setup` (connecting a station), `discovery` (finding it when its IP changes), `config` and `store` (the config file and the secret store), `capacity`, `history` (the widget's own record for the chart and STATS), `power_guard`, `errors` and `common` |
| `tests/` | Tests for the bridge and `Model.js`, with every Pecron product's TSL in `tests/fixtures/`; the shell never loads them |
| `docs/` | How each part works and what was measured on the station: [secrets](docs/01-secrets.md), [onboarding](docs/02-onboarding.md), [discovery](docs/03-discovery.md), [transports](docs/04-transports.md), and the station's fields in [telemetry-fields.md](docs/telemetry-fields.md) |

### Rules

Every change keeps to these:

- Secrets never reach process arguments, logs, the bridge's JSON output or the
  git repository.
- The bridge keeps its contract: one JSON object on stdout per run.
- Every new vendored file is listed in `vendor/pecron_monitor/VENDORED.md`, and
  vendored code stays unmodified.
- The station's session limit applies to anything that connects to it. See
  [Session limit](#session-limit).
- Switching an output never reports success without a reading that confirms
  it, whatever the station's write result says.

### Tests

```bash
python -m pytest tests        # the bridge; needs python-pytest
node --test tests/*.test.mjs  # Model.js and the translations; needs Node.js 18 or later
ruff check .                  # lint, with ruff 0.16 and ruff.toml; vendor/ is left out
tests/qmllint.sh              # QML; needs qt6-declarative, Quickshell and the Omarchy shell
```

`tests/qmllint.sh` checks the QML against the shell's own modules
(`qs.Commons`, `qs.Ui`), from the installed shell or the one `OMARCHY_SHELL`
names, and Quickshell, as the shell checks itself. `.qmllint.ini` leaves out
one check, which reports only what qmllint cannot see; it says why. GitHub
Actions runs all four on every push and pull request
(`.github/workflows/tests.yml`), with the shell from Omarchy's repository at
the release the workflow names. They need no station or cloud account. The bridge tests run every
product's TSL from `tests/fixtures/products.json` through the same steps as
connecting a station, then check the settings, switches and readings it
gives; the `Model.js` tests run its helpers over the real catalogs in
`i18n/` and check that every language keeps English's placeholders.
`products.json` is the Pecron cloud's `productTSL` for its 51 products as of
2026-12-12, trimmed to what the code reads; see `tests/fixtures/README.md`.

### Translations

The widget's language is set under LANGUAGE in its settings: System
follows the language picked under Setup > Language, or a language can be
picked whatever the system uses. Either takes effect without a shell
restart. The text lives in `i18n/<code>.json`, one file per Omarchy language
code (`$OMARCHY_PATH/default/i18n/locales.json` lists them). Every file
there is offered in the settings after a shell restart, so a new language
needs only its file: its name, decimal separator and date format come from
that registry, and its plural rules from the shell's `Commons/Plural.js`. A
string missing from a language falls back to English, so a new language can
start with a few strings, and a system language with no file shows English.
Keep `%1`, `%2` in place, and give a counted string the plural forms its
language uses, as `fault.count` does in `uk.json`. Electrical units are
`unit.*` keys (Вт, кВт·год in Ukrainian); brand names stay as they are. The
bridge's own error messages stay in English.

## Vendored code

`vendor/pecron_monitor` holds the protocol code from [pecron-monitor], MIT licensed.
See its `VENDORED.md` for the version and how to update it.

## License

MIT, see [LICENSE](LICENSE).

[pecron-monitor]: https://github.com/attractify-logan/pecron-monitor
