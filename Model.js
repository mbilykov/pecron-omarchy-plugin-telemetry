// Pure formatting and parsing helpers for Panel.qml.

function parseResult(raw) {
  try {
    var parsed = JSON.parse(raw)
    return parsed && typeof parsed === "object" ? parsed : { ok: false, error: "invalid bridge output" }
  } catch (e) {
    return { ok: false, error: "invalid bridge output" }
  }
}

// A bridge error as a notice: { title, text }. The bridge words its errors
// as one lowercase line, "what; what to do" or "what: why"; the notice puts
// the first part in the title and the rest below it.
var NOTICE_TRANSPORTS = { wifi: "Wi-Fi", bluetooth: "Bluetooth", cloud: "Cloud" }

function capitalize(text) {
  return text ? text.charAt(0).toUpperCase() + text.slice(1) : ""
}

function errorNotice(message) {
  var error = String(message || "Bridge failed")
  // "station unreachable (wifi: why; cloud: why)": a line per connection.
  var unreachable = /^station unreachable(?: \((.*)\))?$/.exec(error)
  if (unreachable) {
    var reasons = unreachable[1] ? unreachable[1].split("; ") : []
    return {
      title: "Station unreachable",
      text: reasons.map(function(reason) {
        var parts = /^(\w+): (.*)$/.exec(reason)
        if (!parts || !NOTICE_TRANSPORTS[parts[1]]) return capitalize(reason)
        // "cloud: cloud unreachable" says the cloud twice.
        var why = parts[2].indexOf(parts[1] + " ") === 0 ? parts[2].slice(parts[1].length + 1) : parts[2]
        return NOTICE_TRANSPORTS[parts[1]] + ": " + why
      }).join("\n")
    }
  }
  if (error === "station unreachable, command not sent")
    return { title: "Station unreachable", text: "The command was not sent." }
  var unconfirmed = /^(.*): sent but not confirmed$/.exec(error)
  if (unconfirmed)
    return { title: "Not confirmed", text: "Sent " + unconfirmed[1] + ", but the station did not confirm it." }
  // The first "; " or ": " outside brackets splits title from detail.
  var depth = 0
  for (var i = 0; i < error.length - 1; i++) {
    var c = error.charAt(i)
    if (c === "(") depth += 1
    else if (c === ")") depth = Math.max(0, depth - 1)
    else if (depth === 0 && (c === ";" || c === ":") && error.charAt(i + 1) === " ")
      return { title: capitalize(error.slice(0, i)), text: capitalize(error.slice(i + 2)) }
  }
  return { title: capitalize(error), text: "" }
}

function hasTelemetry(result) {
  return typeof result.soc === "number"
}

// storeIssue is the bridge's "store" field: why the station's key could not
// be read. That is not the station being offline, so it gets its own state.
var STORE_LABELS = {
  locked: "Keyring locked",
  unavailable: "No keyring",
  missing: "Key missing"
}

// The bar's label while no station is connected, before the sign-in icon. An
// icon alone gets lost among the bar's other icons.
var SIGN_IN_LABEL = "pecron:"

// configured is false while no station is connected: the icon then asks to
// sign in, rather than reading as a station gone offline.
function icon(state, online, storeIssue, configured) {
  if (configured === false) return String.fromCodePoint(0xF0342) // login
  if (storeIssue) return String.fromCodePoint(0xF033E) // lock
  if (!online) return String.fromCodePoint(0xF06A6) // power-plug-off
  if (state === "charging") return String.fromCodePoint(0xF0084) // battery-charging
  return String.fromCodePoint(0xF140B) // lightning-bolt
}

function stateLabel(state, online, storeIssue) {
  if (storeIssue) return STORE_LABELS[storeIssue] || "Keyring error"
  if (!online) return "Offline"
  if (state === "charging") return "Charging"
  if (state === "discharging") return "Discharging"
  return "Idle"
}

function watts(value) {
  return typeof value === "number" ? value + " W" : "—"
}

function unit(value, suffix) {
  return typeof value === "number" ? value + " " + suffix : "—"
}

function duration(minutes) {
  if (typeof minutes !== "number" || minutes <= 0) return "—"
  var days = Math.floor(minutes / 1440)
  var hours = Math.floor((minutes % 1440) / 60)
  var mins = minutes % 60
  if (days > 0) return days + "d " + hours + "h"
  if (hours > 0) return hours + "h " + mins + "m"
  return mins + "m"
}

function age(updatedAt, now) {
  if (!updatedAt) return "No data yet"
  var seconds = Math.max(0, Math.floor((now - updatedAt) / 1000))
  if (seconds < 60) return "Updated " + seconds + "s ago"
  var minutes = Math.floor(seconds / 60)
  if (minutes < 60) return "Updated " + minutes + "m ago"
  return "Updated " + Math.floor(minutes / 60) + "h ago"
}

// The header's short form: "10s ago", "3m ago".
function shortAge(updatedAt, now) {
  if (!updatedAt) return "no data"
  return age(updatedAt, now).replace("Updated ", "")
}

// How the station is reached, from the bridge's "transport" field.
var TRANSPORTS = {
  wifi: { icon: 0xF05A9, label: "Wi-Fi" },         // wifi
  bluetooth: { icon: 0xF00AF, label: "Bluetooth" }, // bluetooth
  cloud: { icon: 0xF015F, label: "the cloud" }      // cloud
}

// The connection choices in settings, as `pecron-bridge transport` takes them.
var TRANSPORT_MODES = [
  { id: "auto", name: "Auto" },
  { id: "wifi", name: "Wi-Fi" },
  { id: "bluetooth", name: "Bluetooth" },
  { id: "cloud", name: "Cloud" }
]

// The choices to offer: Cloud only once signed in to it.
function transportModes(hasCloud) {
  return TRANSPORT_MODES.filter(function(mode) { return mode.id !== "cloud" || hasCloud })
}

// From this many cloud requests a day the panel warns that the limit is near,
// and the bridge reads every CLOUD_SAVING_MINUTES instead: the cloud stops
// answering for an hour once the limit is spent. Matches pecron-bridge.
var CLOUD_WARN_REQUESTS = 1000
var CLOUD_SAVING_MINUTES = 5

function cloudWarning(usage) {
  if (!usage || !usage.near) return ""
  var left = Math.max(0, usage.limit - usage.used)
  return left + " of " + usage.limit + " requests left today, so readings come every "
    + CLOUD_SAVING_MINUTES + " min. Switch to Wi-Fi or Bluetooth to save them."
}

// What to do about a fault, matched on its name from the station's TSL, so
// it also fits other models' names. Overload and temperature follow the
// F3000 manual; the rest is common practice for power stations. First match
// wins, so the specific rules come first.
var FAULT_ADVICE = [
  [/fan/i, "Turn the station off and check nothing blocks the fan. Avoid heavy loads until it runs; contact Pecron support if it returns."],
  [/short circuit/i, "Unplug everything from that output and check the device and its cable before turning it back on. If it returns with nothing plugged in, stop using the station and contact Pecron support."],
  [/low temperature/i, "Move the station somewhere warmer; it works best at about 0–30 °C, and charging stops in the cold."],
  [/overtemperature|over-temperature|overheat/i, "Keep the air vents clear and lower the load or charging until the station cools down."],
  [/mains|charging board input|charge input/i, "Check the input: the grid or generator, or the voltage of the solar panels or car."],
  [/overload|output overcurrent|discharge overcurrent/i, "Disconnect some devices; the alarm clears once the load is back to normal."],
  [/undervoltage/i, "Charge the station. If it will not charge, contact Pecron support."],
  [/overvoltage|overcurrent/i, "Turn the station off and let it rest. If it returns, contact Pecron support."]
]

function faultAdvice(name) {
  for (var i = 0; i < FAULT_ADVICE.length; i++) {
    if (FAULT_ADVICE[i][0].test(name)) return FAULT_ADVICE[i][1]
  }
  return "The station reports this fault."
}

// The station's settings the panel changes, as `pecron-bridge setting` takes
// them: on/off ones, and ones picked from options, by index. The names are
// from the F3000's TSL; see docs/telemetry-fields.md.
var STATION_SETTINGS = [
  { code: "eco_onoff_us", label: "ECO", hint: "quiet half-power charging, screen off in 1 min, off after 3 h idle" },
  { code: "beep_voice_us", label: "Buzzer", hint: "beeps on button presses and alarms" },
  { code: "false_touch_us", label: "Anti-misoperation", hint: "guards the buttons against stray presses" },
  { code: "auto_light_flag_as", label: "Dim screen when idle", hint: "the station's own display" },
  { code: "ac_charging_power_ios", label: "AC charging speed", hint: "of the full charging power",
    options: ["20%", "40%", "60%", "80%", "100%"], short: "charging" },
  { code: "key_light_us", label: "Key brightness", hint: "button backlight",
    options: ["Off", "10%", "50%", "100%"], short: "keys" },
  { code: "device_standy_times_as", label: "Turn off when idle after", hint: "the whole station",
    options: ["30m", "2h", "6h", "24h", "7d"], short: "off after" },
  { code: "screen_power_statistics_mode_us", label: "Screen shows", hint: "which energy counter",
    options: ["PV in", "Grid in", "DC out", "AC out", "Battery"] }
]

// The settings block's line while folded: the ones most worth a glance.
function settingsSummary(value) {
  var parts = []
  var eco = value("eco_onoff_us")
  if (typeof eco === "boolean") parts.push("ECO " + (eco ? "on" : "off"))
  for (var i = 0; i < STATION_SETTINGS.length; i++) {
    var s = STATION_SETTINGS[i]
    var v = value(s.code)
    if (s.short && typeof v === "number" && s.options[v] !== undefined) parts.push(s.short + " " + s.options[v])
  }
  return parts.join(" · ")
}

// The station's own alarms for the banner: { title, text }, or null. A
// fault names what is wrong and what to do; protection mode alone says the
// station has stepped in, usually by cutting an output.
function faultNotice(t) {
  var faults = t.faults || []
  if (faults.length === 1) return { title: faults[0], text: faultAdvice(faults[0]) }
  if (faults.length > 1) return {
    title: faults.length + " station faults",
    text: faults.join(" · ") + ". " + faultAdvice(faults[0])
  }
  if (t.protection === true) return {
    title: "Protection mode",
    text: "The station is protecting itself and may have cut its outputs."
  }
  return null
}

// Cloud requests this computer made today against the account's daily limit,
// while readings come through the cloud: { used, limit, near }, or null.
function cloudUsage(t) {
  if (t.transport !== "cloud") return null
  if (typeof t.cloud_requests !== "number" || typeof t.cloud_limit !== "number") return null
  return { used: t.cloud_requests, limit: t.cloud_limit, near: t.cloud_requests >= CLOUD_WARN_REQUESTS }
}

function transportModeHint(mode, hasBluetooth, hasCloud) {
  if (mode === "wifi") return "Wi-Fi only"
  if (mode === "bluetooth") return "Bluetooth only, within about 10 m"
  if (mode === "cloud") return "The Pecron cloud only, from anywhere; readings a minute or so old"
  var links = ["Wi-Fi first"]
  if (hasBluetooth) links.push("then Bluetooth")
  if (hasCloud) links.push("then the cloud")
  if (links.length > 1) return links.join(", ")
  return "Wi-Fi; Bluetooth is looked for when picked"
}

function transportInfo(transport) {
  return TRANSPORTS[transport] || TRANSPORTS.wifi
}

// Connection mark in the header: the transport of the latest reading, or a
// crossed-out one while offline.
function linkIcon(transport, online) {
  if (!online) return String.fromCodePoint(0xF05AA) // wifi-off
  return String.fromCodePoint(transportInfo(transport).icon)
}

function linkTooltip(transport, online, updatedAt, now, usage) {
  if (!online) return updatedAt ? "Not connected · last reading " + shortAge(updatedAt, now) : "Not connected"
  var text = "Connected via " + transportInfo(transport).label + " · updated " + shortAge(updatedAt, now)
  if (!usage) return text
  return text + "\n" + usage.used + " of " + usage.limit + " cloud requests used today"
    + (usage.near ? ", close to the limit" : "")
}

function acDetail(t) {
  var reading = unit(t.ac_out_v, "V") + " · " + unit(t.ac_out_hz, "Hz")
  return isBypass(t) ? "bypass · " + reading : reading
}

// In UPS mode with the grid present the outlets run straight from the grid,
// so they carry its voltage and frequency, and the station reads no output
// power. The station flags it as ups_status_hm.
function isBypass(t) {
  return t.ups_on === true
}

// Mains standards the widget knows, with the band of normal voltage: the
// nominal ±10 % for 230 V (EN 50160), and 110 V less 10 % up to 127 V for
// North American and Japanese mains.
var GRIDS = [
  { id: "230", name: "220–230 V", low: 207, high: 253 },
  { id: "110", name: "110–120 V", low: 99, high: 127 }
]
var DEFAULT_GRID = "230"

function gridSetting(value) {
  for (var i = 0; i < GRIDS.length; i++) if (GRIDS[i].id === String(value)) return GRIDS[i].id
  return DEFAULT_GRID
}

function gridLimits(gridId) {
  var id = gridSetting(gridId)
  for (var i = 0; i < GRIDS.length; i++) if (GRIDS[i].id === id) return GRIDS[i]
  return GRIDS[0]
}

// "low", "high" or "" for the voltage the grid puts on the outlets in bypass.
function gridFault(t, gridId) {
  if (!isBypass(t) || !isNumber(t.ac_out_v) || t.ac_out_v <= 0) return ""
  var limits = gridLimits(gridId)
  if (t.ac_out_v < limits.low) return "low"
  if (t.ac_out_v > limits.high) return "high"
  return ""
}

function bypassNotice(t, gridId) {
  var fault = gridFault(t, gridId)
  if (fault === "low") return "Low grid voltage: " + t.ac_out_v + " V on the outlets"
  if (fault === "high") return "High grid voltage: " + t.ac_out_v + " V on the outlets"
  return "Outlets run straight from the grid"
}

function isNumber(value) {
  return typeof value === "number" && isFinite(value)
}

// Typographic minus, so negative numbers line up with positive ones.
function signed(value) {
  if (!isNumber(value)) return "—"
  return value < 0 ? "−" + Math.abs(value) : String(value)
}

function storedWh(t) {
  if (!isNumber(t.capacity_wh) || !isNumber(t.soc)) return null
  return Math.round(t.capacity_wh * t.soc / 100)
}

// The pack's capacity as measured in amp-hours, from the bridge's
// measured_capacity: "≈ 2917 Wh · 95 %" once a run is done, else how far
// the current run has got.
function measuredCapacity(m) {
  if (!m) return "—"
  if (isNumber(m.ah)) {
    var amount = isNumber(m.wh) ? "≈ " + m.wh + " Wh" : "≈ " + m.ah + " Ah"
    return isNumber(m.percent) ? amount + " · " + m.percent + " %" : amount
  }
  return "measuring · " + (m.span || 0) + " of " + m.min_span + " %"
}

function usedWh(t) {
  var stored = storedWh(t)
  return stored === null ? null : t.capacity_wh - stored
}

function loadPercent(t) {
  if (!isNumber(t.rated_w) || t.rated_w <= 0 || !isNumber(t.output_w)) return null
  return Math.max(0, Math.min(100, Math.round(t.output_w / t.rated_w * 100)))
}

// Power the station spends on itself: what goes in, minus what comes out at
// the outlets, minus what the pack keeps. The readings are not taken at the
// same instant, so small negatives are noise.
function lossW(t) {
  if (!isNumber(t.battery_w)) return null
  return Math.max(0, (t.input_w || 0) - (t.output_w || 0) - t.battery_w)
}

// The big TIME LEFT figure as number and unit pairs: 2d 19h, 1h 22m, 45m.
// An estimate is rounded to its leading unit and marked: ~25d, ~7h.
function durationParts(minutes, estimated) {
  if (!isNumber(minutes) || minutes <= 0) return []
  if (estimated === true) {
    if (minutes >= 1440) return [{ value: "~" + Math.round(minutes / 1440), unit: "d" }]
    if (minutes >= 60) return [{ value: "~" + Math.round(minutes / 60), unit: "h" }]
    return [{ value: "~" + minutes, unit: "m" }]
  }
  var days = Math.floor(minutes / 1440)
  var hours = Math.floor((minutes % 1440) / 60)
  var mins = minutes % 60
  if (days > 0) return [{ value: days, unit: "d" }, { value: hours, unit: "h" }]
  if (hours > 0) return [{ value: hours, unit: "h" }, { value: mins, unit: "m" }]
  return [{ value: mins, unit: "m" }]
}

function shortDuration(minutes, estimated) {
  return durationParts(minutes, estimated).map(function(p) { return p.value + p.unit }).join("")
}

function clock(minutes, now) {
  if (!isNumber(minutes) || minutes <= 0) return "—"
  var at = new Date(now + minutes * 60000)
  var pad = function(n) { return (n < 10 ? "0" : "") + n }
  var time = pad(at.getHours()) + ":" + pad(at.getMinutes())
  // Past tomorrow a bare time is ambiguous, so name the weekday.
  if (minutes >= 1440) return Qt.locale().dayName(at.getDay(), 1) + " " + time
  return time
}

function timeLabel(state) {
  return state === "charging" ? "Time to full" : "Time left"
}

function etaLabel(t, now) {
  if (t.minutes_estimated === true) return "estimate from pack drain"
  if (t.state === "charging") return "full ≈ " + clock(t.minutes, now)
  if (t.state === "discharging") return "empty ≈ " + clock(t.minutes, now)
  return "holding steady"
}

// Layout B1's balance row: input + battery = output + losses, in W. The
// battery counts what it gives, so it is negative while charging.
function powerBalance(t) {
  return [
    { label: "INPUT", w: t.input_w },
    { label: "+ BATTERY", w: isNumber(t.battery_w) ? -t.battery_w : null },
    { label: "= OUTPUT", w: t.output_w },
    { label: "+ LOSSES", w: lossW(t) }
  ]
}

function batteryFlow(t) {
  if (!isNumber(t.battery_w)) return "—"
  if (t.battery_w < 0) return signed(t.battery_w) + " W from battery"
  if (t.battery_w > 0) return "+" + t.battery_w + " W into battery"
  return "0 W battery"
}

var LAYOUTS = [
  { id: "a", name: "Classic", hint: "A · columns" },
  { id: "a2", name: "Battery first", hint: "A2 · boxed" },
  { id: "flow", name: "Flow", hint: "B1 · diagram" },
  { id: "rings", name: "Rings", hint: "C · gauges" },
  { id: "trend", name: "Trend", hint: "D · history" },
  { id: "term", name: "Terminal", hint: "E · dense" }
]

var BAR_ITEMS = [
  { id: "soc", label: "Battery charge", hint: "percent" },
  { id: "time", label: "Time to full / empty", hint: "to full while charging, else to empty" },
  { id: "power", label: "Input / output power", hint: "what flows in or out now" },
  { id: "energy", label: "Remaining energy", hint: "stored in battery" },
  { id: "runtime", label: "Runtime at current load", hint: "even while on grid" }
]

var DEFAULT_LAYOUT = "a2"
var DEFAULT_BAR_ITEMS = ["soc", "time"]

function layoutSetting(value) {
  for (var i = 0; i < LAYOUTS.length; i++) if (LAYOUTS[i].id === value) return value
  return DEFAULT_LAYOUT
}

function unitSetting(value) {
  return value === "kW" ? "kW" : "W"
}

// The bar items, as the ids shell.json keeps, in the order they were added:
// each one ticked goes to the right of the others. A value that isn't a list
// falls back to the default, but an empty list is a real choice: the bar
// shows only the icon. A list read back from shell.json arrives as a Qt
// sequence, which Array.isArray rejects, so any array-like value counts, and
// it is copied into a plain array. Unknown and repeated ids are dropped.
function barOrder(value) {
  return knownIds(value, BAR_ITEMS, DEFAULT_BAR_ITEMS)
}

// A saved list of ids, keeping only those in items, each once and in order;
// fallback when the saved value is not a list.
function knownIds(value, items, fallback) {
  var listLike = value !== null && typeof value === "object" && typeof value.length === "number"
  var ids = listLike ? value : fallback
  var known = items.map(function(item) { return item.id })
  var order = []
  for (var i = 0; i < ids.length; i++) {
    var id = String(ids[i])
    if (known.indexOf(id) >= 0 && order.indexOf(id) < 0) order.push(id)
  }
  return order
}

// Blocks of the readings page that the settings can hide. The rest always
// show. Saved as the hidden ones, so a block added later starts shown.
var PANEL_BLOCKS = [
  { id: "stats", label: "Stats", hint: "energy in and out, all time and this session" },
  { id: "station_settings", label: "Station settings", hint: "ECO, charging speed, buzzer, screen and auto-off" }
]

function hiddenBlocks(value) {
  return knownIds(value, PANEL_BLOCKS, [])
}

// The list after ticking or unticking one item: a new one goes last.
function toggledIds(order, id) {
  var next = order.filter(function(other) { return other !== id })
  if (next.length === order.length) next.push(id)
  return next
}

function power(w, unitName) {
  if (!isNumber(w)) return "—"
  return unitName === "kW" ? (w / 1000).toFixed(2) + "kW" : w + "W"
}

function energy(wh, unitName) {
  if (!isNumber(wh)) return "—"
  return unitName === "kW" ? (wh / 1000).toFixed(2) + "kWh" : wh + "Wh"
}

// An energy counter from the station: Wh below 1 kWh, else kWh to the
// station's own 10 Wh step.
function energyAmount(wh) {
  if (!isNumber(wh)) return "—"
  return wh < 1000 ? wh + " Wh" : (wh / 1000).toFixed(2) + " kWh"
}

// Rows of the stats block, as the bridge's energy counters name them.
var ENERGY_FLOWS = [
  { id: "ac_in", label: "AC in" },
  { id: "pv_in", label: "PV in" },
  { id: "ac_out", label: "AC out" },
  { id: "dc_out", label: "DC out" }
]

// Charged and delivered in one period of the counters, Wh, or null.
function energyIn(counters) {
  if (!counters || !isNumber(counters.ac_in) && !isNumber(counters.pv_in)) return null
  return (counters.ac_in || 0) + (counters.pv_in || 0)
}

function energyOut(counters) {
  if (!counters || !isNumber(counters.ac_out) && !isNumber(counters.dc_out)) return null
  return (counters.ac_out || 0) + (counters.dc_out || 0)
}

// Full charges' worth of energy taken in: rough, as charging losses count.
function chargeCycles(counters, capacityWh) {
  var charged = energyIn(counters)
  if (charged === null || !isNumber(capacityWh) || capacityWh <= 0) return "—"
  return "≈ " + (charged / capacityWh).toFixed(1)
}

// The folded stats line: all-time totals.
function statsSummary(energy) {
  var total = energy ? energy.total : null
  if (energyIn(total) === null && energyOut(total) === null) return "Shown once the station has been read"
  return "In " + energyAmount(energyIn(total)) + " · out " + energyAmount(energyOut(total)) + ", all time"
}

// Minutes the stored energy lasts at the present output, ignoring any input.
function runtimeAtLoad(t) {
  var stored = storedWh(t)
  if (stored === null || !isNumber(t.output_w) || t.output_w <= 0) return null
  return Math.round(stored / t.output_w * 60)
}

// One bar value as { icon, text }: each value has its own icon in front, so
// the values need no separators between them (design Bar1).
function barPart(id, t, unitName) {
  var glyph = String.fromCodePoint
  if (id === "soc") return { icon: glyph(0xF140B), text: isNumber(t.soc) ? t.soc + "%" : "—" } // lightning-bolt
  if (id === "time") {
    // A battery with an arrow: up to full while charging, down to empty.
    var charging = t.state === "charging"
    return {
      icon: glyph(charging ? 0xF17E1 : 0xF17DF), // battery-arrow-up/down-outline
      text: shortDuration(t.minutes, t.minutes_estimated) || "—"
    }
  }
  if (id === "power") {
    // Up while power comes in, down going out, as in the state line.
    var incoming = t.input_w > 0 && t.input_w >= (t.output_w || 0)
    return {
      icon: glyph(incoming ? 0xF005D : 0xF0045), // arrow-up/down
      text: power(incoming ? t.input_w : t.output_w, unitName)
    }
  }
  // A car battery rather than a cell, so it doesn't read as the laptop's own.
  if (id === "energy") return { icon: glyph(0xF010C), text: energy(storedWh(t), unitName) }
  if (id === "runtime") {
    var minutes = runtimeAtLoad(t)
    return { icon: glyph(0xF051B), text: minutes === null ? "—" : "~" + shortDuration(minutes) } // timer-outline
  }
  return { icon: "", text: "" }
}

// A bar value as one string, for the samples in settings.
function barSample(id, t, unitName) {
  var part = barPart(id, t, unitName)
  return part.icon ? part.icon + " " + part.text : part.text
}

// The bar's values, in the order they were added. Empty when none is
// chosen, so the caller can fall back to the icon.
function barParts(t, order, unitName) {
  return order.map(function(id) { return barPart(id, t, unitName) })
}

function stateArrow(state, online) {
  if (!online) return ""
  if (state === "charging") return "↑ "
  if (state === "discharging") return "↓ "
  return ""
}

// Cloud regions for sign-in, as pecron-monitor names them. Its own default is
// North America.
var REGIONS = [
  { value: "na", label: "North America" },
  { value: "eu", label: "Europe" },
  { value: "cn", label: "China" }
]
var DEFAULT_REGION = "na"

// The setup step after a list of stations comes back: straight to the IP
// with one, a choice with several, the Device Key form with none.
function stepForDevices(devices) {
  var count = devices ? devices.length : 0
  if (count === 1) return "ip"
  if (count > 1) return "devices"
  return "key"
}

function setupBusyText(step) {
  if (step === "login") return "Signing in…"
  if (step === "find") return "Looking the Device Key up…"
  if (step === "connect") return "Fetching the key and reaching the station…"
  if (step === "search") return "Fetching the key and looking for the station on your network…"
  return "Working…"
}
