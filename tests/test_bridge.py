"""The bridge's own logic, without a station or the cloud: what it reads from
each product's TSL, how it turns a raw reading into the panel's, and what
it lets the panel write. Run with `python -m pytest tests`."""
import json
import os
import struct

import pytest
from conftest import (
    F3000LFP,
    PRODUCTS,
    ROOT,
    make_station,
    monitor_data,
    product_tsl,
    synthetic_reading,
)

from pecron_bridge import bluetooth, cloud, errors, readings, tsl, wifi
from pecron_bridge import station as station_module

SETTING_TYPES = ("BOOL", "ENUM")
POWER_KEYS = tuple(readings.POWER_FIELDS)


# --- Settings from the TSL --------------------------------------------------

def test_every_product_has_a_tsl(product):
    _, _, controls, properties = product
    assert controls and properties


def test_settings_only_from_the_allowlist(product):
    """Nothing outside SETTING_GROUPS is ever offered, and each one offered
    is writable in the product's own TSL."""
    _, _, controls, properties = product
    access = {prop["code"]: prop.get("subType", "R") for prop in properties}
    for code, setting in tsl.station_settings(controls).items():
        assert code in tsl.SETTING_GROUPS
        assert "W" in access[code].upper()
        assert setting["type"] in SETTING_TYPES


def test_enum_settings_name_every_value(product):
    _, _, controls, _ = product
    for code, setting in tsl.station_settings(controls).items():
        if setting["type"] != "ENUM":
            continue
        assert setting["values"], code
        assert all(isinstance(value, int) for value in setting["values"]), code
        assert len(setting["names"]) == len(setting["values"]), code
        assert all(name.strip() for name in setting["names"]), code


def test_f3000lfp_settings():
    controls, _ = product_tsl(F3000LFP)
    settings = tsl.station_settings(controls)
    assert {code: s["group"] for code, s in settings.items()} == {
        "eco_onoff_us": "eco",
        "beep_voice_us": "buzzer",
        "false_touch_us": "touchLock",
        "auto_light_flag_as": "autoDim",
        "key_light_us": "keyBrightness",
        "screen_power_statistics_mode_us": "screenStats",
        "device_standy_times_as": "standby",
        "ac_charging_power_ios": "acChargingSpeed",
    }
    assert settings["key_light_us"]["values"] == [0, 1, 2, 3]
    assert settings["key_light_us"]["names"] == ["OFF", "10%", "50%", "100%"]
    assert settings["ac_charging_power_ios"]["names"] == ["20%", "40%", "60%", "80%", "100%"]


def test_old_cache_falls_back_to_f3000lfp_options():
    """A tsl_cache saved before pecron-monitor 0.8.8 has no values: the four
    F3000LFP ENUMs get the built-in names, any other ENUM is left out."""
    controls, _ = product_tsl(F3000LFP)
    for entry in controls.values():
        entry.pop("values", None)
        entry.pop("names", None)
    controls["machine_btn_light_us"] = {"id": 999, "type": "ENUM", "desc": "Key light", "access": "RW"}
    settings = tsl.station_settings(controls)
    for code, names in tsl.SETTING_FALLBACK_NAMES.items():
        assert settings[code]["names"] == names
        assert settings[code]["values"] == list(range(len(names)))
    assert "machine_btn_light_us" not in settings


def test_names_must_match_values():
    controls = {"key_light_us": {"id": 1, "type": "ENUM", "access": "RW", "values": [0, 1], "names": ["only one"]}}
    assert tsl.station_settings(controls)["key_light_us"]["names"] == ["0", "1"]


def test_read_only_and_other_types_are_left_out():
    controls = {
        "beep_voice_us": {"id": 1, "type": "BOOL", "access": "R"},
        "screen_off_time_st": {"id": 2, "type": "INT", "access": "RW"},
    }
    assert tsl.station_settings(controls) == {}


@pytest.mark.parametrize("desc, group", [
    ("No-output auto shutdown time", "noOutputOff"),
    ("Screen auto-off time", "screenOff"),
])
def test_noastime_group_follows_its_name(desc, group):
    controls = {"noastime_io": {"id": 1, "type": "ENUM", "access": "RW", "desc": desc, "values": [0], "names": ["never"]}}
    assert tsl.station_settings(controls)["noastime_io"]["group"] == group


def test_fault_labels():
    _, properties = product_tsl(F3000LFP)
    labels = tsl.fault_labels(properties)
    assert labels["0"] == "Battery Pack Low Temperature"
    assert len(labels) == 72
    assert tsl.fault_labels([]) == {}


# --- Switches ---------------------------------------------------------------

@pytest.mark.parametrize("product_key, switches", [
    (F3000LFP, {"ac": "ac_switch_hm", "dc": "dc_switch_hm"}),
    ("p11zdE", {"ac": "ac_output_main_switch", "dc": "dc_output_main_switch"}),  # F3800LFP
    ("p11xZf", {"ac": "ac_switch_hm_out"}),  # V3000
    ("p11xEr", {"dc": "dc_switch_hm"}),  # E-Charger-1200
    ("p11vGo", {}),  # WB12200: its DC switch is read-only
])
def test_switches(product_key, switches):
    controls, _ = product_tsl(product_key)
    assert readings.station_switches(controls) == switches


def test_switches_for_a_cache_without_any():
    assert readings.station_switches({}) == {"ac": "ac_switch_hm", "dc": "dc_switch_hm"}


def test_switches_are_writable(product):
    _, _, controls, _ = product
    for code in readings.station_switches(controls).values():
        assert "W" in controls[code]["access"].upper()


def test_reading_marker():
    assert readings.reading_marker({}) == "ac_switch_hm"
    assert readings.reading_marker(product_tsl("p11vGo")[0]) == "dc_switch_hm"
    assert readings.reading_marker(product_tsl("p11zdE")[0]) == "ac_output_main_switch"


# --- Readings ---------------------------------------------------------------

def test_power_field():
    kv = {"g": {"a": 5, "port_1_input_power": 3, "port_2_input_power": "4"}}
    assert readings.power_field(kv, "g", ["missing", "a"]) == 5
    assert readings.power_field(kv, "g", [r"port_\d+_input_power"]) == 7
    assert readings.power_field(kv, "g", ["missing"]) is None
    assert readings.power_field({"g": 1}, "g", ["a"]) is None


@pytest.mark.parametrize("total, ac, dc, expected", [
    (120, 50, 60, 120),
    (0, 50.7, 60.9, 110),  # a total of 0 gives way to its parts, each cut to whole watts
    (None, None, 12, 12),
    (None, None, None, None),
    (0, None, None, 0),
])
def test_total_power(total, ac, dc, expected):
    kv = {} if total is None else {"total": total}
    assert readings.total_power(kv, "total", ac, dc) == expected


def test_every_product_gives_a_complete_reading(product):
    """A reading with every field the TSL lists is complete and has every
    key the panel reads; a power reading is a number or None."""
    _, _, controls, properties = product
    s = make_station(controls)
    reading = s.reading(synthetic_reading(properties), "wifi")
    assert reading is not None
    assert reading["outputs"] == list(s.switches)
    for key in POWER_KEYS + ("input_w", "output_w"):
        assert reading[key] is None or isinstance(reading[key], int), key
    for output in ("ac", "dc"):
        assert reading[f"{output}_on"] is (True if output in s.switches else None)
    assert {spec["code"] for spec in reading["setting_specs"]} == set(s.offered)


def test_f3000lfp_reading():
    controls, _ = product_tsl(F3000LFP)
    kv = {
        "host_packet_data_jdb": {
            "host_packet_electric_percentage": 93,
            "host_packet_voltage": 53.08,
            "host_packet_current": -1.5,
            "host_packet_temp": 24.4,
        },
        "ac_data_output_hm": {"ac_output_power": 80, "ac_output_voltage": 229.6, "ac_output_hz": 49.9},
        "dc_data_output_hm": {"dc_output_power": 0},
        "ac_data_input_hm": {"ac_power": 0},
        "total_output_power": 80,
        "remain_time": 900,
        "ac_switch_hm": True,
        "dc_switch_hm": False,
        "key_light_us": 2,
        "beep_voice_us": True,
        "FAULT_ALARM_ENUM": [0, 99],
    }
    reading = make_station(controls, fault_labels={"0": "Battery Pack Low Temperature"}).reading(kv, "wifi")
    assert reading["soc"] == 93
    assert reading["state"] == "discharging"
    assert reading["minutes"] == 900
    assert reading["voltage"] == 53.1
    assert reading["temperature"] == 24
    assert reading["temperatures"] == {}
    assert (reading["ac_out_w"], reading["ac_out_v"], reading["ac_out_hz"]) == (80, 230, 50)
    assert reading["output_w"] == 80
    assert reading["dc_in_w"] == 0  # declared, not sent
    assert (reading["ac_on"], reading["dc_on"]) == (True, False)
    assert reading["settings"] == {"key_light_us": 2, "beep_voice_us": True}
    assert reading["faults"] == ["Battery Pack Low Temperature", "Unknown fault (alarm 99)"]
    assert reading["protection"] is False


def test_reading_waits_for_the_last_packet():
    controls, _ = product_tsl(F3000LFP)
    s = make_station(controls)
    assert s.reading({"host_packet_data_jdb": {}}, "wifi") is None
    assert s.reading({"ac_switch_hm": True}, "wifi") is None
    assert s.reading({"host_packet_data_jdb": {}, "ac_switch_hm": True}, "wifi") is not None


def test_a_group_sent_without_the_field_reads_none():
    kv = {"host_packet_data_jdb": {}, "ac_data_output_hm": {"ac_output_power": 10}}
    reading = readings.snapshot(kv, monitor_data.extract_soc)
    assert reading["ac_out_w"] == 10
    assert reading["ac_out_v"] is None
    assert reading["dc_out_w"] == 0


def test_an_undeclared_group_reads_none():
    reading = readings.snapshot({"host_packet_data_jdb": {}}, monitor_data.extract_soc, declared=lambda code: False)
    assert all(reading[key] is None for key in POWER_KEYS)


@pytest.mark.parametrize("current, input_w, output_w, state", [
    (1.0, 0, 0, "charging"),
    (-1.0, 0, 0, "discharging"),
    (0.1, 500, 0, "idle"),
    (None, 500, 100, "charging"),
    (None, 100, 500, "discharging"),
    (None, 0, 0, "idle"),
])
def test_charge_state(current, input_w, output_w, state):
    assert readings.charge_state(current, input_w, output_w) == state


def test_slow_drain_gets_an_estimate():
    kv = {"host_packet_data_jdb": {"host_packet_electric_percentage": 50, "host_packet_voltage": 50, "host_packet_current": -0.1}}
    reading = readings.snapshot(kv, monitor_data.extract_soc, {"capacity_wh": 3072})
    assert reading["state"] == "discharging"
    assert reading["minutes_estimated"] is True
    assert reading["minutes"] == round(3072 * 0.5 / 5 * 60)


def test_energy_counters():
    kv = {"ac_charge_energy": 0.25, "total_ac_charge_energy": 12.34}
    assert readings.energy_counters(kv) == {"session": {"ac_in": 250}, "total": {"ac_in": 12340}}


def test_attached_packs():
    kv = {"charging_pack_data_jdb": [
        {"charging_pack_status": 4},
        {"charging_pack_status": 1, "charging_pack_battery": 80.4, "charging_pack_voltage": 52.27},
    ]}
    assert readings.attached_packs(kv) == [{"soc": 80, "voltage": 52.3}]


@pytest.mark.parametrize("value, dtype, expected", [
    ("12", "INT", 12),
    ("1.5", "FLOAT", 1.5),
    ("true", "BOOL", True),
    ("0", "BOOL", False),
    ('{"a": 1}', "STRUCT", {"a": 1}),
    ("oops", "INT", "oops"),
])
def test_cloud_value(value, dtype, expected):
    assert cloud.cloud_value(value, dtype) == expected


# A station switched off stops reporting to the cloud. Its last report 400 s
# old, and "online" last saved from a report: the cloud's own flag is asked
# at once, not after CLOUD_ONLINE_INTERVAL.
class FakeCloud(cloud.CloudTransport):
    def __init__(self, cache, flag):
        super().__init__("/nonexistent", {"device_key": "DK", "product_key": "PK", "tsl_cache": {}})
        self.cache, self.flag, self.asked = cache, flag, 0

    def load_cache(self):
        return dict(self.cache)

    def save_cache(self, **changes):
        self.cache.update(changes)

    def fetch(self):
        return {"soc": 91}, self.cache["report"]

    def online(self):
        self.asked += 1
        return self.flag


def test_a_quiet_station_is_asked_about_at_once(monkeypatch):
    now = 1_000_000.0
    cache = {"device_key": "DK", "report": now - 400, "online": True, "online_at": now - 200}
    fake = FakeCloud(cache, flag=False)
    fake.fresh = True
    monkeypatch.setattr(cloud.time, "time", lambda: now)
    assert fake.read_status() == {}
    assert fake.asked == 1
    assert "station offline" in fake.last_error
    # Asked since it went quiet: not again until CLOUD_ONLINE_INTERVAL.
    assert fake.read_status() == {}
    assert fake.asked == 1
    monkeypatch.setattr(cloud.time, "time", lambda: now + cloud.CLOUD_ONLINE_INTERVAL)
    fake.read_status()
    assert fake.asked == 2


def test_a_recent_report_needs_no_question(monkeypatch):
    now = 1_000_000.0
    fake = FakeCloud({"device_key": "DK", "report": now - 60}, flag=False)
    fake.fresh = True
    monkeypatch.setattr(cloud.time, "time", lambda: now)
    assert fake.read_status() == {"soc": 91}
    assert fake.asked == 0


# --- Writing ----------------------------------------------------------------

@pytest.mark.parametrize("pair, error", [
    ("key_light_us=9", "key_light_us takes one of 0, 1, 2, 3"),
    ("key_light_us=bright", "key_light_us takes a number"),
    ("beep_voice_us=yes", "beep_voice_us takes on or off"),
    ("battery_percentage=1", "battery_percentage is not a setting the panel changes on this station"),
    ("high_frequency_reporting=on", "high_frequency_reporting is not a setting the panel changes on this station"),
])
def test_settings_are_checked_before_sending(pair, error):
    controls, _ = product_tsl(F3000LFP)
    with pytest.raises(errors.BridgeError, match=error):
        make_station(controls).settings([pair])


def test_a_valid_setting_goes_on_to_the_station():
    """With no transports, a setting that passes the checks fails only at
    sending."""
    controls, _ = product_tsl(F3000LFP)
    with pytest.raises(errors.BridgeError, match="station unreachable"):
        make_station(controls).settings(["key_light_us=1", "beep_voice_us=on"])


def test_no_switch_no_write():
    controls, _ = product_tsl("p11xEr")  # E-Charger-1200: DC only
    with pytest.raises(errors.BridgeError, match="no AC switch"):
        make_station(controls).apply(["ac"], True)


def test_control_payload():
    assert wifi.control_payload(5, True, "BOOL") == struct.pack(">H", (5 << 3) | 1)
    assert wifi.control_payload(5, False, "BOOL") == struct.pack(">H", 5 << 3)
    assert wifi.control_payload(88, 2, "ENUM")[:2] == struct.pack(">H", (88 << 3) | 2)


def test_write_result_plain_and_encrypted():
    cipher = bluetooth.AES_CBC(bytes(range(16)), bytes(16))
    refused = wifi.control_payload(1, 3, "INT")
    taken = wifi.control_payload(1, 0, "INT")
    assert wifi.write_result(refused, cipher.decrypt) == 3
    assert wifi.write_result(cipher.encrypt(refused), cipher.decrypt) == 3
    assert wifi.write_result(cipher.encrypt(taken), cipher.decrypt) == 0
    assert wifi.write_result(b"", cipher.decrypt) is None
    wifi.check_write_result(cipher.encrypt(taken), cipher.decrypt)
    with pytest.raises(errors.WriteRefused, match="result 3"):
        wifi.check_write_result(cipher.encrypt(refused), cipher.decrypt)


# --- Regions, specs and translations -----------------------------------------

def test_region_grid():
    assert readings.region_grid("na") == "110"
    assert readings.region_grid(None) == "110"
    assert readings.region_grid("eu") == "230"
    assert readings.spec_grid("230", {"region": "na"}) == "230"
    assert readings.spec_grid(None, {"region": "eu"}) == "230"


def test_model_specs():
    specs = readings.model_specs("F3000LFP", "230")
    assert specs and set(specs) <= {*readings.SPEC_FIELDS, "capacity_wh"}
    assert readings.model_specs("NO-SUCH-MODEL", "230") == {}


def catalog(language):
    with open(os.path.join(ROOT, "i18n", f"{language}.json"), encoding="utf-8") as handle:
        return json.load(handle)


@pytest.mark.parametrize("language", ["en", "uk", "de", "pl", "ja"])
def test_every_setting_group_is_named(language):
    strings = catalog(language)
    for group in set(tsl.SETTING_GROUPS.values()) | {"screenOff"}:
        assert strings.get(f"setting.{group}.label"), group
        assert strings.get(f"setting.{group}.hint"), group


def test_a_full_pack_beside_the_grid_holds_steady():
    # An F3000LFP at 100 % with AC in: 50 W from the grid, 16 W from the pack.
    kv = {
        "host_packet_data_jdb": {"host_packet_electric_percentage": 100, "host_packet_voltage": 54, "host_packet_current": -0.3},
        "ac_data_input_hm": {"ac_power": 50},
        "ups_status_hm": True,
        "remain_time": 5940,
    }
    reading = readings.snapshot(kv, monitor_data.extract_soc, {"capacity_wh": 3072})
    assert (reading["state"], reading["minutes"], reading["minutes_estimated"]) == ("idle", None, False)


def test_a_load_past_the_grid_still_discharges():
    kv = {
        "host_packet_data_jdb": {"host_packet_electric_percentage": 80, "host_packet_voltage": 52, "host_packet_current": -10},
        "ac_data_input_hm": {"ac_power": 1500},
        "ups_status_hm": True,
        "remain_time": 300,
    }
    reading = readings.snapshot(kv, monitor_data.extract_soc, {"capacity_wh": 3072})
    assert (reading["state"], reading["minutes"]) == ("discharging", 300)


def test_the_bypass_flag_alone_means_the_grid():
    kv = {
        "host_packet_data_jdb": {"host_packet_electric_percentage": 100, "host_packet_voltage": 54, "host_packet_current": -0.1},
        "ups_status_hm": True,
    }
    reading = readings.snapshot(kv, monitor_data.extract_soc, {"capacity_wh": 3072})
    # Not the slow-drain estimate of a pack on its own.
    assert (reading["state"], reading["minutes"]) == ("idle", None)


def test_a_drain_beside_a_grid_known_to_be_there_holds_steady():
    # A plugged-in F3000LFP at 100 % reading 0 W from the grid for once.
    reading = {"state": "discharging", "minutes": 5940, "minutes_estimated": True, "battery_w": -16}
    assert readings.held_beside_grid(reading) == {"state": "idle", "minutes": None, "minutes_estimated": False}
    assert readings.held_beside_grid({**reading, "battery_w": -400}) == {}
    assert readings.held_beside_grid({**reading, "state": "charging"}) == {}


def test_the_charger_status_tells_the_grid_is_there():
    # An F3000LFP plugged in at 100 %, its AC output off: no bypass flag, and
    # the AC input reading 0 W for once.
    pack = {"host_packet_electric_percentage": 100, "host_packet_voltage": 56.7, "host_packet_current": -0.3}
    kv = {"host_packet_data_jdb": pack, "ac_data_input_hm": {"ac_power": 0}, "device_status_hm": 1, "remain_time": 5994}
    reading = readings.snapshot(kv, monitor_data.extract_soc, {"capacity_wh": 3072})
    assert reading["ac_in_connected"] is True
    assert (reading["state"], reading["minutes"]) == ("idle", None)
    # The cable pulled: status 0.
    reading = readings.snapshot({**kv, "device_status_hm": 0}, monitor_data.extract_soc, {"capacity_wh": 3072})
    assert reading["ac_in_connected"] is False
    assert reading["state"] == "discharging"


def test_charging_from_solar_alone_is_not_the_grid():
    kv = {"ac_data_input_hm": {"ac_power": 0}, "dc_data_input_hm": {"dc_input_power": 300}, "device_status_hm": 1}
    assert readings.grid_connected(kv, 0, 300) is False
    assert readings.grid_connected(kv, 200, 300) is True
    assert readings.grid_connected({}, None, None) is None
    assert readings.grid_connected({}, 0, None) is False


def test_a_small_drain_beside_the_sun_holds_steady():
    # Solar alone, no grid: outside power for the charge state, not AC input.
    kv = {
        "host_packet_data_jdb": {"host_packet_electric_percentage": 100, "host_packet_voltage": 54, "host_packet_current": -0.3},
        "ac_data_input_hm": {"ac_power": 0},
        "dc_data_input_hm": {"dc_input_power": 120},
        "device_status_hm": 1,
        "remain_time": 5940,
    }
    reading = readings.snapshot(kv, monitor_data.extract_soc, {"capacity_wh": 3072})
    assert reading["ac_in_connected"] is False
    assert (reading["state"], reading["minutes"], reading["minutes_estimated"]) == ("idle", None, False)


def test_the_v3000_status_code_counts_too():
    # The V3000's TSL names it device_status_hm_us.
    assert readings.device_status({"device_status_hm_us": 1}) == 1
    assert readings.device_status({"device_status_hm": 0, "device_status_hm_us": 1}) == 0
    assert readings.device_status({}) is None
    assert readings.grid_connected({"device_status_hm_us": 1}, 0, 0) is True
    controls, _ = product_tsl("p11xZf")
    assert make_station(controls).faults({"device_status_hm_us": readings.PROTECTION_STATUS})["protection"] is True


def test_every_product_has_a_status_code():
    for key in PRODUCTS:
        codes = {prop["code"] for prop in PRODUCTS[key]["properties"]}
        assert codes & set(readings.STATUS_CODES), PRODUCTS[key]["name"]


def test_other_temperatures_when_the_model_sends_them():
    assert readings.temperatures({"inverter_temp": 41, "battery_temp": 28.6, "charging_plate_temp": 33.2}) == {
        "inverter": 41, "battery": 29, "charger": 33,
    }
    # Only those sent; a bad value is left out.
    assert readings.temperatures({"battery_temp": 27.4, "inverter_temp": "x"}) == {"battery": 27}
    assert readings.temperatures({}) == {}


def test_every_temperature_code_is_in_some_product():
    codes = {prop["code"] for product in PRODUCTS.values() for prop in product["properties"]}
    assert set(readings.TEMPERATURE_CODES.values()) <= codes


class SilentAfterWrite:
    """A Wi-Fi link that takes the write, then hears nothing more, as when
    the AC output powers the router."""
    last_error = ""

    def connect(self):
        return True

    def disconnect(self):
        pass

    def send_controls(self, items):
        return True

    def read_status(self):
        return {}


def test_a_switch_sent_then_unheard_says_it_was_sent(monkeypatch):
    controls, _ = product_tsl(F3000LFP)
    station = make_station(controls)
    station.transports = [("wifi", SilentAfterWrite())]
    monkeypatch.setattr(station_module.time, "sleep", lambda _: None)
    result = station.apply(["ac"], False)
    assert (result["ok"], result["sent"]) == (False, True)
    assert result["error"] == "AC off: sent but not confirmed"


class ReadsAfterTheSwitch(SilentAfterWrite):
    """Bluetooth, still reaching the station once Wi-Fi went down."""

    def read_status(self):
        return {"read": True}


def silent_wifi_station(monkeypatch, *others):
    controls, _ = product_tsl(F3000LFP)
    station = make_station(controls)
    wifi_link = SilentAfterWrite()
    station.transports = [("wifi", wifi_link), *others]
    monkeypatch.setattr(station_module.time, "sleep", lambda _: None)
    reads = []

    def reading(kv, name, read_at=None):
        reads.append(name)
        return {"ac_on": False, "dc_on": False, "transport": name} if kv else None

    monkeypatch.setattr(station, "reading", reading)
    return station, reads


def test_a_switch_that_silences_wifi_is_confirmed_over_bluetooth(monkeypatch):
    station, reads = silent_wifi_station(monkeypatch, ("bluetooth", ReadsAfterTheSwitch()))
    result = station.apply(["ac"], False)
    assert (result["ok"], result["transport"]) == (True, "bluetooth")
    # The held Wi-Fi session gave nothing, and no fresh Wi-Fi one was tried.
    assert reads == ["bluetooth"]


def test_a_silent_wifi_with_nothing_else_gives_up_at_once(monkeypatch):
    station, reads = silent_wifi_station(monkeypatch)
    result = station.apply(["ac"], False)
    assert (result["ok"], result["sent"]) == (False, True)
    assert reads == []


class UnansweredWrite(SilentAfterWrite):
    """A Wi-Fi link that dies with the write: sent, and not a packet back."""

    def __init__(self):
        self.sends = 0

    def send_controls(self, items):
        self.sends += 1
        self.unanswered = True
        return False


def test_a_write_with_no_answer_is_not_sent_again_and_confirms_elsewhere(monkeypatch):
    controls, _ = product_tsl(F3000LFP)
    station = make_station(controls)
    link = UnansweredWrite()
    station.transports = [("wifi", link), ("bluetooth", ReadsAfterTheSwitch())]
    sleeps = []
    monkeypatch.setattr(station_module.time, "sleep", sleeps.append)
    monkeypatch.setattr(station, "reading",
                        lambda kv, name, read_at=None: {"ac_on": False, "transport": name} if kv else None)
    result = station.apply(["ac"], False)
    assert (result["ok"], result["transport"], link.sends) == (True, "bluetooth", 1)
    # Bluetooth went at once, with no wait for new Wi-Fi sessions.
    assert sleeps == []
    assert [step for _, step in station.trace] == [
        "sent over wifi, no answer",
        "bluetooth: connected",
        "bluetooth: reading, 1 fields",
        "confirming read: bluetooth",
    ]


@pytest.mark.parametrize(("route", "state", "reached"), [
    ({"dst": "192.168.0.200", "dev": "wlo1"}, "up", True),
    # Wi-Fi that lost its access point: the route stays a while, the link not.
    ({"dst": "192.168.0.200", "dev": "wlo1"}, "dormant", False),
    ({"dst": "192.168.0.200", "dev": "wlo1"}, "down", False),
    # A state the kernel leaves unknown, as some drivers do, still counts.
    ({"dst": "192.168.0.200", "dev": "wlo1"}, "unknown", True),
    ({"dst": "192.168.0.200", "dev": "wlo1"}, None, True),
    ({"dst": "192.168.0.200", "dev": "wlo1", "gateway": "10.0.0.1"}, "up", False),
])
def test_on_station_network(monkeypatch, route, state, reached):
    monkeypatch.setattr(wifi, "helper", lambda argv: (0, json.dumps([route])))
    monkeypatch.setattr(wifi, "operstate", lambda interface: state)
    assert wifi.on_station_network("192.168.0.200") is reached


def test_a_bluetooth_reading_waits_for_its_marker(monkeypatch):
    """With Wi-Fi gone the station spaces a reading's packets out: the wait
    after the first goes on until the marker is in, not a short tail."""
    link = bluetooth.BleTransport.__new__(bluetooth.BleTransport)
    link.indications, link.marker = [], "ac_switch_hm"
    # Two notifications, one packet each: the marker comes in the second.
    arriving = [b"\x1b\x00\x00first", b"\x1b\x00\x00second"]
    waits = []

    def recv(timeout):
        waits.append(timeout)
        return arriving.pop(0) if arriving else None

    monkeypatch.setattr(link, "_recv", recv)
    monkeypatch.setattr(link, "_packets", lambda raw: [{"cmd": 0x0014, "part": raw}] if raw else [])
    monkeypatch.setattr(link, "_reading", lambda packets: {"ac_switch_hm": True} if packets and b"second" in packets[0]["part"] else {"soc": 1} if packets else {})
    link._collect(until=(0x0014,), complete=lambda packets: link.marker in link._reading(packets))
    # Waiting after the first packet was the reply's whole limit, not BLE_TAIL;
    # after the marker, the tail.
    assert waits[1] > bluetooth.BLE_TAIL
    assert waits[2] <= bluetooth.BLE_TAIL


def test_a_run_goes_to_the_log(tmp_path, monkeypatch):
    from pecron_bridge import cli
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    monkeypatch.setattr(cli, "LOG_KEEP", 2)
    station = make_station(product_tsl(F3000LFP)[0])
    station.note("wifi: connected")
    args = type("Args", (), {"command": "set", "outputs": ["ac"], "state": "off"})()
    for _ in range(3):
        cli.log_run(args, station, {"ok": True, "transport": "wifi"}, None)
    cli.log_run(args, station, None, "station unreachable")
    lines = [json.loads(line) for line in (tmp_path / "pecron" / "bridge.log").read_text().splitlines()]
    # Trimmed to the last LOG_KEEP once past a fifth more.
    assert len(lines) == 2
    assert lines[-1]["run"] == "set ac off"
    assert (lines[-1]["ok"], lines[-1]["error"]) == (False, "station unreachable")
    assert lines[-1]["steps"][0][1] == "wifi: connected"


def test_a_bluetooth_reading_takes_every_packet_with_a_payload(monkeypatch):
    link = bluetooth.BleTransport.__new__(bluetooth.BleTransport)
    link.controls = {}

    class Protocol:
        @staticmethod
        def _ttlv_parse_fields(payload):
            return [(1, "NUM", payload)]

        @staticmethod
        def _fields_to_kv(fields, controls=None):
            return {"fields": [value for _, _, value in fields]}

    link.protocol = Protocol()
    monkeypatch.setattr(link, "_cipher", lambda: type("C", (), {"decrypt": staticmethod(lambda data: data)})())
    packets = [{"cmd": 0x0012, "payload": b""}, {"cmd": 0x0014, "payload": b"a" * 16}, {"cmd": 0x0015, "payload": b"b" * 16}]
    assert link._reading(packets) == {"fields": [b"a" * 16, b"b" * 16]}


class Asleep(SilentAfterWrite):
    """Bluetooth to a sleeping station: logged in, then not a notification."""

    def read_status(self):
        self.asleep = True
        self.last_error = "asleep, sending no readings until an output is turned on"
        return {}


def test_a_sleeping_station_says_so(monkeypatch):
    from pecron_bridge import cli
    controls, _ = product_tsl(F3000LFP)
    station = make_station(controls)
    link = Asleep()
    station.transports = [("bluetooth", link)]
    monkeypatch.setattr(station_module.time, "sleep", lambda _: None)
    monkeypatch.setattr(cli, "relocate", lambda config, station: None)
    with pytest.raises(errors.StationAsleep, match="bluetooth: asleep"):
        cli.status("/nonexistent", station)


class WakesWithTheWrite(SilentAfterWrite):
    """Bluetooth to a sleeping station that the switch wakes: silent on the
    session the write went over, a reading on the next."""

    sessions = 0

    def connect(self):
        self.sessions += 1
        return True

    def read_status(self):
        return {"read": True} if self.sessions > 1 else {}


def test_a_switch_that_wakes_the_station_confirms_on_a_fresh_bluetooth_session(monkeypatch):
    controls, _ = product_tsl(F3000LFP)
    station = make_station(controls)
    link = WakesWithTheWrite()
    station.transports = [("bluetooth", link)]
    monkeypatch.setattr(station_module.time, "sleep", lambda _: None)
    monkeypatch.setattr(station, "reading",
                        lambda kv, name, read_at=None: {"ac_on": True, "transport": name} if kv else None)
    result = station.apply(["ac"], True)
    assert (result["ok"], result["transport"], link.sessions) == (True, "bluetooth", 2)


def test_a_bluetooth_read_with_no_first_packet_gives_up_early(monkeypatch):
    """A sleeping station sends nothing: the wait for the first notification
    is BLE_READ_FIRST, not the reply's whole limit."""
    link = bluetooth.BleTransport.__new__(bluetooth.BleTransport)
    link.indications = []
    waits = []

    def recv(timeout):
        waits.append(timeout)

    monkeypatch.setattr(link, "_recv", recv)
    link._collect(until=(0x0014,), first=bluetooth.BLE_READ_FIRST)
    assert len(waits) == 1
    assert waits[0] <= bluetooth.BLE_READ_FIRST


def ble_link(marker="ac_switch_hm"):
    link = bluetooth.BleTransport.__new__(bluetooth.BleTransport)
    link.marker, link.detail, link.indications = marker, "MTU 256", []
    return link


def test_a_bluetooth_read_with_not_a_notification_finds_the_station_asleep(monkeypatch):
    link = ble_link()

    def silent(cmd, payload=b"", **kwargs):
        link.received = (0, 0)
        return []

    monkeypatch.setattr(link, "_send", silent)
    assert link.read_status() == {}
    assert link.asleep is True
    assert link.last_error.startswith("asleep")


def test_a_bluetooth_read_cut_short_is_incomplete_not_asleep(monkeypatch):
    link = ble_link()

    def partial(cmd, payload=b"", **kwargs):
        link.received = (1, 40)
        return [{"cmd": 0x0014, "payload": b"x" * 16}]

    monkeypatch.setattr(link, "_send", partial)
    monkeypatch.setattr(link, "_reading", lambda packets: {"soc": 50} if packets else {})
    assert link.read_status() == {"soc": 50}
    assert link.asleep is False
    assert link.last_error.startswith("incomplete reading: 1 fields, no ac_switch_hm, packets: 0x0014")


def test_an_asleep_station_reaches_the_widget_as_asleep(monkeypatch, capsys):
    from pecron_bridge import cli

    def asleep(args):
        raise errors.StationAsleep("station unreachable (bluetooth: asleep)")

    monkeypatch.setattr(cli, "run", asleep)
    monkeypatch.setattr("sys.argv", ["pecron-bridge", "status"])
    assert cli.main() == 1
    assert json.loads(capsys.readouterr().out) == {
        "ok": False, "error": "station unreachable (bluetooth: asleep)", "asleep": True,
    }


def test_no_network_is_told_from_a_failing_cloud():
    import errno
    import socket
    import urllib.error
    assert cloud.no_network(urllib.error.URLError(socket.gaierror(-3, "Temporary failure in name resolution")))
    assert cloud.no_network(urllib.error.URLError(OSError(errno.ENETUNREACH, "Network is unreachable")))
    assert not cloud.no_network(urllib.error.URLError(TimeoutError("timed out")))
    assert not cloud.no_network(urllib.error.URLError(ConnectionRefusedError(errno.ECONNREFUSED, "refused")))


@pytest.mark.parametrize(("code", "out", "route"), [
    (0, '[{"dst":"default","gateway":"192.168.0.1","dev":"wlo1"}]', True),
    (0, "[]", False),
    (0, "", False),
    # Can't tell: the cloud is tried, as before.
    (1, "", True),
])
def test_has_internet_route(monkeypatch, code, out, route):
    monkeypatch.setattr(cloud, "helper", lambda argv: (code, out))
    assert cloud.has_internet_route() is route


class Offline(SilentAfterWrite):
    """The cloud with no network: each read fails at once, and says why."""

    reads = 0

    def read_status(self):
        self.reads += 1
        self.no_network = True
        self.last_error = "cloud unreachable"
        return {}


def test_the_cloud_with_no_network_is_tried_once(monkeypatch):
    station = make_station(product_tsl(F3000LFP)[0])
    link = Offline()
    station.transports = [("cloud", link)]
    sleeps = []
    monkeypatch.setattr(station_module.time, "sleep", sleeps.append)
    assert station.read() is None
    assert (link.reads, sleeps) == (1, [])
