# Part 1: Encrypted secrets

Status: done, for `auth_key` and for the cloud account once the cloud is on.

## Before

`~/.config/pecron/config.yaml` held the station's `auth_key` in plain text,
protected only by mode 600. The file's name, IP and control map are not secret.

## Design

Secrets go through one small store interface with two backends. A new config
takes the first one that is available and encrypts, and the choice is saved so
it never changes silently:

| Order | Backend | Available on |
|-------|---------|--------------|
| 1 | Secret Service, through `secret-tool` | Any provider of the API: gnome-keyring, KWallet, KeePassXC |
| 2 | `systemd-creds --user` | systemd with user credentials, using the TPM when there is one |

A keyring only encrypts when it has a password. Omarchy sets up gnome-keyring's
default keyring without one, so you log in with no prompt, and gnome-keyring
then writes that keyring to `~/.local/share/keyrings/` as plain text. The
bridge tells the two apart by the file's start, `GnomeKeyring` for an
encrypted file and `[keyring]` for a plain one, and on such a setup a new
config uses `systemd-creds`. A keyring it can't inspect, such as KWallet or
KeePassXC, counts as encrypted.

If no store is available, the bridge refuses and explains. If only a keyring
with no password is, it is used, still apart from `config.yaml`.

| Secret | Stored when |
|--------|-------------|
| `auth_key` | Always |
| `cloud_email`, `cloud_password` | The cloud transport is enabled |
| `cloud_token`, the session, with its expiry | The cloud transport is enabled |
| `session`, the sign-in between setup steps | During setup only |

Everything else stays in `config.yaml`.

- **Secret Service:** secrets are looked up by attributes such as `service=pecron`,
  `device=<device_key>` and `kind=auth_key`.
- **systemd-creds:** each secret is an encrypted file in `~/.config/pecron/secrets/`
  with mode 600.

Either way, secrets travel over stdin and stdout, never as process arguments.

Steps, all done:

1. Add the store interface and both backends to the bridge.
2. Read `auth_key` from the store, with a clear error if it is missing.
3. Add `pecron-bridge migrate-secrets`, which moves `auth_key` out of
   `config.yaml` and removes it from the file once reading it back from the store succeeds.
4. Show a locked or unavailable store in the panel as its own state, not as
   Offline.

## How it works

- `pecron-bridge secret-store systemd-creds` moves an existing config's
  secrets: it copies them, reads them back, switches `secret_store`, and only
  then deletes them from the old store, for a config made before the bridge
  checked whether the keyring encrypts. Reading the key from `systemd-creds`
  takes about 0.7 s a poll with the TPM.

- The chosen backend is saved as `secret_store` in `config.yaml`, as
  `secret-service` or `systemd-creds`. If that backend is unavailable later, the
  bridge reports it and does not try the other one.
- Secrets are filed under the device key, or the station's name when there is
  none.
- `import-config` stores `auth_key` and reads it back before writing
  `config.yaml`, so a failed store leaves no config behind.
- `config.yaml` is rewritten through a temporary file in the same folder, so it
  is never half-written or briefly readable by others.
- Failures to read a secret add a `store` field to the bridge's JSON: `locked`,
  `unavailable` or `missing`. The panel shows Keyring locked, No keyring or Key
  missing with a lock icon, at once rather than after two polls, and does not
  count it as a missed poll of the station.
- Each store helper call times out after 10 s, so a stuck helper can't stall a
  poll.

## What this protects

Secrets are encrypted at rest, unless they sit in a keyring with no password. A copied disk, backup or config file does not
expose them. With `systemd-creds` they are also tied to the machine, so after
moving to a new computer you sign in again.

It does not protect against a program running as your user while the secrets are
available, because such a program can ask for them too. The widget polls in the
background, so this applies to any store that does not ask for a password on
every read, including a custom vault.

## Prompts

`secret-tool lookup` asks to unlock a locked keyring, which a background poll
must never do. So before each lookup the bridge reads the default collection's
`Locked` property over D-Bus with `busctl`, which never prompts, and reports
`locked` instead of looking up. Secrets are stored in the default collection,
so that is the one checked.

The panel then shows a Keyring locked banner with an Unlock button. Only that
click runs `pecron-bridge unlock`, which calls `secret-tool search --unlock`
for the station's key: the keyring shows its own password prompt, and the
bridge waits up to 2 minutes for it. This matters when gnome-keyring restarts
during a session, after a crash for example: the new daemon has no login
password, so the keyring stays locked until it is unlocked by hand.

## Answered

- Whether the keyring unlocks at login after fingerprint or auto-login. On
  Omarchy it has no password, so it is open from the start, and a new config
  keeps its secrets in `systemd-creds` instead. A keyring is found locked only
  after gnome-keyring restarts mid-session, as after a crash; Unlock on the
  panel opens it, and with no password it opens without a prompt.
