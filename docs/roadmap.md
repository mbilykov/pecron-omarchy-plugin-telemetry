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
| 4 | [Bluetooth and cloud transports](04-transports.md) | Bluetooth done, cloud planned | 1, 2 |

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
