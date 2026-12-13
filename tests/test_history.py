"""The plugin's own history: the chart's last hour, and energy and time on
battery per day, since the record began."""
import datetime
import json

import pytest

from pecron_bridge import history

DEVICE = {"device_key": "ABC"}
# Days are counted on the local clock.
LOCAL = datetime.datetime.now().astimezone().tzinfo


def local(*parts):
    return datetime.datetime(*parts, tzinfo=LOCAL).timestamp()


# Noon, so a few hours either way stay on the same day.
NOON = local(2026, 12, 10, 12, 0)


def reading(soc=80, current=-2.0, ac_in=1000, ac_out=500, input_w=0, output_w=40, ac_in_w=0, **extra):
    return {
        "soc": soc,
        # A 52 V pack, positive into it.
        "battery_w": None if current is None else round(current * 52),
        "ac_in_w": ac_in_w,
        "current": current,
        "input_w": input_w,
        "output_w": output_w,
        "energy": {"total": {"ac_in": ac_in, "pv_in": 0, "ac_out": ac_out, "dc_out": 0}},
        **extra,
    }


@pytest.fixture
def record(tmp_path):
    path = tmp_path / "history.json"

    def record(at, span="1h", **values):
        return history.record_history(DEVICE, reading(**values), at, path=str(path), span=span)

    record.path = path
    return record


def test_the_first_reading_starts_the_record(record):
    result = record(NOON)
    assert result["since"] == round(NOON)
    assert result["chart"] == [[round(NOON), 80, 1, 0, 40]]
    assert (result["chart_span"], result["chart_gap"]) == (3600, history.MAX_GAP)
    assert result["periods"]["today"] == {
        "energy": {"ac_in": 0, "pv_in": 0, "ac_out": 0, "dc_out": 0},
        "battery_s": 0,
        "spells": 1,
        "drained": 0,
    }


def test_energy_is_the_gain_on_the_all_time_counters(record):
    record(NOON, ac_in=1000, ac_out=500)
    result = record(NOON + 60, ac_in=1250, ac_out=530)
    assert result["periods"]["today"]["energy"] == {"ac_in": 250, "pv_in": 0, "ac_out": 30, "dc_out": 0}
    assert result["periods"]["tracked"]["energy"]["ac_in"] == 250


def test_a_new_day_counts_from_the_reading_before_it(record):
    evening = local(2026, 12, 10, 23, 59)
    morning = local(2026, 12, 11, 0, 1)
    record(evening, ac_in=1000)
    result = record(morning, ac_in=1100)
    assert result["periods"]["today"]["energy"]["ac_in"] == 100
    result = record(morning + 60, ac_in=1150)
    assert result["periods"]["today"]["energy"]["ac_in"] == 150
    assert result["periods"]["week"]["energy"]["ac_in"] == 150
    assert result["periods"]["tracked"]["energy"]["ac_in"] == 150


def test_the_week_adds_up_its_days_and_drops_older_ones(record):
    day = 86400
    for k in range(9):
        record(NOON + k * day, ac_in=1000 + k * 100)
        record(NOON + k * day + 60, ac_in=1000 + k * 100 + 10)
    result = record(NOON + 8 * day + 120, ac_in=1820)
    # Each day: 90 Wh from the evening before, then 10 more; today 10 more.
    assert result["periods"]["today"]["energy"]["ac_in"] == 110
    assert result["periods"]["week"]["energy"]["ac_in"] == 6 * 100 + 110
    assert result["periods"]["tracked"]["energy"]["ac_in"] == 820
    state = json.loads(record.path.read_text())
    assert len(state["days"]) == history.DAYS_KEPT


def test_the_week_lists_each_day_oldest_first(record):
    day = 86400
    record(NOON - 2 * day, ac_in=1000, ac_out=500, current=-2.0)
    record(NOON - 2 * day + 60, ac_in=1000, ac_out=520, current=-2.0)
    record(NOON, ac_in=1300, ac_out=520, current=0.0)
    result = record(NOON + 60, ac_in=1350, ac_out=530, current=0.0)
    days = result["days"]
    assert [d["date"] for d in days] == [f"2026-12-{n:02}" for n in range(4, 11)]
    # No reading on the 9th: no energy, rather than none used.
    assert days[-2] == {"date": "2026-12-09", "energy": None, "battery_s": 0, "spells": 0}
    assert days[-3]["energy"]["ac_out"] == 20
    assert (days[-3]["battery_s"], days[-3]["spells"]) == (60, 1)
    # Today counts from the reading on the 8th, the one before its first.
    assert days[-1]["energy"]["ac_in"] == 350
    assert days[-1]["energy"] == result["periods"]["today"]["energy"]
    assert all(d["energy"] is None for d in days[:4])


def test_the_week_counts_days_by_date_over_a_clock_change(record):
    # 7 days back by the calendar, whatever the day's length.
    assert history.week_days(local(2026, 3, 30, 0, 30)) == [f"2026-03-{n}" for n in range(24, 31)]
    assert history.week_days(local(2026, 10, 26, 23, 30)) == [f"2026-10-{n}" for n in range(20, 27)]


def test_no_record_lists_no_days(tmp_path):
    assert history.read_history(path=str(tmp_path / "none.json"))["history"]["days"] == []


def test_a_reset_counter_counts_from_zero(record):
    record(NOON, ac_in=5000)
    result = record(NOON + 60, ac_in=40)
    assert result["periods"]["today"]["energy"]["ac_in"] == 40


def test_time_on_battery_adds_up_close_readings(record):
    record(NOON, current=-2.0)
    record(NOON + 30, current=-2.0)
    result = record(NOON + 60, current=-2.0)
    assert result["periods"]["today"]["battery_s"] == 60
    assert result["periods"]["today"]["spells"] == 1


def test_a_gap_adds_no_time_on_battery(record):
    record(NOON, current=-2.0)
    result = record(NOON + history.MAX_GAP + 1, current=-2.0)
    assert result["periods"]["today"]["battery_s"] == 0


def test_charging_and_the_idle_drain_are_not_on_battery(record):
    record(NOON, current=3.0)
    result = record(NOON + 30, current=-0.1)
    assert result["periods"]["today"] == {
        "energy": {"ac_in": 0, "pv_in": 0, "ac_out": 0, "dc_out": 0},
        "battery_s": 0,
        "spells": 0,
        "drained": 0,
    }
    assert [point[2] for point in result["chart"]] == [0, 0]


def test_spells_close_together_count_once(record):
    record(NOON, current=-2.0)
    record(NOON + 30, current=1.0)
    record(NOON + 60, current=-2.0)
    record(NOON + 90, current=1.0)
    result = record(NOON + 90 + history.SPELL_MERGE + 1, current=-2.0)
    assert result["periods"]["today"]["spells"] == 2


def test_without_a_current_the_state_tells(record):
    result = record(NOON, current=None, state="discharging")
    assert result["chart"][-1][2] == 1
    result = record(NOON + 30, current=None, state="discharging", minutes_estimated=True)
    assert result["chart"][-1][2] == 0


def test_the_chart_keeps_the_last_hour(record):
    for k in range(0, 4000, 30):
        result = record(NOON + k)
    times = [point[0] for point in result["chart"]]
    assert times[-1] == round(NOON + 3990)
    assert times[0] > NOON + 3990 - history.RAW_SPAN


def test_a_reading_already_recorded_is_not_counted_again(record):
    record(NOON, current=-2.0, read_at=NOON)
    record(NOON + 30, current=-2.0, read_at=NOON + 30)
    # The cloud relays its last reading until the station reports again.
    result = record(NOON + 60, current=-2.0, read_at=NOON + 30)
    assert len(result["chart"]) == 2
    assert result["periods"]["today"]["battery_s"] == 30


def test_another_station_starts_a_new_record(record, tmp_path):
    record(NOON, ac_in=1000)
    record(NOON + 60, ac_in=1500)
    result = history.record_history({"device_key": "XYZ"}, reading(ac_in=9000), NOON + 120,
                                    path=str(record.path))
    assert result["since"] == round(NOON + 120)
    assert result["periods"]["tracked"]["energy"]["ac_in"] == 0


def test_a_station_without_counters_still_has_a_chart(record, tmp_path):
    path = str(tmp_path / "bare.json")
    result = history.record_history(DEVICE, {"soc": 50, "current": -1.0}, NOON, path=path)
    result = history.record_history(DEVICE, {"soc": 49, "current": -1.0}, NOON + 30, path=path)
    assert [point[1] for point in result["chart"]] == [50, 49]
    assert result["periods"]["today"]["energy"] == {}
    assert result["periods"]["today"]["battery_s"] == 30


def test_an_unreadable_file_starts_over(record):
    record.path.write_text("{not json")
    assert record(NOON)["since"] == round(NOON)


def test_six_hours_take_a_point_a_minute(record):
    start = NOON - 7 * 3600
    # A reading a minute for 7 hours, then four in the last minute.
    for k in range(0, 7 * 3600, 60):
        record(start + k, input_w=0, output_w=10)
    for k, watts in enumerate((100, 200, 300, 400)):
        result = record(start + 7 * 3600 + k * 15, span="6h", input_w=watts, output_w=10)
    points = result["chart"]
    assert result["chart_span"] == 21600
    assert result["chart_gap"] == 60 + history.MAX_GAP
    assert len(points) == 360
    # The last minute's readings: the last charge and time, power averaged.
    assert points[-1][0] == round(start + 7 * 3600 + 45)
    assert points[-1][3:] == [250, 10]


def test_a_day_takes_a_point_every_five_minutes(record):
    for k in range(0, 25 * 3600, 120):
        result = record(NOON - 25 * 3600 + k, span="24h", current=-2.0 if k % 600 == 0 else 1.0)
    points = result["chart"]
    assert result["chart_span"] == 86400
    assert result["chart_gap"] == 300 + history.MAX_GAP
    assert 287 <= len(points) <= 289
    # On battery for one minute in ten: every other five-minute point.
    assert {p[2] for p in points} == {0, 1}


def test_the_history_command_needs_no_station(record):
    record(NOON)
    record(NOON + 30)
    result = history.read_history("6h", path=str(record.path))
    assert result["ok"] is True
    assert result["history"]["chart_span"] == 21600
    assert len(result["history"]["chart"]) == 1
    assert result["history"]["since"] == round(NOON)


def test_a_record_from_1_5_0_gets_its_minutes(record):
    record.path.write_text(json.dumps({
        "device": "ABC",
        "since": {"at": NOON, "totals": {}},
        "last": {"t": NOON + 90, "battery": False, "totals": {}},
        "chart": [[NOON, 80, 0], [NOON + 30, 80, 0], [NOON + 90, 79, 1]],
    }))
    result = history.read_history("6h", path=str(record.path))
    assert [p[:3] for p in result["history"]["chart"]] == [[NOON + 30, 80, 0], [NOON + 90, 79, 1]]


def test_minutes_begun_late_get_the_hour_before(record):
    record.path.write_text(json.dumps({
        "device": "ABC",
        "since": {"at": NOON, "totals": {}},
        "last": {"t": NOON + 600, "battery": False, "totals": {}},
        "chart": [[NOON, 80, 0], [NOON + 60, 80, 0], [NOON + 600, 79, 0, 5, 6]],
        "minutes": [[NOON + 600, 79, 0, 5, 6, 1]],
    }))
    result = history.read_history("6h", path=str(record.path))
    assert [p[0] for p in result["history"]["chart"]] == [NOON, NOON + 60, NOON + 600]


def test_ac_input_lost_and_back(record):
    record(NOON, ac_in_w=300)
    record(NOON + 30, ac_in_w=300)
    result = record(NOON + 60, ac_in_w=0)
    # One reading of 0 W is not enough.
    assert (result["ac_events"], result["ac_in"]) == ([], True)
    # Two readings, but only 30 s: not yet.
    assert record(NOON + 90, ac_in_w=0)["ac_events"] == []
    result = record(NOON + 120, ac_in_w=0)
    # Lost from the first reading that showed it.
    assert result["ac_events"] == [[round(NOON + 60), 0]]
    assert result["ac_in"] is False
    result = record(NOON + 150, ac_in_w=250)
    assert result["ac_events"] == [[round(NOON + 60), 0], [round(NOON + 150), 1]]
    assert result["ac_last"] == [round(NOON + 150), 1]
    assert result["ac_in"] is True


def test_a_gap_in_the_readings_starts_ac_input_afresh(record):
    record(NOON, ac_in_w=300)
    record(NOON + 30, ac_in_w=0)
    result = record(NOON + 90, ac_in_w=0)
    assert result["ac_last"] == [round(NOON + 30), 0]
    assert result["ac_resumed"] is None
    # The station off for ten hours: when it comes back, the grid may have
    # come and gone; its return is no event, only what it shows from then.
    back = NOON + 10 * 3600
    result = record(back, ac_in_w=250)
    assert result["ac_last"] == [round(NOON + 30), 0]
    assert (result["ac_resumed"], result["ac_in"]) == (round(back), True)
    # Lost after that counts as before.
    record(back + 30, ac_in_w=0)
    result = record(back + 90, ac_in_w=0)
    assert result["ac_last"] == [round(back + 30), 0]


def test_a_record_from_before_resumed_finds_its_last_gap(record):
    record(NOON, ac_in_w=0)
    record(NOON + 60, ac_in_w=0)
    state = json.loads(record.path.read_text())
    state["minutes"] += [[NOON + 7200, 80, 1, 0, 40, 1]]
    state["last"]["t"] = NOON + 7200
    del state["resumed"]
    record.path.write_text(json.dumps(state))
    assert record(NOON + 7230, ac_in_w=0)["ac_resumed"] == round(NOON + 7200)


def test_the_bypass_counts_as_ac_input(record):
    record(NOON, ac_in_w=0)
    result = record(NOON + 30, ac_in_w=0, ups_on=True)
    assert result["ac_events"] == [[round(NOON + 30), 1]]


def test_the_first_reading_is_no_event(record):
    result = record(NOON, ac_in_w=0)
    assert (result["ac_events"], result["ac_last"], result["ac_in"]) == ([], None, False)


def test_a_station_without_ac_input_has_no_events(tmp_path):
    path = str(tmp_path / "h.json")
    history.record_history(DEVICE, {"soc": 50, "current": -1.0}, NOON, path=path)
    result = history.record_history(DEVICE, {"soc": 50, "current": -1.0}, NOON + 30, path=path)
    assert (result["ac_events"], result["ac_in"]) == ([], None)


def test_ac_events_past_the_span_stay_the_latest(record):
    record(NOON, ac_in_w=300)
    record(NOON + 30, ac_in_w=0)
    record(NOON + 90, ac_in_w=0)
    result = record(NOON + 2 * 3600, ac_in_w=0)
    assert result["ac_events"] == []
    assert result["ac_last"] == [round(NOON + 30), 0]
    assert record(NOON + 2 * 3600 + 30, span="6h", ac_in_w=0)["ac_events"] == [[round(NOON + 30), 0]]


def test_a_full_pack_giving_a_little_beside_the_grid_is_not_on_battery(record):
    # An F3000LFP at 100 % with AC in: 50 W from the grid, 15 W from the pack.
    record(NOON, soc=100, current=-0.3, ac_in_w=50, ups_on=True)
    result = record(NOON + 30, soc=100, current=-0.3, ac_in_w=50, ups_on=True)
    assert [p[2] for p in result["chart"]] == [0, 0]
    assert result["periods"]["today"]["battery_s"] == 0
    assert result["periods"]["today"]["spells"] == 0


def test_a_single_zero_beside_the_grid_is_no_outage(record):
    # A plugged-in F3000LFP at 100 % with its AC output off: about 50 W from
    # the grid, 0 W now and then, no bypass flag.
    for k, watts in enumerate((46, 0, 50, 48, 0, 47, 49)):
        result = record(NOON + k * 30, current=-0.12, ac_in_w=watts)
    assert (result["ac_events"], result["ac_in"]) == ([], True)


def test_zeros_too_close_together_wait_for_the_time(record):
    record(NOON, ac_in_w=300)
    record(NOON + 10, ac_in_w=0)
    result = record(NOON + 20, ac_in_w=0)
    assert result["ac_events"] == []
    result = record(NOON + 60, ac_in_w=0)
    assert result["ac_events"] == [[round(NOON + 10), 0]]


def test_a_single_zero_beside_the_grid_is_not_on_battery(record):
    record(NOON, current=-0.3, ac_in_w=50)
    record(NOON + 30, current=-0.3, ac_in_w=0)
    result = record(NOON + 60, current=-0.3, ac_in_w=50)
    assert [p[2] for p in result["chart"]] == [0, 0, 0]
    assert result["periods"]["today"]["spells"] == 0


def test_the_reading_says_whether_ac_is_connected(record):
    record(NOON, ac_in_w=0, ac_in_connected=True)
    record(NOON + 30, ac_in_w=0, ac_in_connected=True)
    result = record(NOON + 60, ac_in_w=0, ac_in_connected=True)
    assert (result["ac_events"], result["ac_in"]) == ([], True)


def test_solar_is_not_on_battery_nor_ac_input(record):
    # A full pack giving 16 W beside 300 W from the sun.
    record(NOON, current=-0.3, ac_in_w=0, dc_in_w=300, ac_in_connected=False)
    result = record(NOON + 30, current=-0.3, ac_in_w=0, dc_in_w=300, ac_in_connected=False)
    assert [p[2] for p in result["chart"]] == [0, 0]
    assert result["periods"]["today"]["battery_s"] == 0
    assert (result["ac_events"], result["ac_in"]) == ([], False)


def test_a_load_past_the_sun_or_the_grid_is_on_battery(record):
    # 1 kW from the pack beside 300 W of sun, then beside 500 W of grid.
    record(NOON, current=-20.0, dc_in_w=300)
    record(NOON + 30, current=-20.0, dc_in_w=300)
    result = record(NOON + 60, current=-20.0, ac_in_w=500, ac_in_connected=True)
    assert [p[2] for p in result["chart"]] == [1, 1, 1]
    assert result["periods"]["today"]["battery_s"] == 60


def test_the_charge_drawn_from_the_pack_counts_each_fall(record):
    record(NOON, soc=98)
    record(NOON + 60, soc=97)
    # A flicker back up one point is no new start.
    record(NOON + 120, soc=98)
    record(NOON + 180, soc=97)
    result = record(NOON + 240, soc=95)
    assert result["periods"]["today"]["drained"] == 3
    # Charging two points or more starts again from there.
    record(NOON + 300, soc=97)
    result = record(NOON + 360, soc=96)
    assert result["periods"]["today"]["drained"] == 4
    assert result["days"][-1]["drained"] == 4


def test_a_fall_across_a_gap_counts_on_the_day_it_is_seen(record):
    day = 86400
    record(NOON - day, soc=98)
    # The computer off overnight: the pack fell 6 points meanwhile.
    result = record(NOON, soc=92)
    assert [d["drained"] for d in result["days"][-2:]] == [0, 6]


def test_a_record_from_before_finds_todays_fall_in_its_minutes(record):
    midnight = local(2026, 12, 10, 0, 0)
    record(midnight - 3600, soc=98)
    state = json.loads(record.path.read_text())
    # The minutes from an hour before midnight to noon, the charge falling
    # 98 to 92; and no reference yet, as before the update.
    state["minutes"] = [[midnight - 3600 + k * 3600, 98 - k // 2, 1, 0, 0, 1] for k in range(14)]
    state["last"]["t"] = midnight + 12 * 3600
    state["days"]["2026-12-10"] = {}
    del state["soc_ref"]
    record.path.write_text(json.dumps(state))
    result = record(NOON + 60, soc=92)
    # 98 at 23:00 and 0:00, then down to 92 by noon: 6 points today.
    assert result["days"][-1]["drained"] == 6


def test_a_day_from_before_the_drain_was_counted_has_none(record):
    record(NOON - 86400, soc=98)
    state = json.loads(record.path.read_text())
    del state["days"][history.day_of(NOON - 86400)]["drained"]
    record.path.write_text(json.dumps(state))
    result = record(NOON, soc=97)
    assert [d["drained"] for d in result["days"][-2:]] == [None, 1]
