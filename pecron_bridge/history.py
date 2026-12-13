"""The plugin's own record of readings, as the station keeps none: charge and
power for the panel's chart, over the last hour, 6 hours or day, when AC
input was lost or came back, and energy and time on battery per day for the
stats block."""

import datetime
import json
import os

from .common import number
from .readings import GRID_HOLD_W, IDLE_CURRENT_A

# Every reading is kept this long, for the shortest chart.
RAW_SPAN = 3600
# After that, one point a minute, for the longest.
MINUTES_SPAN = 86400
# The chart's spans, as `--chart-span` takes them: seconds back from the
# latest reading, and how many seconds each point covers. The day's points
# are five of the minutes' each, so every span has a few hundred at most.
CHART_SPANS = {"1h": (3600, 0), "6h": (21600, 60), "24h": (86400, 300)}
DEFAULT_CHART_SPAN = "1h"
# Readings further apart than this leave a gap: what happened between them is
# unknown. Covers the cloud's slowest pace, as the capacity count does.
MAX_GAP = 330
# Spells on battery this close together count as one: a load that cycles, or
# a missed reading, does not make another outage.
SPELL_MERGE = 300
# Days kept, today included: enough for the week.
DAYS_KEPT = 7
# Charge drawn from the pack counts every fall of the charge; a rise resets
# the reference only once it is this many points or more, so a charge that
# flickers between two values is not counted again on each fall.
DRAIN_RISE = 2
# AC input coming and going is kept this long.
AC_EVENTS_SPAN = DAYS_KEPT * 86400
# AC input counts as lost once this many readings in a row, this many
# seconds apart or more, show none. A plugged-in F3000LFP at 100 % with its
# AC output off reads 0 W from the grid now and then, for one reading,
# between readings of about 50 W, and has no bypass flag to tell it is there.
AC_LOST_READINGS = 2
AC_LOST_AFTER = 45


def history_state_path():
    state = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    return os.path.join(state, "pecron", "history.json")


def on_battery(reading, grid=False):
    """Whether the station runs on its pack, as the charge state counts it:
    the pack giving power, by its current, or by the state when there is no
    current. The pack's own slow drain, inside the idle band, is not running
    on battery; nor, with outside power coming in, is a drain under
    GRID_HOLD_W, as a full F3000LFP gives 15 W beside 50 W from the grid
    until it tops the pack up. A bigger drain is a load past what the grid
    or the sun gives, and runs the pack down. grid says the grid is known
    to be there, though this reading shows none."""
    outside = grid or ac_present(reading) is True or (number(reading.get("dc_in_w")) or 0) > 0
    drain = -(number(reading.get("battery_w")) or 0)
    if outside and drain < GRID_HOLD_W:
        return False
    current = number(reading.get("current"))
    if current is not None:
        return current < -IDLE_CURRENT_A
    return reading.get("state") == "discharging" and not reading.get("minutes_estimated")


def ac_present(reading):
    """Whether mains reaches the AC input: the reading's ac_in_connected, from
    the station's charger status (see readings.grid_connected), else power
    coming in, or the outlets in bypass, as UPS mode runs them from the grid.
    None for a station with no AC input reading.

    Tried on an F3000LFP plugged in at 100 %: with its AC output on, the
    bypass flag stays while the input reads 0-53 W; with it off, the flag
    goes and the input reads about 50 W with a 0 now and then, which
    record() does not take for AC lost; see AC_LOST_READINGS."""
    if reading.get("ac_in_connected") is not None:
        return reading["ac_in_connected"]
    if reading.get("ups_on") is True:
        return True
    ac_in = number(reading.get("ac_in_w"))
    return None if ac_in is None else ac_in > 0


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


def week_days(reference):
    """The local dates of the week to a time, oldest first, today last."""
    today = datetime.date.fromisoformat(day_of(reference))
    return [(today - datetime.timedelta(days=k)).isoformat() for k in range(DAYS_KEPT - 1, -1, -1)]


def day_period(day):
    return {
        "energy": counters_between(day.get("base"), day.get("last")),
        "battery_s": round(day.get("battery_s", 0)),
        "spells": day.get("spells", 0),
        # Points of charge drawn from the pack, None on a day from before
        # they were counted; see record().
        "drained": day.get("drained"),
    }


def load_state(device, path):
    """The saved record, or a new one for another station or a bad file. With
    device None, the record of whichever station it is."""
    try:
        with open(path, encoding="utf-8") as handle:
            state = json.load(handle)
    except (OSError, ValueError):
        state = {}
    if not isinstance(state, dict) or (device is not None and state.get("device") != device.get("device_key")):
        state = {"device": (device or {}).get("device_key")}
    # A record from 1.5.0 kept only the last hour: its minutes start there.
    # Each reading goes to both, so this finds nothing after the first time.
    minutes = state.get("minutes", [])
    first = minutes[0][0] // 60 if minutes else float("inf")
    older = []
    for point in state.get("chart", []):
        if point[0] // 60 >= first:
            break
        point = (point + [None, None])[:5] + [1]
        if older and older[-1][0] // 60 == point[0] // 60:
            older[-1] = merged([older[-1], point])
        else:
            older.append(point)
    if older:
        state["minutes"] = older + minutes
    return state


def merged(points):
    """Points of the minutes, [t, soc, on battery, in W, out W, readings],
    made one: the last charge and time, on battery if any was, the power
    averaged over the readings."""
    count = sum(p[5] for p in points)

    def mean(index):
        known = [(p[index], p[5]) for p in points if p[index] is not None]
        weight = sum(n for _, n in known)
        return round(sum(v * n for v, n in known) / weight) if weight else None

    last = points[-1]
    return [last[0], last[1], int(any(p[2] for p in points)), mean(3), mean(4), count]


def chart_points(state, span):
    """The chart for a span from CHART_SPANS: [[t, soc, on battery, in W,
    out W], ...] and the gap, in seconds, past which two are not joined."""
    seconds, step = CHART_SPANS.get(span, CHART_SPANS[DEFAULT_CHART_SPAN])
    end = state.get("last", {}).get("t", 0)
    if not step:
        points = [(p + [None, None])[:5] for p in state.get("chart", [])]
        return [p for p in points if p[0] > end - seconds], MAX_GAP
    minutes = [p for p in state.get("minutes", []) if p[0] > end - seconds]
    groups = {}
    for point in minutes:
        groups.setdefault(int(point[0] // step), []).append(point)
    points = [merged(group)[:5] for _, group in sorted(groups.items())]
    return points, step + MAX_GAP


def last_resumed(points):
    """When readings last came again after a gap, from the minutes' points;
    None when they show none. For a record from before "resumed" was kept."""
    for before, after in zip(reversed(points[:-1]), reversed(points[1:])):
        if after[0] - before[0] > MAX_GAP:
            return round(after[0])
    return None


def fall_of(points, reference=None):
    """Points of charge drawn, by day, over [t, soc, ...] points in order,
    and the reference after them; see record()."""
    drained = {}
    for point in points:
        at, soc = point[0], point[1]
        if soc is None:
            continue
        if reference is None or soc >= reference + DRAIN_RISE:
            reference = soc
        elif soc < reference:
            day = day_of(at)
            drained[day] = drained.get(day, 0) + reference - soc
            reference = soc
    return drained, reference


def backfill_drained(state):
    """The charge drawn on the days the minutes' points cover whole, for a
    record from before it was counted. The minutes reach back a day, so
    today at most."""
    minutes = state.get("minutes", [])
    drained, reference = fall_of(minutes)
    first = day_of(minutes[0][0]) if minutes else None
    for day, points in drained.items():
        if first is not None and day > first and day in state.get("days", {}):
            state["days"][day].setdefault("drained", points)
    state["soc_ref"] = reference


def record(state, reading, now):
    """Add a reading to the record. False when it adds nothing: no charge, or
    a reading already recorded, as the cloud relays the same one until the
    station reports again."""
    at = number(reading.get("read_at")) or now
    soc = number(reading.get("soc"))
    last = state.get("last")
    if soc is None or (last is not None and at <= last["t"]):
        return False
    totals = {k: v for k, v in ((reading.get("energy") or {}).get("total") or {}).items() if v is not None}
    # AC input lost or back: [t, 1 if back], at the first reading to show it.
    # Back counts at once; lost only once it lasts, see AC_LOST_READINGS.
    ac = ac_present(reading)
    events = [e for e in state.get("ac_events", []) if e[0] > at - AC_EVENTS_SPAN]
    if "resumed" not in state:
        state["resumed"] = last_resumed(state.get("minutes", []))
    if last is not None and at - last["t"] > MAX_GAP:
        # No readings for a while, the station or the computer off: whether
        # AC input came or went meanwhile is unknown, so this reading starts
        # afresh, as the first did, and makes no event.
        state["resumed"] = round(at)
        state.pop("ac", None)
        state.pop("ac_missing", None)
    if ac is True:
        if state.get("ac") is False:
            events.append([round(at), 1])
        state["ac"] = True
        state.pop("ac_missing", None)
    elif ac is False and state.get("ac") is None:
        state["ac"] = False
    elif ac is False and state["ac"] is True:
        missing = state.setdefault("ac_missing", {"since": at, "readings": 0})
        missing["readings"] += 1
        if missing["readings"] >= AC_LOST_READINGS and at - missing["since"] >= AC_LOST_AFTER:
            events.append([round(missing["since"]), 0])
            state["ac"] = False
            state.pop("ac_missing")
    state["ac_events"] = events
    # AC input known to be there counts, though this reading shows none.
    battery = on_battery(reading, grid=state.get("ac") is True)
    days = state.setdefault("days", {})
    today = days.setdefault(day_of(at), {})
    # A new day starts from the counters of the reading before it.
    today.setdefault("base", (last or {}).get("totals") or totals)
    if totals:
        today["last"] = totals
    if "since" not in state:
        state["since"] = {"at": round(at), "totals": totals}
    elif totals and not state["since"].get("totals"):
        state["since"]["totals"] = totals
    # The charge drawn from the pack, in points of charge, by the day it
    # fell on: what the station's counters miss, as it reads loads below
    # about 20 W as 0 W. A fall across a gap, the computer off, counts too.
    if "soc_ref" not in state:
        backfill_drained(state)
    drained, state["soc_ref"] = fall_of([[at, soc]], state["soc_ref"])
    today["drained"] = today.get("drained", 0) + sum(drained.values())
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

    input_w, output_w = number(reading.get("input_w")), number(reading.get("output_w"))
    point = [round(at), soc, int(battery), input_w, output_w]
    state["chart"] = [p for p in state.get("chart", []) if p[0] > at - RAW_SPAN] + [point]
    minutes = [p for p in state.get("minutes", []) if p[0] > at - MINUTES_SPAN]
    if minutes and minutes[-1][0] // 60 == point[0] // 60:
        minutes[-1] = merged([minutes[-1], point + [1]])
    else:
        minutes.append(point + [1])
    state["minutes"] = minutes
    for day in sorted(days)[:-DAYS_KEPT]:
        del days[day]
    return True


def save_state(state, path):
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        staging = path + ".tmp"
        with open(staging, "w", encoding="utf-8") as handle:
            json.dump(state, handle, separators=(",", ":"))
        os.replace(staging, path)
    except OSError:
        pass  # Not worth failing a reading over.


def history_view(state, span=DEFAULT_CHART_SPAN):
    """What the panel shows from the record: {"chart": points, "chart_span":
    seconds, "chart_gap": seconds, "ac_events": [[t, 1 if back], ...] over
    the span, "ac_last": the latest of the week, "ac_in": whether AC input is
    there now, "ac_resumed": when readings last came again after a gap, and
    with them what is known of AC input, "since": when the record began,
    "periods": {"today", "week", "tracked"}}, each period {"energy": {flow:
    Wh}, "battery_s", "spells"}. See chart_points for the points."""
    seconds = CHART_SPANS.get(span, CHART_SPANS[DEFAULT_CHART_SPAN])[0]
    if "since" not in state:
        return {"chart": [], "chart_span": seconds, "chart_gap": MAX_GAP, "since": None, "periods": {},
                "days": [], "ac_events": [], "ac_last": None, "ac_in": None, "ac_resumed": None}
    points, gap = chart_points(state, span)
    days = state.get("days", {})
    reference = state["last"]["t"]
    week = week_days(reference)
    today_key = week[-1]
    empty = {"energy": {}, "battery_s": 0, "spells": 0}
    since = state["since"]
    events = state.get("ac_events", [])
    return {
        "chart": points,
        "ac_events": [e for e in events if e[0] > reference - seconds],
        "ac_last": events[-1] if events else None,
        "ac_in": state.get("ac"),
        "ac_resumed": state.get("resumed"),
        "chart_span": seconds,
        "chart_gap": gap,
        "since": since["at"],
        "days": [
            {"date": k, **(day_period(days[k]) if k in days else {"energy": None, "battery_s": 0, "spells": 0})}
            for k in week
        ],
        "periods": {
            "today": day_period(days[today_key]) if today_key in days else empty,
            "week": added(*(day_period(days[k]) for k in week if k in days)),
            "tracked": {
                "energy": counters_between(since.get("totals"), state["last"].get("totals")),
                "battery_s": round(state.get("battery_s", 0)),
                "spells": state.get("spells", 0),
            },
        },
    }


def record_history(device, reading, now, path=None, span=DEFAULT_CHART_SPAN):
    """Add a reading to the history and return history_view's for it.

    Energy comes from the station's all-time counters: a day's is the gain
    since the reading before its first, so nothing between two days is lost.
    Time on battery adds up the time between two readings both on battery,
    no further apart than MAX_GAP."""
    path = path or history_state_path()
    state = load_state(device, path)
    if record(state, reading, now):
        save_state(state, path)
    return history_view(state, span)


def read_history(span=DEFAULT_CHART_SPAN, path=None):
    """The history as it stands, for `pecron-bridge history`: no reading, so
    a new chart span shows at once, with no session with the station."""
    return {"ok": True, "history": history_view(load_state(None, path or history_state_path()), span)}
