# Part 3: Automatic discovery

Status: planned. Requires [device onboarding](02-onboarding.md).

## Today

Setup already searches the network once, when the panel connects a station:
see "Search" in [onboarding](02-onboarding.md). The bridge's `find_station`
does it, with the home-network and handshake safeguards below.

After that the IP is fixed in `lan_ip`. If it changes, the widget stays Offline
until the file is edited or the station is connected again.

## Plan

A new setting decides how the address is handled:

| `lan_ip_mode` | Behaviour |
|---------------|-----------|
| `fixed` | The IP is reserved in the router. Discovery never runs. |
| `auto` | Discovery runs when the saved IP stops answering. |

Onboarding asks which one applies. `fixed` is recommended when the router
supports DHCP reservation.

In `auto` mode:

1. Polls fail against the saved IP.
2. The bridge checks that it is on the station's home network.
3. It scans the subnet for hosts with TCP port 6607 open.
4. It completes the encrypted handshake with each candidate using `auth_key`.
   Only the real station passes, so an open port alone is never trusted.
5. It saves the new IP and carries on.

## Safeguards

- **Home network only.** The bridge records the network during onboarding, for
  example the gateway's MAC address, and never scans anywhere else. A laptop in
  a cafe must not probe a stranger's network.
- **Rate limit.** At most one scan per several minutes. A station that is
  switched off must not cause scans on every poll.
- **Right interface.** Scan the default route's subnet, not Docker bridges.
- **Session limit.** Handshakes count against the station's limit, so they are
  spaced out.

## Bridge changes

Reuse `find_station`, which already scans only the default route's private
network and confirms the station by handshake. Still missing: recording the
home network at setup, the rate limit, and saving the new IP.

## Open question

How to tell "switched off" from "IP changed" before scanning. The rate limit
keeps the cost low, so a scan may be the simplest test.
