"""A raw reading made into the panel's: power, charge state, runtime, switches,
packs, energy counters, and each model's spec-sheet ratings."""

import json
import os
import re
import sys

from .common import PLUGIN_DIR, nested, number, rounded

# The AC and DC switches, by the codes models use for them: the first one the
# station's TSL has and lets write is used. Only ac_switch_hm and
# dc_switch_hm have been tried on a station; the others are named so in the
# TSL of models such as the F3800LFP and V3000 (see docs/telemetry-fields.md).
SWITCH_CODES = {
    "ac": ("ac_switch_hm", "ac_output_main_switch", "ac_switch_hm_out"),
    "dc": ("dc_switch_hm", "dc_output_main_switch"),
}
# Where each power reading comes from, by the fields models use for it: the
# first one sent wins. A pattern adds up the fields it matches, for models
# that report only each port or phase. All but the first of each come only
# from other models' TSL, untried on a station.
POWER_FIELDS = {
    "ac_in_w": ("ac_data_input_hm", ["ac_power", "ac_input_total_power", "l1_ac_input_power"]),
    "ac_out_w": ("ac_data_output_hm", ["ac_output_power", "ac_output_total_power", r"l\d_ac_output_power"]),
    "dc_in_w": ("dc_data_input_hm", [
        "dc_input_power", "dc_input_total_power", r"(port_\d+|XT60_\d+|UsbC_\d+)_input_power",
    ]),
    "dc_out_w": ("dc_data_output_hm", [
        "dc_output_power", "dc_output_total_power", r"(port_\d+|[AC]\d+|dc\d+)_output_power",
    ]),
    "ac_out_v": ("ac_data_output_hm", ["ac_output_voltage", "l1_ac_output_voltage"]),
    "ac_out_hz": ("ac_data_output_hm", ["ac_output_hz", "l1_ac_output_frequency"]),
}
# The station's fault alarm, an ENUM sent only while a fault is on, and the
# device status meaning it is protecting itself. Fault names come from the
# product's TSL, saved at setup as fault_labels: they differ between models,
# so vendored FAULT_ALARM_LABELS, for a WB12200, does not fit an F3000.
FAULT_CODE = "FAULT_ALARM_ENUM"
PROTECTION_STATUS = 5
# device_status_hm while a charger is plugged in: "Charging Status" in the
# TSL. An F3000LFP at 100 %, its pack giving 0.13 A, read 1 with the mains
# cable in and 0 a moment after it was pulled, as host_packet_status did,
# while its AC input read 48 W or now and then 0 W. Its TSL names it
# "Charging Status", so solar may set it too, untried as no panel was at
# hand: 1 with power from PV and none from AC is not taken for the grid.
CHARGER_STATUS = 1
# The device status, by the codes models use for it: every product's TSL has
# device_status_hm but the V3000's, which has device_status_hm_us with the
# same values (off, charging, dc_discharging, ac_discharging, standby,
# protection). Only device_status_hm has been read on a station.
STATUS_CODES = ("device_status_hm", "device_status_hm_us")


def device_status(kv):
    """The station's device status code, a number, or None if not sent."""
    for code in STATUS_CODES:
        if code in kv:
            return number(kv[code])
    return None
# Spec-sheet ratings per model, for the 120 V and 230 V versions of each. The
# station reports none of them. See station-specs.json for the fields.
SPECS_FILE = os.path.join(PLUGIN_DIR, "station-specs.json")
GRIDS = ("120", "230")
# The panel's Grid voltage setting, which --grid takes, and the version of the
# station's specs each one picks.
GRID_SETTINGS = {"110": "120", "230": "230"}
SPEC_FIELDS = ("rated_w", "peak_w", "ac_in_max_w", "pv_in_max_w", "nominal_v")
# The output sensor reads small loads as 0 W, so charge direction comes from the
# pack current. Below this many amps either way the pack counts as idle.
IDLE_CURRENT_A = 0.2
# remain_time tops out here: with every output off an F3000LFP reported exactly
# 6000 min, though its stored energy over the pack's drain came to weeks.
REMAIN_TIME_CEILING = 6000
# Below this drain an estimate is mostly sensor noise.
MIN_ESTIMATE_DRAIN_W = 0.5
# With AC input there, a full F3000LFP gives 15-17 W from the pack beside
# about 50 W from the grid until it tops the pack up: holding steady, not
# discharging. A drain below this many watts with AC or PV coming in counts
# so; a bigger one is a load past what they give, and does run the pack
# down. Set from that one station, a guess above the inverter's own 29-40 W.
GRID_HOLD_W = 50


def station_switches(controls):
    """{output: code} for the AC and DC switches this station's TSL has and
    lets write, in SWITCH_CODES. A read-only one, such as the WB12200's DC,
    is left out. A tsl_cache with none of the codes, as the vendored
    DEFAULT_CONTROLS would be, gets the usual two."""
    if not any(code in controls for codes in SWITCH_CODES.values() for code in codes):
        return {output: codes[0] for output, codes in SWITCH_CODES.items()}
    switches = {}
    for output, codes in SWITCH_CODES.items():
        for code in codes:
            entry = controls.get(code)
            if isinstance(entry, dict) and "W" in str(entry.get("access", "R")).upper():
                switches[output] = code
                break
    return switches


def reading_marker(controls):
    """The code whose arrival makes a reading complete, besides the main
    pack: the first switch code in SWITCH_CODES the TSL has, AC's on most
    models, which comes in the last packet. None for a station with none."""
    codes = [code for codes in SWITCH_CODES.values() for code in codes]
    if not any(code in controls for code in codes):
        return codes[0]
    return next((code for code in codes if code in controls), None)


def power_field(kv, group, fields):
    """The first of fields sent in kv[group], a pattern adding up those it
    matches. None when none is."""
    values = kv.get(group)
    if not isinstance(values, dict):
        return None
    for field in fields:
        if field in values:
            return number(values[field])
        if not field.isidentifier():
            matched = [number(v) for k, v in values.items() if re.fullmatch(field, k)]
            matched = [v for v in matched if v is not None]
            if matched:
                return sum(matched)
    return None


def total_power(kv, total_code, ac, dc):
    """A total the station sends, else AC plus DC, as the vendored
    extract_power did: a total of 0 gives way to its parts."""
    total = number(kv.get(total_code))
    if total:
        return rounded(total)
    if ac is not None or dc is not None:
        # Each part cut to whole watts, as extract_power did.
        return int(ac or 0) + int(dc or 0)
    return rounded(total)


def attached_packs(kv):
    """Expansion packs; slots report status 4 when empty."""
    packs = []
    for pack in kv.get("charging_pack_data_jdb") or []:
        if not isinstance(pack, dict) or number(pack.get("charging_pack_status")) in (None, 4):
            continue
        packs.append(
            {
                "soc": rounded(pack.get("charging_pack_battery")),
                "voltage": rounded(pack.get("charging_pack_voltage"), 1),
            }
        )
    return packs


def charge_state(current, input_w, output_w):
    """Charging, discharging or idle, from the pack current when there is one."""
    if current is not None:
        if current > IDLE_CURRENT_A:
            return "charging"
        if current < -IDLE_CURRENT_A:
            return "discharging"
        return "idle"
    if input_w > output_w:
        return "charging"
    if output_w > input_w:
        return "discharging"
    return "idle"


def drain_runtime(capacity_wh, soc, voltage, current):
    """Minutes the stored energy lasts at the pack's present drain, or None."""
    if None in (capacity_wh, soc, voltage, current):
        return None
    drain_w = -voltage * current
    if drain_w < MIN_ESTIMATE_DRAIN_W:
        return None
    return round(capacity_wh * soc / 100 / drain_w * 60)


def grid_connected(kv, ac_in_w, dc_in_w):
    """Whether mains reaches the AC input: the station's charger status (see
    CHARGER_STATUS), else power coming in, or the outlets in bypass, as UPS
    mode runs them from the grid. None when the station tells none of these."""
    if kv.get("ups_status_hm") is True or (ac_in_w or 0) > 0:
        return True
    status = device_status(kv)
    if status is not None:
        return status == CHARGER_STATUS and not (dc_in_w or 0) > 0
    return None if ac_in_w is None else False


def held_beside_grid(reading):
    """The changes that make a reading hold steady when AC input is known to
    be there although this reading shows none, as when a plugged-in station
    reads 0 W from the grid for one reading: a drain under GRID_HOLD_W is not
    a discharge. Empty when nothing changes."""
    drain = -(reading.get("battery_w") or 0)
    if reading.get("state") != "discharging" or drain >= GRID_HOLD_W:
        return {}
    return {"state": "idle", "minutes": None, "minutes_estimated": False}


def model_key(name):
    return "".join(str(name or "").split()).upper()


def region_grid(region):
    """The Grid voltage setting a station's account region suggests: 110 in
    North America, 230 elsewhere. The panel sets it when a station connects."""
    return "110" if (region or "na") == "na" else "230"


def spec_grid(setting, device):
    """Which version of the specs to use, "120" or "230": the panel's Grid
    voltage setting, or else the one the account region suggests."""
    return GRID_SETTINGS.get(setting) or GRID_SETTINGS[region_grid(device.get("region"))]


def model_specs(key, grid, path=SPECS_FILE):
    """A model's ratings on this grid from station-specs.json, as a flat dict
    of SPEC_FIELDS and capacity_wh. Empty for a model not listed, or when the
    file can't be read: the station then reports without them."""
    try:
        with open(path, encoding="utf-8") as handle:
            table = json.load(handle)
        key = table.get("aliases", {}).get(key, key)
        specs = table.get("models", {}).get(key) or {}
        merged = {**specs, **(specs.get(grid) or {})}
    except (OSError, ValueError, AttributeError) as error:
        print(f"pecron-bridge: cannot read {path}: {error}", file=sys.stderr)
        return {}
    return {field: merged[field] for field in (*SPEC_FIELDS, "capacity_wh") if field in merged}


def snapshot(kv, extract_soc, model=None, switches=None, declared=None):
    """Turn a raw telemetry dict into the flat shape the widget renders.

    model is a dict with the station's capacity_wh and the SPEC_FIELDS
    ratings, any of which may be None. switches is station_switches'.
    declared tells whether the station's TSL has a code: a power reading
    whose group it lacks is None, shown as a dash, rather than 0.
    """
    model = model or {}
    switches = {output: codes[0] for output, codes in SWITCH_CODES.items()} if switches is None else switches
    declared = declared or (lambda code: True)
    soc = extract_soc(kv)
    voltage = number(nested(kv, "host_packet_data_jdb", "host_packet_voltage"))
    current = number(nested(kv, "host_packet_data_jdb", "host_packet_current"))
    power = {key: power_field(kv, group, fields) for key, (group, fields) in POWER_FIELDS.items()}
    input_w = total_power(kv, "total_input_power", power["ac_in_w"], power["dc_in_w"]) or 0
    output_w = total_power(kv, "total_output_power", power["ac_out_w"], power["dc_out_w"]) or 0
    for key, (group, _) in POWER_FIELDS.items():
        # A group sent without the field: this model has no such reading.
        # A group not sent at all reads 0 if the model has it, as before.
        if power[key] is None:
            power[key] = 0 if group not in kv and declared(group) else None
        else:
            power[key] = rounded(power[key])

    state = charge_state(current, input_w, output_w)
    # A small drain beside the grid or the sun; see GRID_HOLD_W. Both are
    # outside power for the charge state, while only the grid is AC input.
    grid = grid_connected(kv, power["ac_in_w"], power["dc_in_w"])
    outside = bool(grid) or (power["dc_in_w"] or 0) > 0
    held = (state == "discharging" and outside and voltage is not None and current is not None
            and -voltage * current < GRID_HOLD_W)
    if held:
        state = "idle"
    if state == "charging":
        minutes = rounded(kv.get("remain_charging_time"))
    elif state == "discharging":
        minutes = rounded(kv.get("remain_time"))
    else:
        minutes = None
    # Local transports report near-zero runtime on a well-charged pack. A few
    # minutes to full near the top is real, so only runtime is filtered.
    if not minutes or (state == "discharging" and minutes <= 5 and (soc or 0) > 50):
        minutes = None
    # A drain inside the idle band still empties the pack, over weeks. The
    # station gives no runtime for it, or only its ceiling, so the bridge
    # works one out from the stored energy.
    estimated = False
    slow_drain = state == "idle" and not held and not outside and current is not None and current < 0
    capped = state == "discharging" and minutes is not None and minutes >= REMAIN_TIME_CEILING
    if slow_drain or capped:
        estimate = drain_runtime(model.get("capacity_wh"), soc, voltage, current)
        if estimate:
            state, minutes, estimated = "discharging", estimate, True

    return {
        "soc": soc,
        "state": state,
        "minutes": minutes,
        # True when minutes is the bridge's own estimate, not the station's.
        "minutes_estimated": estimated,
        "voltage": rounded(voltage, 1),
        # To the station's own 0.01 A, for counting amp-hours.
        "current": rounded(current, 2),
        # Positive into the pack, negative out of it.
        "battery_w": rounded(voltage * current) if voltage is not None and current is not None else None,
        "capacity_wh": model.get("capacity_wh"),
        **{field: model.get(field) for field in SPEC_FIELDS},
        "temperature": rounded(nested(kv, "host_packet_data_jdb", "host_packet_temp")),
        "temperatures": temperatures(kv),
        "input_w": input_w,
        "output_w": output_w,
        **power,
        # The outputs this station has a switch for, and their state.
        "outputs": list(switches),
        "ac_on": bool(kv.get(switches["ac"])) if "ac" in switches else None,
        "dc_on": bool(kv.get(switches["dc"])) if "dc" in switches else None,
        "ups_on": bool(kv.get("ups_status_hm")),
        # Whether mains reaches the AC input; see grid_connected.
        "ac_in_connected": grid,
        "packs": attached_packs(kv),
        "energy": energy_counters(kv),
    }


# Temperatures some models give besides the pack's, °C, by the name the
# panel shows them under: in the TSL of the E2400XXX, E3600, E3600LFP and
# E3800LFP, none tried on a station. The battery's and the charging board's
# come to 0.1 °C, the inverter's in whole degrees.
TEMPERATURE_CODES = {"inverter": "inverter_temp", "battery": "battery_temp", "charger": "charging_plate_temp"}


def temperatures(kv):
    """{name: whole °C} of TEMPERATURE_CODES the reading has, in their order;
    empty for a model with none."""
    found = {name: rounded(kv.get(code)) for name, code in TEMPERATURE_CODES.items()}
    return {name: value for name, value in found.items() if value is not None}


# The station's energy counters, kWh: (session, all time) for each flow.
ENERGY_COUNTERS = {
    "ac_in": ("ac_charge_energy", "total_ac_charge_energy"),
    "pv_in": ("solar_panel_power_generation", "total_energy"),
    "ac_out": ("ac_output_energy", "total_ac_output_energy"),
    "dc_out": ("dc_output_energy", "total_dc_output_energy"),
}


def energy_counters(kv):
    """The station's session and all-time counters in whole Wh, as
    {"session": {flow: Wh}, "total": {...}}; a counter not sent is left out.
    The station counts in steps of 10 Wh and sends them as floats."""
    counters = {"session": {}, "total": {}}
    for flow, codes in ENERGY_COUNTERS.items():
        for period, code in zip(("session", "total"), codes):
            value = number(kv.get(code))
            if value is not None:
                counters[period][flow] = round(value * 1000)
    return counters
