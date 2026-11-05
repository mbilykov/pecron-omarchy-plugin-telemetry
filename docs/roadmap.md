# Roadmap

Goal: the plugin handles the whole cycle by itself, with no separate
pecron-monitor install. You sign in once from the panel, the plugin finds the
station, keeps its secrets encrypted, and works over Wi-Fi, Bluetooth or the
cloud.

| # | Part | Status | Depends on |
|---|------|--------|------------|
| 0 | Local Wi-Fi telemetry and AC/DC control | Done | |
| 1 | [Encrypted secrets](01-secrets.md) | Done | |
| 2 | [Device onboarding](02-onboarding.md) | Done | 1 |
| 3 | [Automatic discovery](03-discovery.md) | Done | 2 |
| 4 | [Bluetooth and cloud transports](04-transports.md) | Done | 1, 2 |

Secrets come first so that onboarding never writes a password in plain text,
not even temporarily.

## Rules for every part

- Secrets never reach process arguments, logs, the bridge's JSON output or the
  git repository.
- The bridge keeps its contract: one JSON object on stdout per run.
- Every new vendored file is listed in `vendor/pecron_monitor/VENDORED.md`, and
  vendored code stays unmodified.
- The station's session limit applies to anything that connects to it. See
  "Session limit" in the [README](../README.md).
- Switching an output never reports success without a reading that confirms it.

## Ideas

Not planned yet; in no particular order.

- **Panel blocks.** The readings page becomes a stack of blocks, each one:
  - shown or hidden from the settings page (PANEL BLOCKS: Stats and
    Station settings so far);
  - collapsible to a single line with its key figure, such as "88 % · empty
    ≈ 14:36" for the chart, the state kept across restarts.
  Candidates, besides the existing battery, input/output, outputs and
  station settings, which already folds:
  - **Chart**, as in design D (Trend and forecast): charge over the last hour
    and a dashed forecast to empty or full, with when AC input was lost or
    came back. Needs the plugin's own history, a sample per poll, because
    the station keeps none.
  - **Statistics**: the STATS block shows the station's counters for its
    session and all time, with totals and full charges. Still to add: the
    same since this widget was connected, from a baseline saved at setup,
    and per day or week from the history; net energy, rough lifetime
    losses, how often it ran on battery.
- **Other layouts:** C Rings, E Terminal. B1, Flow, is in.
- **Tooling:** tests for `Model.js` and the bridge (none exist yet),
  `qmllint`, `ruff`.
