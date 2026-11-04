# Part 3: Automatic discovery

Status: done.

## Before

Setup searched the network once, when the panel connected a station. After that
the IP was fixed in `lan_ip`, and if it changed the widget stayed Offline until
the file was edited or the station connected again.

## Design

`lan_ip_mode` in `config.yaml` decides how the address is handled:

| `lan_ip_mode` | Behaviour |
|---------------|-----------|
| `auto` | Default. A search runs when the saved IP stops answering. |
| `fixed` | The IP is reserved in the router. No search ever runs. |

The plan had onboarding ask which one applies. Instead setup saves `auto`, and
"Find it when its IP changes" under the cog, or `pecron-bridge ip-mode`,
switches it. A search that never runs costs nothing, so asking at setup only
added a step.

In `auto` mode, `status`:

1. Reads the station at the saved IP, with the usual retries.
2. If that fails, checks that the default gateway's MAC is the one saved as
   `home_gateway`, and that the backoff allows a search.
3. Runs `find_station`, the same search setup uses: hosts on the default
   route's private network with TCP 6607 open, each confirmed by the handshake
   with `auth_key` and a reading.
4. Saves the new `lan_ip` and answers with the reading, plus `"lan_ip_changed":
   true`.

The poll that finds the station takes about 26 s on an F3000LFP: 15 s of
retries at the old IP and the rest for the search.

## Safeguards

- **Home network only.** `home_gateway` is the router's MAC address, saved by
  setup when the station answers, or by the first good poll for a config from
  before this existed. Without it, or on another network with the same subnet,
  no search runs.
- **Backoff.** A search that finds nothing waits 5 min before the next, then 10,
  20, up to 60. A found station resets it. The state lives in
  `$XDG_RUNTIME_DIR/pecron-search-<uid>.json`, so a reboot starts afresh.
- **Right interface.** Only the default route's interface is searched, never
  Docker bridges or VPNs, and only a private network of at most 1024
  addresses.
- **Session limit.** The search runs inside the bridge's session lock, and
  only candidates with the port open get a handshake.

## Open question

How to tell "switched off" from "IP changed" before scanning. The backoff keeps
the cost low, so the scan is the test for now.
