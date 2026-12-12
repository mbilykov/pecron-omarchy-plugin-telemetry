# Telemetry fields

Everything the plugin can read from the station over local Wi-Fi, the settings
it exposes, and the values we can compute from them. The field list comes from
the station's TSL (`tsl_cache` in `~/.config/pecron/config.yaml`); units and
ENUM names from the full TSL, which the cloud's `productTSL` returns and
`tsl_cache` leaves out. The sample
values are from one full read of an F3000LFP on 2026-11-03: 83 % charge, AC on,
a load of about 10 W.

The bridge's `status` command currently passes on only part of this. See
`snapshot()` in `pecron_bridge/readings.py`.

## Read from the station

| Value | Field | Sample | Description |
|-------|-------|--------|-------------|
| Charge | `battery_percentage` | 83 | Station charge, %. |
| Runtime left | `remain_time` | 4080 | Minutes on battery at the actual drain. See [Notes](#notes). |
| Time to full | `remain_charging_time` | 0 | Minutes until full while charging. |
| Total input | `total_input_power` | 0 | All input power, W. |
| Total output | `total_output_power` | 0 | All output power, W. Reads 0 for small loads. |
| AC input | `ac_data_input_hm.ac_power` | 0 | Grid input power, W. |
| DC/PV input | `dc_data_input_hm.dc_input_power` | 0 | Solar or car input power, W. |
| AC output | `ac_data_output_hm.ac_output_power` | 0 | Power drawn from the AC outlets, W. |
| AC voltage | `ac_data_output_hm.ac_output_voltage` | 229 | Voltage at the outlets, V. |
| AC frequency | `ac_data_output_hm.ac_output_hz` | 49 | Frequency at the outlets, Hz. |
| AC power factor | `ac_data_output_hm.ac_output_pf` | 0 | Power factor of the load. The TSL gives unit "PF", step 0.1, so 0–1 rather than %, but only 0, at no load, has been seen. |
| DC output | `dc_data_output_hm.dc_output_power` | 0 | Power drawn from USB and 12 V, W. |
| Main pack charge | `host_packet_data_jdb.host_packet_electric_percentage` | 83 | Built-in battery charge, %. |
| Pack voltage | `host_packet_data_jdb.host_packet_voltage` | 53.08 | V. |
| Pack current | `host_packet_data_jdb.host_packet_current` | −0.74 | A. Negative means discharging. |
| Pack temperature | `host_packet_data_jdb.host_packet_temp` | 26 | °C; the panel shows °F when its Temperature setting says so. |
| Other temperatures | `inverter_temp`, `battery_temp`, `charging_plate_temp` | absent | °C, in the TSL of the E2400XXX, E3600, E3600LFP and E3800LFP only; the battery's and charging board's to 0.1, the inverter's whole. Shown, in whole degrees, when a reading has them. Not tried on a station: how `battery_temp` differs from the pack temperature, which those models also have, is unknown. |
| Pack status | `host_packet_data_jdb.host_packet_status` | 0 | Status code. Labels exist only for other models (0 = "No Charge"). On an F3000LFP it went from 1 to 0 with `device_status_hm` when the mains cable was pulled. |
| Extra packs | `charging_pack_data_jdb[0..5]` | 6 empty slots | Per slot: number, status (4 = not connected), V, A, °C, %. |
| Extra pack connected | `add_bat_status_hm` | false | Flag. |
| Device status | `device_status_hm` | 0 | Status code. The F3000's own TSL names 0 Shutdown, 1 Charging, 2 DC discharge, 3 AC discharge, 4 Standby, 5 Protection, yet it reads 0 while AC is on. Plugged in at 100 % with its pack giving 0.13 A, it read 1, and 0 a moment after the cable was pulled: 1 means a charger is plugged in, charging or not. The bridge takes 1 as mains on the AC input (`ac_in_connected`) unless only PV brings power, and 5 as protection mode, not yet seen on a real station. Every product's TSL has it with these six values, but the V3000's, which names it `device_status_hm_us`; the bridge reads either. |
| Fault alarm | `FAULT_ALARM_ENUM` (67) | absent | Sent only while a fault is on, never in a normal reading. 72 codes in the TSL, such as 1 Battery Pack Overtemperature, 21 Inverter Output Overload, 24 Fan Failure; setup saves their names as `fault_labels`. The panel shows a banner for it. Not yet seen on a real station, so whether it comes as one code or a list is a guess; both are read. |
| UPS | `ups_status_hm` | false | Whether UPS mode is active. |
| AC on | `ac_switch_hm` | true | AC output state. Writable. |
| DC on | `dc_switch_hm` | false | DC output state. Writable. |
| PV, this session | `solar_panel_power_generation` | 0 | Solar energy in the current session, kWh. |
| PV, lifetime | `total_energy` | 0 | Solar energy, all time, kWh. |
| AC charge, this session | `ac_charge_energy` | 0 | Energy charged from the grid in the current session, kWh. |
| AC charge, lifetime | `total_ac_charge_energy` | 8.37 | Energy charged from the grid, all time, kWh. |
| AC output, this session | `ac_output_energy` | 0.065 | Energy delivered through AC in the current session, kWh. |
| AC output, lifetime | `total_ac_output_energy` | 1.535 | Energy delivered through AC, all time, kWh. |
| DC output, this session | `dc_output_energy` | 0 | Energy delivered through DC in the current session, kWh. |
| DC output, lifetime | `total_dc_output_energy` | 0 | Energy delivered through DC, all time, kWh. |

All eight counters come over Wi-Fi, Bluetooth and the cloud alike, in steps of
0.01 kWh. The bridge passes them on as `energy` in whole Wh, `{"session":
{"ac_in", "pv_in", "ac_out", "dc_out"}, "total": {...}}`, for the panel's
STATS block. Right after the station was switched on, every session counter
read 0, so a session probably starts at power-on.

Declared in the TSL but missing from the read:

- `FAULT_ALARM_ENUM`: a fault code, probably sent only when there is a fault.
- `device_manual`: a link to the user manual.

### Other models (readings)

The fields above are the F3000LFP's. Across the 51 products in the cloud's
product list (TSL fetched 2026-12-12), most share them, but some families
name them differently, and the bridge reads each value from the first field
a reading carries (`POWER_FIELDS` and `SWITCH_CODES` in `pecron_bridge/readings.py`).
Only the first of each has been read from a station; the rest come from other
models' TSL and are untested.

| Value | Fields, in order | Models with the first |
|-------|------------------|-----------------------|
| AC input | `ac_data_input_hm.ac_power`, `.ac_input_total_power`, `.l1_ac_input_power` | 39 |
| AC output | `ac_data_output_hm.ac_output_power`, `.ac_output_total_power`, the sum of `.l<N>_ac_output_power` | 43 |
| DC/PV input | `dc_data_input_hm.dc_input_power`, `.dc_input_total_power`, the sum of `.port_<N>_`, `.XT60_<N>_`, `.UsbC_<N>_input_power` | 45 |
| DC output | `dc_data_output_hm.dc_output_power`, `.dc_output_total_power`, the sum of `.port_<N>_`, `.A<N>_`, `.C<N>_`, `.dc<N>_output_power` | 45 |
| AC voltage, frequency | `ac_data_output_hm.ac_output_voltage`/`_hz`, `.l1_ac_output_voltage`/`_frequency` | 40, 39 |
| Total input, output | `total_input_power`/`total_output_power`, else AC + DC | 45 |
| AC switch | `ac_switch_hm`, `ac_output_main_switch` (E2400LFP PRO, F3800LFP, F4600LFP, H8), `ac_switch_hm_out` (V3000) | 43 |
| DC switch | `dc_switch_hm`, `dc_output_main_switch` (E2400LFP PRO, F3800LFP, F4600LFP) | 46 |

A value the model has no field for is shown as a dash, not 0: the FD300LFP,
E-Charger-1200 and WB12200 have no AC at all, the H8 and V3000 no DC output.
An output with no writable switch has no switch in the panel; the WB12200's
DC switch is read-only. A reading counts as complete once the main pack and
the first switch code the TSL has have arrived, since the station sends it in
more than one packet. The energy counters are in only about 11 models' TSL,
charge time left in 42, the pack temperature in 49. The TSL's step for the
pack's voltage and current also varies (0.01 to 100), which the bridge does
not apply: the numbers come with their own decimals, but whether any model
needs scaling is unknown.

## Station settings

All of these are marked writable (RW) in the TSL. The panel's STATION SETTINGS
block changes them, except high-frequency reporting, through `pecron-bridge
settings`, and confirms each change in a reading, as it does the AC and DC
switches. Several settings go in one write packet, which the station applies
field by field, BOOL and ENUM alike (tested over Wi-Fi).

Number writes carry a meta byte after the tag (sign, decimals, byte count less
one), as `_ttlv_parse_fields` reads them; the bridge encodes them with the
vendored `_ttlv_encode_number`. pecron-monitor before 0.8.6 left the byte out,
so the station dropped its ENUM writes. The station stores an ENUM value out
of its range as it is (`key_light_us` 9 was taken), so the bridge allows only
the values the station's TSL lists; see [write results](04-transports.md#write-results).

### Other models

The same setting has different codes, and the same code different options,
on different models: across the 51 products in the cloud's product list
(2026-12-12), `ac_charging_power_ios` alone comes in eight variants, such as
20-100 % in five steps, 25-100 % in four, and values 0, 10 … 100. So setup
keeps each ENUM's values (`values`, from pecron-monitor 0.8.8's
`get_product_tsl`) and their names (`names`, from the full `productTSL`) in
`tsl_cache`, and the panel shows the options the station's own TSL gives. A
`tsl_cache` saved before that has neither: the bridge then uses the
F3000LFP's values and names for the four ENUMs below, and leaves out any
other ENUM until the station is connected again.

Only a fixed list of codes is offered, `SETTING_GROUPS` in `pecron_bridge/tsl.py`,
each in a group that names and orders it in the panel (`setting.<group>.*` in
`i18n/`):

| Group | Codes | Models |
|-------|-------|--------|
| eco | `eco_onoff_us`, `eco_quite_mode_as`, `eco_mode_us` | 33 |
| buzzer | `beep_voice_us`, `buzzer_sound_as` | 14 |
| touchLock | `false_touch_us`, `device_touch_locking_as`, `device_touch_lock_as` | 20 |
| autoDim | `auto_light_flag_as` | 37 |
| screenBrightness | `machine_screen_light_as`, `machine_screen_light_us`, `device_screen_brightness_as` | 37 |
| keyBrightness | `key_light_us`, `machine_btn_light_us` | 12 |
| batteryIndicator | `battery_indicator_us` | 2 |
| led | `led_status_hm` | 13 |
| screenOff | `screen_off_time_st`; `noastime_io` where the TSL calls it the screen-off time | 5 |
| screenStats | `screen_power_statistics_mode_us` | 9 |
| standby | `device_standy_times_as`, `device_standby_time_st` | 25 |
| noOutputOff | `noastime_io` | 34 |
| acStandby | `ac_standby_time_st` | 2 |
| dcStandby | `dc_standby_time_st` | 1 |
| acChargingSpeed | `ac_charging_power_ios` | 34 |
| acMemory | `ac_output_memory_lab`, `ac_nor_open_lab` | 9 |
| dcMemory | `dc_output_memory_lab`, `dc_nor_open_lab` | 7 |
| outputMemory | `output_io_memory_us`, `MemoryOutput_us` | 5 |

Option names are shown translated where the panel knows them
(`setting.option.*`, some only in Chinese in the TSL), durations such as
`30Minute` or `48 Hours` in the language's units (`setting.duration.*`), and
anything else, such as percentages, as the TSL has it.

Left out on purpose, though writable: AC output voltage and frequency,
battery charge and discharge limits, battery coding, the bypass and UPS
switches, DC and XT60 input modes, output source priority, generator charging,
the output switches (the panel's AC and DC), fault alarm codes,
high-frequency reporting, and test codes such as `bool_hm`. Only the F3000LFP's
eight settings below have been tried on a station; the rest are as the TSL
describes them.

The F3000LFP's (product key `p11wPr`):

| Value | Field | Type | Sample | Description |
|-------|-------|------|--------|-------------|
| ECO | `eco_onoff_us` (84) | BOOL | false | Per the manual: AC charging at 50 % power, the screen off after 1 min without a press, and the station off after 3 h without a load. Pecron's product page adds that it is the quiet mode, under 30 dB. Its 900 W is half the US model's 1800 W input (100-120 V, 15 A); a 220-240 V model, with 2200 W, charges at about 1100 W in ECO. |
| Buzzer | `beep_voice_us` (87) | BOOL | true | Beeps. |
| Anti-misoperation | `false_touch_us` (86) | BOOL | true | Guards against accidental button presses. |
| Auto dim | `auto_light_flag_as` (43) | BOOL | true | Dims the screen when idle. |
| AC charging speed | `ac_charging_power_ios` (89) | ENUM | 4 | 0 = 20 %, 1 = 40 %, 2 = 60 %, 3 = 80 %, 4 = 100 % of the AC charging power. |
| Key brightness | `key_light_us` (88) | ENUM | 1 | 0 = off, 1 = 10 %, 2 = 50 %, 3 = 100 %. |
| Device timeout | `device_standy_times_as` (90) | ENUM | 0 | When the station turns itself off: 0 = 30 min, 1 = 2 h, 2 = 6 h, 3 = 24 h, 4 = 7 days. |
| Power statistics display | `screen_power_statistics_mode_us` (85) | ENUM | 3 | Which energy counter the station's screen shows: 0 = PV input, 1 = mains input, 2 = DC output, 3 = AC output, 4 = battery output. |
| High-frequency reporting | `high_frequency_reporting` (100) | ENUM | 0 | 0 = off, 1 = local network, 2 = Wi-Fi (cloud), 3 = both. |

The ENUM values above are the names in the F3000's own TSL, from the cloud's
`productTSL`; the vendored labels are for the E3800, where the AC charging
speed has id 50 instead of 89. On 2026-11-05 the station's own settings
matched the samples read as named: charging speed 100 %, key brightness 10 %,
timeout 30 min, the screen showing AC output. The TSL's names for
`device_status_hm` proved doubtful, so a value not yet seen on the station is
best checked once before the plugin writes it: change the setting in the
Pecron app and read the value back.

## Computed

| Value | From | Description |
|-------|------|-------------|
| Rated capacity | model table: 3072 Wh (51.2 V, 60 Ah) | Not reported by the station. `BATTERY_CAPACITY_WH` in `vendor/pecron_monitor/constants.py`, unless `station-specs.json` gives one (F1000LFP, F2000LFP). |
| Rated output | spec sheet: 3600 W | Continuous inverter output. Not reported by the station. `station-specs.json`, as are the next three, for the 120 V and 230 V versions of each model: see [Grid](#grid). |
| Peak output | spec sheet: 4500 W | Surge the inverter holds for 5 s. |
| AC input limit | spec sheet: 2200 W | Maximum charging power from the AC inlet (220–240 V, 10 A; the 120 V version takes 1800 W). |
| PV input limit | spec sheet: 1600 W | Maximum input on the XT60 port (25–120 V DC, 25 A). |
| Energy stored | charge × capacity | Wh left (sample: about 2550 Wh). |
| Energy to full | (100 − charge) × capacity | Wh missing until full. |
| Battery power | pack V × pack A | W into or out of the pack (sample: about −39 W). The most reliable sign of charging or discharging. |
| State | sign of battery power | Charging, discharging or idle. See [Notes](#notes). |
| Time, in context | `remain_time` or `remain_charging_time` by state | Already in the bridge. Own estimate on a slow drain, see [Notes](#notes). |
| Empty at / full at | now + minutes | Clock time, such as "≈ 14:36". |
| Self-consumption | battery power + input − output | Inverter and station overhead (sample: about 29 W with AC on). Noisy, because the readings are not taken at the same instant. |
| Inverter efficiency | output / (output + self-consumption) | Meaningful only under real load. |
| Net power | input − output | Net power, W. |
| Load | AC output / rated output | How loaded the inverter is, %. |
| AC apparent power | AC output / power factor | VA, once the power factor's scale is confirmed. |
| AC current | AC output / AC voltage | A at the outlets. |
| Packs connected | slots whose status is not 4 | Already in the bridge (`packs`). |
| Total charge with extra packs | sum over packs | Needs the extra packs' capacities from a table. |
| Own runtime estimate | energy stored / battery power | Cross-check for `remain_time`. |
| Energy balance | session and lifetime counters | Totals in and out and net, charged minus delivered: in the STATS block, also per day and week from the bridge's history. |
| Real capacity | amp-hours counted / change in charge | In BATTERY, as ≈ 2917 Wh · 95 %, or how far the current run has got. See [Notes](#notes). |
| Full charges | all-time energy in / capacity | In the STATS block, as ≈ 3.1. Rough: charging losses count as charged. |
| Lifetime losses | (lifetime charged − lifetime delivered) / lifetime charged | In the STATS block's station counters, as ≈ 12 %, once 5 full charges have come in: the charge stored now counts as lost. |
| History and forecast | samples saved on every reading | The CHARGE chart: charge and power in and out over 1 h, 6 h or 24 h from `history.chart` (every reading, or a point a minute or five), time on battery shaded, AC input lost or back marked from `history.ac_events` (`ac_in_connected`: `device_status_hm` 1, input above 0 W, or `ups_status_hm`; lost only after two readings 45 s apart show none), a dashed forecast at the present rate. Today, 7 days and tracked periods in STATS from `history.periods`. See `pecron_bridge/history.py`. |
| Data age, offline | time of the last good poll | Already in the widget. |

### Grid

A model is sold in a 120 V version, for North America, and a 230 V one, and
the AC inlet takes different power on each. The panel passes its GRID setting
(`gridVoltage`) to the bridge as `--grid 110` or `--grid 230`, and the bridge
picks the ratings for it. When a station connects, the panel sets GRID from
the account `region`: 110–120 V for `na`, 220–230 V otherwise. Change it under
the cog for a station bought on another continent than its account. Run by
hand without `--grid`, the bridge goes by the region. The 120 V figures come from the
product pages on pecron.com, the 230 V ones from eu.pecron.com; a value
neither page gives is left empty. The whole table is in
[station specs](station-specs.md).

## Notes

**Small loads read as 0 W, but `remain_time` still counts them.** In the sample,
a load of about 10 W showed as 0 W of output. Yet `remain_time` was 4080 min
(68 h), and 2550 Wh / 68 h ≈ 37.5 W, which matches the pack's V × A of about
39 W. So the station computes runtime from the actual pack drain, which includes
about 29 W of inverter idle draw, not from the output reading.

**State comes from the pack current.** `snapshot()` in `pecron_bridge/readings.py` takes the
state from the sign of the pack current, with a 0.2 A dead band, and falls back
to comparing input with output only when there is no current reading. Comparing
input with output alone reported `idle` under a small load and hid the runtime.

**A slow drain gets the bridge's own estimate.** With every output off, an
F3000LFP at 96 % drew about −0.05 A (≈ 3 W) from the pack, inside the 0.2 A dead
band, yet reported `remain_time` = 6000 min. 2949 Wh over 100 h would be about
30 W, ten times the real drain, so 6000 looks like the station's ceiling. When
the pack drains inside the dead band, or `remain_time` is at 6000, the bridge
reports `discharging` with stored energy / pack drain as `minutes` and sets
`minutes_estimated`. The panel rounds that to its leading unit, such as ~46d, and
says it is an estimate. Drains under 0.5 W stay idle as noise.

**A small drain beside the grid holds steady.** Plugged in at 100 % with no
load, an F3000LFP took about 50 W from the grid and still gave 14–17 W from
the pack (−0.3 A), with `ups_status_hm` set, until it would top the pack up.
With its AC output off the flag went, and the input read 0 W now and then
between readings of about 50 W; `device_status_hm` stayed 1 throughout.
With outside power coming in, AC input (`ac_in_connected`; see Device
status above) or PV, a drain under 50 W (`GRID_HOLD_W`) is reported as
`idle` with no runtime and no estimate, and the history does not count it
as time on battery. A bigger drain beside them, a load past what they give,
stays `discharging` and on battery. PV counts as outside power here but not
as AC input: the chart's AC marks are for the grid alone. The 50 W is a guess from that one
station, above the inverter's own 29–40 W.

**Real capacity is counted, not reported.** The station sends no state of
health, cycle count or full-charge capacity. The bridge (`track_capacity`)
adds up the pack current over time between changes of the charge percent,
so the station's whole-point steps cost nothing. A run ends when the
percent turns back, or when two readings are more than 330 s apart, as when
the computer sleeps. Only changes between 5 and 95 % count: at the cutoff
the station corrects its own count and the percent jumps with no charge
behind it, since an LFP pack's flat voltage leaves it unsure until then. A
new F3000LFP charged 71 → 100 % this way measured 81 % of its rating. A run
of at least 20 points gives capacity = amp-hours / span; one outside
70–110 % of the rating is dropped as a counting error. The panel shows the
median of the last 5, in Wh at the model's nominal voltage (51.2 V for the
F3000LFP), with the share of the rating. The runs live in
`~/.local/state/pecron/capacity.json`. The open run's readings go to
`capacity-run.jsonl` beside it, which becomes `capacity-last-run.jsonl`, with
the outcome, when the run ends.

**Still to confirm on the F3000:**

- what counts as a "session" for the session counters;
- the labels for `device_status_hm` and `host_packet_status`;
- the scale of `ac_output_pf` under a real load: 0–1 by the TSL;
- the ENUM values in [Station settings](#station-settings).
