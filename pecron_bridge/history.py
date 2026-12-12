"""The plugin's own record of readings, as the station keeps none: the charge
over the last hour for the panel's chart, and energy and time on battery per
day for the stats block."""

import datetime
import json
import os

from .common import number
from .readings import IDLE_CURRENT_A

# The chart's span, back from the latest reading.
CHART_SPAN = 3600
# Readings further apart than this leave a gap: what happened between them is
# unknown. Covers the cloud's slowest pace, as the capacity count does.
MAX_GAP = 330
# Spells on battery this close together count as one: a load that cycles, or
# a missed reading, does not make another outage.
SPELL_MERGE = 300
# Days kept, today included: enough for the week.
DAYS_KEPT = 7


def history_state_path():
    state = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    return os.path.join(state, "pecron", "history.json")


def on_battery(reading):
    """Whether the pack is giving power, by its current as the charge state
    is; by the state when there is no current. The pack's own slow drain,
    inside the idle band, is not running on battery."""
    current = number(reading.get("current"))
    if current is not None:
        return current < -IDLE_CURRENT_A
    return reading.get("state") == "discharging" and not reading.get("minutes_estimated")


def day_of(at):
    """The local date of a time, as days are counted on the user's clock."""
    return datetime.datetime.fromtimestamp(at).astimezone().date().isoformat()


def counters_between(base, last):
    """{flow: Wh} gained from base to last, the station's all-time counters.
    A counter that went down was reset: what it shows now counts."""
    gained = {}
    for flow, value in (last or {}).items():
        before = (base or {}).get(flow)
        if value is None or before is None:
            continue
        gained[flow] = value - before if value >= before else value
    return gained


def added(*periods):
    """Periods summed: energy by flow, seconds and spells on battery."""
    total = {"energy": {}, "battery_s": 0, "spells": 0}
    for period in periods:
        for flow, wh in period["energy"].items():
            total["energy"][flow] = total["energy"].get(flow, 0) + wh
        total["battery_s"] += period["battery_s"]
        total["spells"] += period["spells"]
    return total


def day_period(day):
    return {
        "energy": counters_between(day.get("base"), day.get("last")),
        "battery_s": round(day.get("battery_s", 0)),
        "spells": day.get("spells", 0),
    }


def record_history(device, reading, now, path=None):
    """Add a reading to the history, and return what the panel shows from
    it: {"chart": [[t, soc, on_battery], ...] over CHART_SPAN, "since": when
    the record began, "periods": {"today", "week", "tracked"}}, each period
    {"energy": {flow: Wh}, "battery_s", "spells"}.

    Energy comes from the station's all-time counters: a day's is the gain
    since the reading before its first, so nothing between two days is lost.
    Time on battery adds up the time between two readings both on battery,
    no further apart than MAX_GAP. A reading already recorded, as the cloud
    relays the same one until the station reports again, is not counted
    twice."""
    path = path or history_state_path()
    try:
        with open(path, encoding="utf-8") as handle:
            state = json.load(handle)
    except (OSError, ValueError):
        state = {}
    if not isinstance(state, dict) or state.get("device") != device.get("device_key"):
        state = {"device": device.get("device_key")}

    at = number(reading.get("read_at")) or now
    soc = number(reading.get("soc"))
    totals = {k: v for k, v in ((reading.get("energy") or {}).get("total") or {}).items() if v is not None}
    battery = on_battery(reading)
    last = state.get("last")
    days = state.setdefault("days", {})

    if soc is not None and (last is None or at > last["t"]):
        today = days.setdefault(day_of(at), {})
        # A new day starts from the counters of the reading before it.
        today.setdefault("base", (last or {}).get("totals") or totals)
        if totals:
            today["last"] = totals
        if "since" not in state:
            state["since"] = {"at": round(at), "totals": totals}
        elif totals and not state["since"].get("totals"):
            state["since"]["totals"] = totals
        if battery:
            gap = at - last["t"] if last else None
            if last and last["battery"] and gap <= MAX_GAP:
                today["battery_s"] = today.get("battery_s", 0) + gap
                state["battery_s"] = state.get("battery_s", 0) + gap
            if at - state.get("battery_seen", float("-inf")) > SPELL_MERGE:
                today["spells"] = today.get("spells", 0) + 1
                state["spells"] = state.get("spells", 0) + 1
            state["battery_seen"] = at
        state["last"] = {"t": at, "battery": battery, "totals": totals or (last or {}).get("totals")}
        chart = [p for p in state.get("chart", []) if p[0] > at - CHART_SPAN]
        chart.append([round(at), soc, int(battery)])
        state["chart"] = chart
        for day in sorted(days)[:-DAYS_KEPT]:
            del days[day]
        try:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            staging = path + ".tmp"
            with open(staging, "w", encoding="utf-8") as handle:
                json.dump(state, handle)
            os.replace(staging, path)
        except OSError:
            pass  # Not worth failing a reading over.

    if "since" not in state:
        return {"chart": [], "since": None, "periods": {}}
    reference = state.get("last", {}).get("t", at)
    today_key = day_of(reference)
    week_keys = {day_of(reference - k * 86400) for k in range(DAYS_KEPT)}
    empty = {"energy": {}, "battery_s": 0, "spells": 0}
    since = state["since"]
    return {
        "chart": state.get("chart", []),
        "since": since["at"],
        "periods": {
            "today": day_period(days[today_key]) if today_key in days else empty,
            "week": added(*(day_period(days[k]) for k in sorted(days) if k in week_keys)),
            "tracked": {
                "energy": counters_between(since.get("totals"), state.get("last", {}).get("totals")),
                "battery_s": round(state.get("battery_s", 0)),
                "spells": state.get("spells", 0),
            },
        },
    }
