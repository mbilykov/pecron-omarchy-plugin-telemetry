"""What the product's TSL (its data model in the Pecron cloud) gives the panel:
the settings it may change, their options, and the fault names."""

import json
import urllib.error
import urllib.request

from .cloud import CLOUD_TIMEOUT
from .readings import FAULT_CODE

# Station settings the panel may change, by TSL code, each with the group the
# panel names and orders it by: codes that differ between models but mean the
# same setting share a group. Only these are offered; output voltage and
# frequency, battery limits, bypass and input modes, and the like are left
# out on purpose (see docs/telemetry-fields.md). An ENUM's values and their
# names come from the product's TSL, saved at setup in tsl_cache, as they
# differ between models.
SETTING_GROUPS = {
    "eco_onoff_us": "eco",
    "eco_quite_mode_as": "eco",
    "eco_mode_us": "eco",
    "beep_voice_us": "buzzer",
    "buzzer_sound_as": "buzzer",
    "false_touch_us": "touchLock",
    "device_touch_locking_as": "touchLock",
    "device_touch_lock_as": "touchLock",
    "auto_light_flag_as": "autoDim",
    "machine_screen_light_as": "screenBrightness",
    "machine_screen_light_us": "screenBrightness",
    "device_screen_brightness_as": "screenBrightness",
    "key_light_us": "keyBrightness",
    "machine_btn_light_us": "keyBrightness",
    "battery_indicator_us": "batteryIndicator",
    "led_status_hm": "led",
    "screen_off_time_st": "screenOff",
    "screen_power_statistics_mode_us": "screenStats",
    "device_standy_times_as": "standby",
    "device_standby_time_st": "standby",
    "noastime_io": "noOutputOff",
    "ac_standby_time_st": "acStandby",
    "dc_standby_time_st": "dcStandby",
    "ac_charging_power_ios": "acChargingSpeed",
    "ac_output_memory_lab": "acMemory",
    "ac_nor_open_lab": "acMemory",
    "dc_output_memory_lab": "dcMemory",
    "dc_nor_open_lab": "dcMemory",
    "output_io_memory_us": "outputMemory",
    "MemoryOutput_us": "outputMemory",
}
# An ENUM's names for a tsl_cache saved before setup kept its values (before
# pecron-monitor 0.8.8): the F3000LFP's, values 0 up.
SETTING_FALLBACK_NAMES = {
    "ac_charging_power_ios": ["20%", "40%", "60%", "80%", "100%"],
    "key_light_us": ["OFF", "10%", "50%", "100%"],
    "device_standy_times_as": ["30Minute", "2Hour", "6Hour", "24Hour", "7Day"],
    "screen_power_statistics_mode_us": [
        "PV Input Energy", "Mains Input Energy", "DC Output Energy", "AC Output Energy", "Battery Output Energy",
    ],
}


def product_properties(token, region, product_key):
    """The product's full TSL properties, which the vendored get_product_tsl
    boils down. [] when they can't be had."""
    request = urllib.request.Request(
        region["base_url"] + f"/v2/binding/enduserapi/productTSL?pk={product_key}"
    )
    request.add_header("Authorization", token)
    try:
        with urllib.request.urlopen(request, timeout=CLOUD_TIMEOUT) as response:
            data = json.loads(response.read()).get("data") or {}
        return [prop for prop in data.get("properties") or [] if isinstance(prop, dict)]
    except (OSError, ValueError, AttributeError):
        return []


def fault_labels(properties):
    """The product's fault alarm names by code, from its full TSL."""
    for prop in properties:
        if prop.get("code") == FAULT_CODE:
            return {str(spec["value"]): spec["name"] for spec in prop.get("specs") or []
                    if "value" in spec and spec.get("name")}
    return {}


def with_option_names(controls, properties):
    """controls with each ENUM's option names from the full TSL as names, in
    the order of its values, which the vendored get_product_tsl leaves out."""
    specs = {prop.get("code"): prop.get("specs") for prop in properties}
    for code, entry in controls.items():
        if not isinstance(entry, dict) or not entry.get("values") or not isinstance(specs.get(code), list):
            continue
        named = {}
        for spec in specs[code]:
            try:
                named[int(str(spec.get("value")).strip())] = str(spec.get("name") or "").strip()
            except (AttributeError, ValueError):
                continue
        entry["names"] = [named.get(value) or str(value) for value in entry["values"]]
    return controls


def station_settings(controls):
    """The settings in SETTING_GROUPS this station's TSL has and lets write,
    by code: group, type and desc, and for an ENUM its values and their names.
    An ENUM with no values saved falls back to SETTING_FALLBACK_NAMES, or is
    left out."""
    settings = {}
    for code, group in SETTING_GROUPS.items():
        entry = controls.get(code)
        if not isinstance(entry, dict) or "W" not in str(entry.get("access", "R")).upper():
            continue
        kind = str(entry.get("type", "")).upper()
        desc = str(entry.get("desc") or code).strip()
        # Three models name this the screen's timeout rather than the station's.
        if code == "noastime_io" and "screen" in desc.lower():
            group = "screenOff"
        setting = {"group": group, "type": kind, "desc": desc}
        if kind == "ENUM":
            values = entry.get("values")
            if values:
                names = entry.get("names")
                if not isinstance(names, list) or len(names) != len(values):
                    names = [str(value) for value in values]
            elif code in SETTING_FALLBACK_NAMES:
                names = SETTING_FALLBACK_NAMES[code]
                values = list(range(len(names)))
            else:
                continue
            setting.update(values=list(values), names=list(names))
        elif kind != "BOOL":
            continue
        settings[code] = setting
    return settings
