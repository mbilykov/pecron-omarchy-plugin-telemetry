"""The command line: one JSON object on stdout per run."""

import argparse
import json
import logging
import os
import time

from .capacity import track_capacity
from .cloud import cloud_usage
from .common import session_lock
from .config import (
    DEFAULT_CONFIG,
    IP_MODES,
    TRANSPORT_MODES,
    import_config,
    ip_mode,
    migrate_secrets,
    move_secrets,
    transport_mode,
)
from .discovery import relocate, remember_home
from .errors import BridgeError, NotConfigured, SetupError, StationAsleep, StoreError
from .history import CHART_SPANS, DEFAULT_CHART_SPAN, read_history, record_history
from .power_guard import set_power_guard
from .readings import GRID_SETTINGS, SWITCH_CODES, held_beside_grid
from .setup import (
    Setup,
    cloud_disable,
    cloud_enable,
    forget,
    read_credentials,
    read_request,
    set_ip_mode,
    set_transport,
    unlock,
)
from .station import Station


def status(config_path, station):
    # The cloud comes last: a station found nearby, even at a new IP, beats a
    # copy of what it last reported.
    reading = station.read(cloud=False)
    if reading is not None:
        remember_home(config_path, station.device)
        reading = {**reading, "lan_ip": station.device.get("lan_ip")}
    else:
        reading = relocate(config_path, station)
    if reading is None:
        reading = station.read(cloud=True)
        if reading is not None:
            reading = {**reading, "lan_ip": station.device.get("lan_ip")}
    if reading is None:
        reasons = [station.skipped] if station.skipped else []
        reasons += [f"{name}: {t.last_error}" for name, t in station.transports if getattr(t, "last_error", "")]
        message = "station unreachable" + (f" ({'; '.join(reasons)})" if reasons else "")
        if any(getattr(t, "asleep", False) for _, t in station.transports):
            raise StationAsleep(message)
        raise BridgeError(message)
    return {
        "ok": True,
        "name": station.name,
        "lan_ip_mode": ip_mode(station.device),
        "transport_mode": transport_mode(station.device),
        "bluetooth": bool(station.device.get("ble_address")),
        "cloud": bool(station.device.get("cloud")),
        "region": station.device.get("region") or "na",
        **cloud_usage(station.device),
        **reading,
    }


# Runs kept in the log: a few hours of polls every 15 s.
LOG_KEEP = 1000


def bridge_log_path():
    state = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    return os.path.join(state, "pecron", "bridge.log")


def log_run(args, station, result, error):
    """One line of JSON in bridge.log for a run that went to the station:
    when, what, how it ended, and each step with its seconds, to tell
    afterwards where a slow or failed one spent its time. The oldest go
    past LOG_KEEP."""
    what = [args.command]
    if args.command == "set":
        what += [*args.outputs, args.state]
    elif args.command == "settings":
        what += args.changes
    result = result or {}
    entry = {
        "at": time.strftime("%Y-%m-%d %H:%M:%S"),
        "run": " ".join(what),
        "s": round(time.monotonic() - station.started, 1),
        "ok": result.get("ok") if error is None else False,
        "transport": result.get("transport"),
        "error": error or result.get("error"),
        "steps": station.trace,
    }
    path = bridge_log_path()
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "a+", encoding="utf-8") as handle:
            handle.write(json.dumps(entry, ensure_ascii=False) + "\n")
            handle.seek(0)
            lines = handle.readlines()
        if len(lines) > LOG_KEEP * 1.2:
            staging = f"{path}.{os.getpid()}.tmp"
            with open(staging, "w", encoding="utf-8") as handle:
                handle.writelines(lines[-LOG_KEEP:])
            os.replace(staging, path)
    except OSError:
        pass  # Not worth failing a run over.


def run(args):
    config = os.path.abspath(os.path.expanduser(args.config))
    if args.command == "history":
        return read_history(args.chart_span)
    if args.command == "power-guard":
        return set_power_guard(args.state == "on")
    if args.command == "import-config":
        return import_config(os.path.expanduser(args.source), config)
    if args.command == "migrate-secrets":
        return migrate_secrets(config)
    if args.command == "forget":
        return forget(config)
    if args.command == "unlock":
        return unlock(config)
    if args.command == "secret-store":
        return move_secrets(config, args.store)
    if args.command == "ip-mode":
        return set_ip_mode(config, args.mode)
    if args.command == "transport":
        return set_transport(config, args.mode)
    if args.command == "cloud":
        if args.action == "enable":
            return cloud_enable(config, read_credentials())
        return cloud_disable(config)
    logging.disable(logging.CRITICAL)
    if args.command == "setup":
        return Setup(config).run(read_request())
    station = Station.from_config(config, args.grid)
    with session_lock():
        station.note("session lock taken")
        result, error = None, None
        try:
            if args.command == "set":
                result = station.apply(args.outputs, args.state == "on")
            elif args.command == "settings":
                result = station.settings(args.changes)
            else:
                result = status(config, station)
        except Exception as raised:
            error = str(raised) or type(raised).__name__
            raise
        finally:
            log_run(args, station, result, error)
        # Under the lock, so two runs never count the same reading.
        if result.get("soc") is not None:
            now = time.time()
            result["measured_capacity"] = track_capacity(station.device, result, now)
            result["history"] = record_history(station.device, result, now, span=args.chart_span)
            # A single reading of 0 W from the grid does not make a pack
            # beside it discharge; the history knows the grid is there.
            # (Power from PV holds it steady in snapshot itself.)
            if result["history"].get("ac_in") is True:
                result.update(held_beside_grid(result))
        return result


def main():
    parser = argparse.ArgumentParser(description="Pecron local bridge")
    parser.add_argument("--config", default=DEFAULT_CONFIG)
    parser.add_argument("--grid", choices=sorted(GRID_SETTINGS),
                        help="the panel's Grid voltage, for the spec-sheet ratings; "
                             "from the account region when left out")
    parser.add_argument("--chart-span", choices=list(CHART_SPANS), default=DEFAULT_CHART_SPAN,
                        help="how far back the chart in the history goes")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("status")
    commands.add_parser("history", help="the history as it stands, with no reading")
    setter = commands.add_parser("set")
    setter.add_argument("outputs", nargs="+", choices=sorted(SWITCH_CODES), metavar="OUTPUT")
    setter.add_argument("state", choices=("on", "off"))
    settings = commands.add_parser("settings")
    settings.add_argument("changes", nargs="+", metavar="CODE=VALUE")
    importer = commands.add_parser("import-config")
    importer.add_argument("source")
    commands.add_parser("migrate-secrets")
    commands.add_parser("setup")
    commands.add_parser("forget")
    commands.add_parser("unlock")
    secret_store = commands.add_parser("secret-store")
    secret_store.add_argument("store", choices=("secret-service", "systemd-creds"))
    mode = commands.add_parser("ip-mode")
    mode.add_argument("mode", choices=IP_MODES)
    transport = commands.add_parser("transport")
    transport.add_argument("mode", choices=TRANSPORT_MODES)
    cloud = commands.add_parser("cloud")
    cloud.add_argument("action", choices=("enable", "disable"))
    guard = commands.add_parser("power-guard")
    guard.add_argument("state", choices=("on", "off"))
    args = parser.parse_args()

    try:
        result = run(args)
    except NotConfigured as error:
        result = {"ok": False, "error": str(error), "configured": False}
    except SetupError as error:
        result = {"ok": False, "error": str(error), "setup": error.kind}
    except StoreError as error:
        result = {"ok": False, "error": str(error), "store": error.kind}
    except StationAsleep as error:
        result = {"ok": False, "error": str(error), "asleep": True}
    except BridgeError as error:
        result = {"ok": False, "error": str(error)}
    except Exception as error:  # noqa: BLE001 - the widget has only this one channel for errors
        result = {"ok": False, "error": f"{type(error).__name__}: {error}"}
    print(json.dumps(result), flush=True)
    return 0 if result.get("ok") else 1

