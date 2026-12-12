"""The pack's usable capacity, measured from the charge it gives between readings."""

import json
import os

from .common import number

# The pack's real capacity, counted in amp-hours: the charge that flows while
# the station's charge moves by at least CAPACITY_MIN_SPAN points, in one
# direction, with no gap in the readings. See track_capacity.
CAPACITY_MIN_SPAN = 20
# Readings further apart than this break the count: the current between them
# is unknown. Covers the cloud's slowest pace.
CAPACITY_MAX_GAP = 330
# Measurements kept, and how many of the latest give the median shown.
CAPACITY_KEEP = 12
CAPACITY_MEDIAN_OF = 5
# A measurement this far off the rated capacity is a counting error.
CAPACITY_PLAUSIBLE = (0.7, 1.1)
# The percent a run may count between. Past these the station corrects its own
# count at the cutoff, and the percent jumps with no charge behind it: an LFP
# pack's flat voltage leaves it unsure until then. A jump counted as charge
# makes a new pack look worn.
CAPACITY_EDGE = (5, 95)


def capacity_state_path():
    state = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    return os.path.join(state, "pecron", "capacity.json")


def track_capacity(device, reading, now):
    """Count the pack's charge between changes of the station's charge
    percent, and return the measured capacity for the panel.

    Each reading adds its slice of current × time to the open run, which
    starts and ends where the percent changes, so the station's whole-point
    steps cost no accuracy. Only changes inside CAPACITY_EDGE count, so the
    station's correction at full or at empty does not. A run ends when the
    percent turns back or a gap breaks the readings; one that spanned
    CAPACITY_MIN_SPAN points or more yields capacity = amp-hours / span.

    The open run's readings go to capacity-run.jsonl, which becomes
    capacity-last-run.jsonl with the outcome when the run ends, so an odd
    measurement can be checked step by step."""
    soc, current = number(reading.get("soc")), number(reading.get("current"))
    at = number(reading.get("read_at")) or now
    path = capacity_state_path()
    run_log = os.path.join(os.path.dirname(path), "capacity-run.jsonl")
    try:
        with open(path, encoding="utf-8") as handle:
            state = json.load(handle)
    except (OSError, ValueError):
        state = {}
    if not isinstance(state, dict) or state.get("device") != device.get("device_key"):
        state = {"device": device.get("device_key"), "estimates": []}
    nominal_v = number(reading.get("nominal_v"))
    rated_ah = number(reading.get("capacity_wh")) / nominal_v if nominal_v and reading.get("capacity_wh") else None

    def log(entry, mode="a"):
        try:
            os.makedirs(os.path.dirname(run_log), exist_ok=True)
            with open(run_log, mode, encoding="utf-8") as handle:
                handle.write(json.dumps(entry) + "\n")
        except OSError:
            pass  # A debugging aid, not worth failing a reading over.

    def close(run, reason):
        if not run:
            return
        span = run["to"] - run["from"]
        ah = run["to_ah"] / (span / 100) if span else None
        low, high = CAPACITY_PLAUSIBLE
        if abs(span) < CAPACITY_MIN_SPAN:
            outcome = "short"
        elif rated_ah and not low * rated_ah <= ah <= high * rated_ah:
            outcome = "implausible"
        else:
            outcome = "kept"
            state["estimates"] = (state.get("estimates", []) + [
                {"at": round(at), "ah": round(ah, 2), "from": run["from"], "to": run["to"]}
            ])[-CAPACITY_KEEP:]
        log({"closed": reason, "outcome": outcome, "from": run["from"], "to": run["to"],
             "to_ah": round(run["to_ah"], 3), "ah": round(ah, 2) if ah else None,
             "rated_ah": round(rated_ah, 2) if rated_ah else None})
        try:
            os.replace(run_log, os.path.join(os.path.dirname(path), "capacity-last-run.jsonl"))
        except OSError:
            pass

    if soc is not None and current is not None:
        last, run = state.get("last"), state.get("run")
        step = at - last["t"] if last else None
        if step is not None and step <= 0:
            pass  # The same reading again, as the cloud relays it.
        else:
            low, high = CAPACITY_EDGE
            if step is not None and step <= CAPACITY_MAX_GAP:
                if run:
                    run["ah"] += (last["current"] + current) / 2 * step / 3600
                if soc != last["soc"]:
                    # Against the last reading, not the run's end: past the
                    # edge the run's end stays put while the percent moves.
                    direction = (run["to"] - run["from"]) if run else 0
                    if run and direction * (soc - last["soc"]) < 0:
                        close(run, "turned")
                        run = None
                    if not low <= soc <= high:
                        pass  # Past the edge: the charge still counts, the percent not.
                    elif run:
                        run["to"], run["to_ah"] = soc, run["ah"]
                    else:
                        run = {"from": soc, "to": soc, "ah": 0.0, "to_ah": 0.0}
                        log({"opened": round(at), "from": soc}, mode="w")
            else:
                close(run, "gap")
                run = None
            if run:
                log({"t": round(at, 1), "soc": soc, "current": current,
                     "voltage": number(reading.get("voltage")), "ah": round(run["ah"], 3),
                     "to": run["to"]})
            state["last"] = {"t": at, "soc": soc, "current": current}
            state["run"] = run
            try:
                os.makedirs(os.path.dirname(path), exist_ok=True)
                staging = path + ".tmp"
                with open(staging, "w", encoding="utf-8") as handle:
                    json.dump(state, handle)
                os.replace(staging, path)
            except OSError:
                pass  # Not worth failing a reading over.

    def amount(ah):
        figure = {"ah": round(ah, 1)}
        if nominal_v:
            figure["wh"] = round(ah * nominal_v)
        if rated_ah:
            figure["percent"] = round(ah / rated_ah * 100)
        return figure

    # Measuring never stops: the panel gets the median of the latest runs,
    # the latest run on its own, and how far the open run has got.
    estimates = state.get("estimates", [])
    latest = sorted(e["ah"] for e in estimates[-CAPACITY_MEDIAN_OF:])
    run = state.get("run")
    result = {
        "measurements": len(estimates),
        "open": bool(run),
        "span": round(abs(run["to"] - run["from"])) if run else 0,
        "min_span": CAPACITY_MIN_SPAN,
    }
    if latest:
        middle = len(latest) // 2
        result.update(amount(latest[middle] if len(latest) % 2 else (latest[middle - 1] + latest[middle]) / 2))
        result["last"] = dict(amount(estimates[-1]["ah"]), at=estimates[-1]["at"])
    return result
