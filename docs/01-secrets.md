# Part 1: Encrypted secrets

Status: planned.

## Today

`~/.config/pecron/config.yaml` holds the station's `auth_key` in plain text,
protected only by mode 600. The file's name, IP and control map are not secret.

## Plan

Secrets go through one small store interface with two backends. The first
available one is used, and the choice is saved so it never changes silently:

| Order | Backend | Available on |
|-------|---------|--------------|
| 1 | Secret Service, through `secret-tool` | Any provider of the API: gnome-keyring, KWallet, KeePassXC |
| 2 | `systemd-creds --user` | systemd with user credentials, using the TPM when there is one |

gnome-keyring is in Omarchy's base packages, so most installs use backend 1. A
machine without it falls back to backend 2. `systemd-creds --user` was tested with
dummy data on this laptop (systemd 262, with a TPM): the round trip works.

If neither is available, the bridge refuses and explains. It does not fall back
to plain text.

| Secret | Stored when |
|--------|-------------|
| `auth_key` | Always |
| Account email | The cloud transport is enabled |
| Account password | The cloud transport is enabled |

Everything else stays in `config.yaml`.

- **Secret Service:** secrets are looked up by attributes such as `service=pecron`,
  `device=<device_key>` and `kind=auth_key`.
- **systemd-creds:** each secret is an encrypted file in `~/.config/pecron/secrets/`
  with mode 600.

Either way, secrets travel over stdin and stdout, never as process arguments.

Steps:

1. Add the store interface and both backends to the bridge.
2. Read `auth_key` from the store, with a clear error if it is missing.
3. Add `pecron-bridge migrate-secrets`, which moves `auth_key` out of
   `config.yaml` and removes it from the file once reading it back from the store succeeds.
4. Show a locked or unavailable store in the panel as its own state, not as
   Offline.

## What this protects

Secrets are encrypted at rest. A copied disk, backup or config file does not
expose them. With `systemd-creds` they are also tied to the machine, so after
moving to a new computer you sign in again.

It does not protect against a program running as your user while the secrets are
available, because such a program can ask for them too. The widget polls in the
background, so this applies to any store that does not ask for a password on
every read, including a custom vault.

## Open questions

- Whether the keyring unlocks without a prompt at login on this setup, for
  example after fingerprint or auto-login. A background poll must not trigger
  password prompts.
