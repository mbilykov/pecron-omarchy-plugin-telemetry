"""Helpers every part of the bridge uses: numbers from the station, the vendored
pecron-monitor code, progress lines, and the lock that serializes runs."""

import fcntl
import os
import sys

from .errors import BridgeError

# The plugin's folder, which holds this package, vendor/ and station-specs.json.
PLUGIN_DIR = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
VENDOR_DIR = os.path.join(PLUGIN_DIR, "vendor", "pecron_monitor")


def number(value):
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def rounded(value, digits=0):
    parsed = number(value)
    if parsed is None:
        return None
    return round(parsed) if digits == 0 else round(parsed, digits)


def nested(kv, group, key):
    values = kv.get(group)
    return values.get(key) if isinstance(values, dict) else None


def missing_module(error):
    return BridgeError(
        f"missing Python module {error.name}; install python-pycryptodome and python-yaml"
    )


def vendored(*names):
    """Import modules from vendor/pecron_monitor."""
    if VENDOR_DIR not in sys.path:
        sys.path.insert(0, VENDOR_DIR)
    try:
        return [__import__(name) for name in names]
    except ImportError as error:
        raise missing_module(error) from error


def progress(text):
    """A line on stderr saying what a long step is doing, for the setup form
    to show while it waits. stdout keeps its one JSON object."""
    print(f"progress: {text}", file=sys.stderr, flush=True)


def session_lock():
    """Serialize bridge runs: a click can land while a poll holds the session."""
    runtime = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
    # Held open, and so locked, until the caller closes it.
    handle = open(os.path.join(runtime, f"pecron-bridge-{os.getuid()}.lock"), "w")  # noqa: SIM115
    fcntl.flock(handle, fcntl.LOCK_EX)
    return handle
