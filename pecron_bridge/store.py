"""Where secrets live: the Secret Service keyring or systemd-creds, one entry per
station and kind. See docs/01-secrets.md."""

import os
import shutil
import subprocess

from .errors import StoreError

SECRET_FIELDS = ("auth_key",)
# Kept only while the cloud transport is enabled: the account, to sign in
# again when the token runs out, and the token itself.
CLOUD_SECRETS = ("cloud_email", "cloud_password", "cloud_token")
# A secret-store helper that hangs, for example on a prompt, must not stall
# the poll.
STORE_TIMEOUT = 10.0
# `unlock` waits this long for the password to be typed into the prompt.
UNLOCK_TIMEOUT = 120.0
# The cloud session between setup steps is filed under this name, apart from
# any station.
SESSION_OWNER = "account"
SESSION_KIND = "session"


def helper(argv, value=None, timeout=STORE_TIMEOUT):
    """Run a store helper, passing any secret on stdin. Returns (code, stdout)."""
    try:
        # No check: the caller reads the exit code, which differs by helper.
        done = subprocess.run(  # noqa: PLW1510
            argv,
            input=value,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
    except subprocess.TimeoutExpired as error:
        raise StoreError("unavailable", f"{argv[0]} timed out") from error
    except OSError as error:
        raise StoreError("unavailable", f"cannot run {argv[0]}: {error.strerror}") from error
    return done.returncode, done.stdout


class SecretService:
    """gnome-keyring, KWallet, KeePassXC or any other Secret Service provider."""

    name = "secret-service"
    BUS = "org.freedesktop.secrets"
    DEFAULT = "/org/freedesktop/secrets/aliases/default"

    def available(self):
        if not shutil.which("secret-tool") or not shutil.which("busctl"):
            return False
        try:
            self.locked()
        except StoreError:
            return False
        return True

    def locked(self):
        # Reading the property never prompts, while secret-tool lookup would
        # ask to unlock, and a background poll must not raise a prompt.
        code, out = helper(
            ["busctl", "--user", "get-property", self.BUS, self.DEFAULT,
             "org.freedesktop.Secret.Collection", "Locked"]
        )
        if code != 0:
            raise StoreError("unavailable", "no Secret Service keyring; is gnome-keyring running?")
        return out.split() == ["b", "true"]

    @staticmethod
    def attributes(device, kind):
        return ["service", "pecron", "device", device, "kind", kind]

    # gnome-keyring's file for a collection with a password starts with this;
    # one with no password is written as plain text, starting "[keyring]".
    ENCRYPTED_MAGIC = b"GnomeKeyring\n\r\0\n"

    def encrypted(self):
        """False when the default collection is a gnome-keyring file with no
        password, which keeps its secrets in plain text on disk. Omarchy sets
        the keyring up that way, for logging in without a prompt. True when it
        can't be told, as with KWallet or KeePassXC."""
        data = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
        folder = os.path.join(data, "keyrings")
        try:
            with open(os.path.join(folder, "default"), encoding="utf-8") as handle:
                name = handle.read().strip()
            with open(os.path.join(folder, f"{name}.keyring"), "rb") as handle:
                head = handle.read(len(self.ENCRYPTED_MAGIC))
        except (OSError, ValueError):
            return True
        return not name or not head.startswith(b"[keyring]")

    def get(self, device, kind):
        if self.locked():
            raise StoreError("locked", "keyring is locked; unlock it to reach the station")
        code, out = helper(["secret-tool", "lookup", *self.attributes(device, kind)])
        return out if code == 0 and out else None

    def put(self, device, kind, value):
        if self.locked():
            raise StoreError("locked", "keyring is locked; unlock it and try again")
        label = f"Pecron {device} {kind}"
        code, _ = helper(
            ["secret-tool", "store", f"--label={label}", *self.attributes(device, kind)], value
        )
        if code != 0:
            raise StoreError("unavailable", "secret-tool could not store the secret")

    def delete(self, device, kind):
        if self.locked():
            raise StoreError("locked", "keyring is locked; unlock it and try again")
        helper(["secret-tool", "clear", *self.attributes(device, kind)])


class SystemdCreds:
    """Files encrypted by systemd-creds --user, tied to this machine."""

    name = "systemd-creds"

    def encrypted(self):
        return True

    def usable(self):
        # The probe in available() costs an encryption, a quarter second; a
        # store already in use reports its own failures on decrypt.
        return bool(shutil.which("systemd-creds"))

    def __init__(self, folder):
        self.folder = folder

    def available(self):
        if not shutil.which("systemd-creds"):
            return False
        code, _ = helper(
            ["systemd-creds", "--user", "encrypt", "--name=pecron-probe", "-", "-"], "probe"
        )
        return code == 0

    def path(self, device, kind):
        safe = "".join(c if c.isalnum() or c in "-_" else "_" for c in device)
        return os.path.join(self.folder, f"{safe}.{kind}.cred")

    @staticmethod
    def credential(device, kind):
        return f"--name=pecron-{device}-{kind}"

    def get(self, device, kind):
        path = self.path(device, kind)
        if not os.path.exists(path):
            return None
        code, out = helper(
            ["systemd-creds", "--user", "decrypt", self.credential(device, kind), path, "-"]
        )
        if code != 0:
            raise StoreError("unavailable", f"systemd-creds could not decrypt {path}")
        return out or None

    def put(self, device, kind, value):
        os.makedirs(self.folder, mode=0o700, exist_ok=True)
        path = self.path(device, kind)
        staging = path + ".new"
        code, _ = helper(
            ["systemd-creds", "--user", "encrypt", self.credential(device, kind), "-", staging],
            value,
        )
        if code != 0:
            raise StoreError("unavailable", "systemd-creds could not encrypt the secret")
        os.chmod(staging, 0o600)
        os.replace(staging, path)

    def delete(self, device, kind):
        try:
            os.unlink(self.path(device, kind))
        except FileNotFoundError:
            pass


def stores(config_path):
    """Every backend, in the order a new config picks them."""
    folder = os.path.join(os.path.dirname(config_path), "secrets")
    return [SecretService(), SystemdCreds(folder)]


def saved_store(config_path, device):
    """The backend config.yaml names. It is never swapped for another one."""
    name = device.get("secret_store")
    for store in stores(config_path):
        if store.name == name:
            if not getattr(store, "usable", store.available)():
                raise StoreError("unavailable", f"secret store {name} is not available")
            return store
    raise StoreError("missing", f"unknown secret_store {name!r} in {config_path}")


def new_store(config_path):
    """The store for a new config: the keyring when it encrypts, else
    systemd-creds, else a keyring that does not encrypt, which is still kept
    apart from config.yaml and is reported as not encrypted."""
    available = [store for store in stores(config_path) if store.available()]
    for store in available:
        if store.encrypted():
            return store
    if available:
        return available[0]
    raise StoreError(
        "unavailable",
        "no secret store: install gnome-keyring (libsecret) or use systemd with user credentials",
    )


def device_id(device):
    """What a station's secrets are filed under."""
    return str(device.get("device_key") or device.get("name") or "default")


def save_secrets(store, device, secrets):
    """Store each secret and read it back, so a config is only rewritten once
    its secrets are known to be retrievable."""
    for kind, value in secrets.items():
        store.put(device_id(device), kind, value)
        if store.get(device_id(device), kind) != value:
            raise StoreError("unavailable", f"{store.name} did not return the stored {kind}")
