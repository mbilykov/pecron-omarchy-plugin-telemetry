// Pure formatting and parsing helpers for Panel.qml.
//
// Every function that returns text takes S first: the panel's Strings
// (components/Strings.qml). S.t(key, ...) gives a string from i18n/ in the
// user's language, S.num(value) writes a number in it. Keys and English
// text live in i18n/en.json.

function parseResult(raw) {
  try {
    var parsed = JSON.parse(raw)
    return parsed && typeof parsed === "object" ? parsed : { ok: false, error: "invalid bridge output" }
  } catch (e) {
    return { ok: false, error: "invalid bridge output" }
  }
}

// A list's items with some fields put in the user's language, from keys
// "<prefix>.<id>.<field>". A field whose catalog value holds "|" becomes a
// list: "Off|10%|50%|100%".
function translated(S, items, prefix, fields) {
  return items.map(function(item) {
    var copy = {}
    for (var key in item) copy[key] = item[key]
    for (var i = 0; i < fields.length; i++) {
      var text = S.t(prefix + "." + (item.id || item.code || item.value) + "." + fields[i])
      copy[fields[i]] = fields[i] === "options" ? text.split("|") : text
    }
    return copy
  })
}

// A bridge error as a notice: { title, text }. The bridge words its errors
// in English as one lowercase line, "what; what to do" or "what: why"; the
// notice puts the first part in the title and the rest below it. The ones
// the panel knows get their own words; the rest stay in English.
function noticeTransport(S, id) {
  if (id === "wifi") return "Wi-Fi"
  if (id === "bluetooth") return "Bluetooth"
  if (id === "cloud") return S.t("transport.cloud.name")
  return ""
}

function capitalize(text) {
  return text ? text.charAt(0).toUpperCase() + text.slice(1) : ""
}

// A poll that found no station: "station unreachable (wifi: why; cloud:
// why)". The station is off or out of reach, which the offline state already
// says, so it is no failure to act on: the panel shows no banner for it, and
// the reasons go in the connection's tooltip. A command that could not reach
// the station says so differently and keeps its banner.
function isUnreachable(message) {
  return /^station unreachable(?: \(.*\))?$/.test(String(message || ""))
}

// The reasons of an unreachable poll, a line per connection.
function unreachableReasons(S, message) {
  var unreachable = /^station unreachable(?: \((.*)\))?$/.exec(String(message || ""))
  if (!unreachable || !unreachable[1]) return ""
  return unreachable[1].split("; ").map(function(reason) {
    var parts = /^(\w+): (.*)$/.exec(reason)
    if (!parts || !noticeTransport(S, parts[1])) return capitalize(reason)
    // "cloud: cloud unreachable" says the cloud twice.
    var why = parts[2].indexOf(parts[1] + " ") === 0 ? parts[2].slice(parts[1].length + 1) : parts[2]
    return noticeTransport(S, parts[1]) + ": " + why
  }).join("\n")
}

function errorNotice(S, message) {
  var error = String(message || "")
  if (error === "") return { title: S.t("notice.bridgeFailed"), text: "" }
  if (isUnreachable(error))
    return { title: S.t("notice.unreachable"), text: unreachableReasons(S, error) }
  if (error === "station unreachable, command not sent")
    return { title: S.t("notice.unreachable"), text: S.t("notice.notSent") }
  var unconfirmed = /^(.*): sent but not confirmed$/.exec(error)
  if (unconfirmed)
    return { title: S.t("notice.notConfirmed"), text: S.t("notice.notConfirmedText", unconfirmed[1]) }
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
// be read: "locked", "unavailable" or "missing". That is not the station
// being offline, so it gets its own state, state.store.<issue>.
var STORE_ISSUES = ["locked", "unavailable", "missing"]

// The bar's label while no station is connected, before the sign-in icon. An
// icon alone gets lost among the bar's other icons. A brand, so not translated.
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

function stateLabel(S, state, online, storeIssue) {
  if (storeIssue) return S.t(STORE_ISSUES.indexOf(storeIssue) >= 0 ? "state.store." + storeIssue : "state.store.error")
  if (!online) return S.t("state.offline")
  if (state === "charging") return S.t("state.charging")
  if (state === "discharging") return S.t("state.discharging")
  return S.t("state.idle")
}

// Electrical units as the language writes them: Вт and кВт·год in
// Ukrainian. Others, such as % and °C, stay as they are.
var UNITS = ["W", "kW", "Wh", "kWh", "V", "A", "Ah", "Hz"]

function unitLabel(S, name) {
  return UNITS.indexOf(name) >= 0 ? S.t("unit." + name) : name
}

function watts(S, value) {
  return typeof value === "number" ? S.num(value) + " " + unitLabel(S, "W") : "—"
}

function unit(S, value, suffix) {
  return typeof value === "number" ? S.num(value) + " " + unitLabel(S, suffix) : "—"
}

// Temperatures come from the station in °C; the panel shows them in its
// Temperature setting, "C" or "F". The setting starts from the account
// region: °F in North America, °C elsewhere and when the region is unknown.
var TEMPERATURE_UNITS = ["C", "F"]

function temperatureSetting(value) {
  return value === "F" ? "F" : "C"
}

function regionTemperature(region) {
  return region === "na" ? "F" : "C"
}

function temperatureLabel(unitId) {
  return temperatureSetting(unitId) === "F" ? "°F" : "°C"
}

// Whole degrees in °F, as the station gives them in °C.
function degrees(celsius, unitId) {
  return temperatureSetting(unitId) === "F" ? Math.round(celsius * 9 / 5 + 32) : celsius
}

function temperature(S, celsius, unitId) {
  if (typeof celsius !== "number") return "—"
  return S.num(degrees(celsius, unitId)) + " " + temperatureLabel(unitId)
}

// Temperatures some models give besides the pack's, as the bridge's
// `temperatures` names them, in this order.
var TEMPERATURES = [
  { id: "inverter" },
  { id: "battery" },
  { id: "charger" }
]

// Those the reading has: [{ id, label, value }]; none for most models.
function temperatureRows(S, t, unitId) {
  var sent = (t && t.temperatures) || {}
  return translated(S, TEMPERATURES, "temps", ["label"])
    .filter(function(row) { return typeof sent[row.id] === "number" })
    .map(function(row) { row.value = temperature(S, sent[row.id], unitId); return row })
}

// "10s ago", "3m ago": the header's short form.
function shortAge(S, updatedAt, now) {
  if (!updatedAt) return S.t("age.none")
  var seconds = Math.max(0, Math.floor((now - updatedAt) / 1000))
  if (seconds < 60) return S.t("age.seconds", seconds)
  var minutes = Math.floor(seconds / 60)
  if (minutes < 60) return S.t("age.minutes", minutes)
  return S.t("age.hours", Math.floor(minutes / 60))
}

// How the station is reached, from the bridge's "transport" field. The
// tooltip names it through link.via.<id>.
var TRANSPORTS = {
  wifi: { icon: 0xF05A9 },      // wifi
  bluetooth: { icon: 0xF00AF }, // bluetooth
  cloud: { icon: 0xF015F }      // cloud
}

// The connection choices in settings, as `pecron-bridge transport` takes them.
var TRANSPORT_MODES = [
  { id: "auto" },
  { id: "wifi" },
  { id: "bluetooth" },
  { id: "cloud" }
]

// The choices to offer: Cloud only once signed in to it.
function transportModes(S, hasCloud) {
  return translated(S, TRANSPORT_MODES.filter(function(mode) { return mode.id !== "cloud" || hasCloud }),
    "transport", ["name"])
}

// From this many cloud requests a day the panel warns that the limit is near,
// and the bridge reads every CLOUD_SAVING_MINUTES instead: the cloud stops
// answering for an hour once the limit is spent. Matches pecron-bridge.
var CLOUD_WARN_REQUESTS = 1000
var CLOUD_SAVING_MINUTES = 5

function cloudWarning(S, usage) {
  if (!usage || !usage.near) return ""
  var left = Math.max(0, usage.limit - usage.used)
  return S.t("cloud.warning", left, usage.limit, CLOUD_SAVING_MINUTES)
}

// What to do about a fault, matched on its name from the station's TSL, so
// it also fits other models' names. Overload and temperature follow the
// F3000 manual; the rest is common practice for power stations. First match
// wins, so the specific rules come first. The advice is fault.advice.<id>;
// the fault's own name comes from the station, in English.
var FAULT_ADVICE = [
  [/fan/i, "fan"],
  [/short circuit/i, "short"],
  [/low temperature/i, "cold"],
  [/overtemperature|over-temperature|overheat/i, "hot"],
  [/mains|charging board input|charge input/i, "input"],
  [/overload|output overcurrent|discharge overcurrent/i, "overload"],
  [/undervoltage/i, "undervoltage"],
  [/overvoltage|overcurrent/i, "overvoltage"]
]

// The cold advice names the range the station works best in, 0–30 °C.
function faultAdvice(S, name, unitId) {
  for (var i = 0; i < FAULT_ADVICE.length; i++) {
    if (!FAULT_ADVICE[i][0].test(name)) continue
    var id = FAULT_ADVICE[i][1]
    if (id !== "cold") return S.t("fault.advice." + id)
    return S.t("fault.advice.cold", S.num(degrees(0, unitId)) + "–" + temperature(S, 30, unitId))
  }
  return S.t("fault.advice.other")
}

// The station's settings the panel changes, as the bridge lists them in
// setting_specs: { code, group, type, desc } and, for an ENUM, its values and
// their names from the station's TSL, which differ between models. The
// panel orders and names them by group: setting.<group>.label, .hint and,
// for the folded line, .short in i18n/. A group with no label keeps the
// TSL's own name. See docs/telemetry-fields.md.
var SETTING_ORDER = [
  "eco", "buzzer", "touchLock", "autoDim", "screenBrightness", "keyBrightness",
  "batteryIndicator", "led", "screenOff", "screenStats",
  "standby", "noOutputOff", "acStandby", "dcStandby",
  "acChargingSpeed", "acMemory", "dcMemory", "outputMemory"
]
var SETTING_SHORT = { acChargingSpeed: true, keyBrightness: true, standby: true }

// TSL option names the panel translates, as setting.option.<key>; some
// models name them only in Chinese.
var SETTING_OPTIONS = {
  "never": "never", "永不": "never",
  "off": "off", "not bright": "off",
  "sos": "sos",
  "dim light": "dim", "slightly bright": "dim",
  "highlight": "bright",
  "pv input energy": "pvIn", "pv输入电量": "pvIn",
  "mains input energy": "gridIn", "市电输入电量": "gridIn",
  "dc output energy": "dcOut", "dc输出电量": "dcOut",
  "ac output energy": "acOut", "ac输出电量": "acOut",
  "battery output energy": "batteryOut", "电池使用电量": "batteryOut",
  "output energy": "out"
}
var SETTING_DURATION = /^(\d+)\s*(s|secs?|seconds?|m|mins?|minutes?|h|hours?|d|days?)$/i

// An option's name as shown: a duration in the language's units, a known
// name translated, a percentage or any other name as the TSL has it.
function settingOption(S, name) {
  var text = String(name).trim()
  var duration = SETTING_DURATION.exec(text)
  if (duration) {
    var unit = duration[2].charAt(0).toLowerCase()
    if (unit === "s") return S.t("setting.duration.s", duration[1])
    if (unit === "m") return S.t("setting.duration.min", duration[1])
    if (unit === "h") return S.t("setting.duration.h", duration[1])
    return S.t("setting.duration.d", duration[1])
  }
  var key = SETTING_OPTIONS[text.toLowerCase()]
  if (key) return S.t("setting.option." + key)
  return /^\d+\s*%$/.test(text) ? text.replace(/\s+/g, "") : text
}

function stationSettings(S, specs) {
  if (!Array.isArray(specs)) return []
  var rank = function(spec) {
    var i = SETTING_ORDER.indexOf(spec.group)
    return i < 0 ? SETTING_ORDER.length : i
  }
  var sorted = specs.slice().sort(function(a, b) { return rank(a) - rank(b) })
  return sorted.map(function(spec) {
    var label = S.entry("setting." + spec.group + ".label")
    var s = {
      code: spec.code,
      group: spec.group,
      label: label || spec.desc || spec.code,
      hint: label ? (S.entry("setting." + spec.group + ".hint") || "") : ""
    }
    if (spec.type === "ENUM" && Array.isArray(spec.values)) {
      s.values = spec.values
      s.options = spec.values.map(function(value, i) {
        var names = spec.names || []
        return settingOption(S, names[i] !== undefined ? names[i] : value)
      })
    }
    if (SETTING_SHORT[spec.group] && s.options) s.short = S.entry("setting." + spec.group + ".short") || ""
    return s
  })
}

// The name of the option a setting is on, or undefined.
function settingOptionName(setting, value) {
  if (!setting.values) return undefined
  var i = setting.values.indexOf(value)
  return i < 0 ? undefined : setting.options[i]
}

// The settings block's line while folded: the ones most worth a glance.
function settingsSummary(S, value, specs) {
  var parts = []
  var settings = stationSettings(S, specs)
  for (var i = 0; i < settings.length; i++) {
    var s = settings[i]
    var v = value(s.code)
    if (s.group === "eco" && typeof v === "boolean") {
      parts.push(S.t(v ? "setting.summary.ecoOn" : "setting.summary.ecoOff"))
      continue
    }
    var name = s.short ? settingOptionName(s, v) : undefined
    if (name !== undefined) parts.push(s.short + " " + name)
  }
  return parts.join(" · ")
}

// The station's own alarms for the banner: { title, text }, or null. A
// fault names what is wrong and what to do; protection mode alone says the
// station has stepped in, usually by cutting an output.
function faultNotice(S, t, unitId) {
  var faults = t.faults || []
  if (faults.length === 1) return { title: faults[0], text: faultAdvice(S, faults[0], unitId) }
  if (faults.length > 1) return {
    title: S.tn("fault.count", faults.length),
    text: faults.join(" · ") + ". " + faultAdvice(S, faults[0], unitId)
  }
  if (t.protection === true) return {
    title: S.t("fault.protection"),
    text: S.t("fault.protectionText")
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

// Each combination of links has a whole sentence, as languages order the
// parts differently.
function transportModeHint(S, mode, hasBluetooth, hasCloud) {
  if (mode === "wifi" || mode === "bluetooth" || mode === "cloud") return S.t("transport." + mode + ".hint")
  if (hasBluetooth && hasCloud) return S.t("transport.auto.hintAll")
  if (hasBluetooth) return S.t("transport.auto.hintBluetooth")
  if (hasCloud) return S.t("transport.auto.hintCloud")
  return S.t("transport.auto.hint")
}

function transportId(transport) {
  return TRANSPORTS[transport] ? transport : "wifi"
}

// Connection mark in the header: the transport of the latest reading, or a
// crossed-out one while offline.
function linkIcon(transport, online) {
  if (!online) return String.fromCodePoint(0xF05AA) // wifi-off
  return String.fromCodePoint(TRANSPORTS[transportId(transport)].icon)
}

// error is the last poll's: why the station could not be reached, if so.
function linkTooltip(S, transport, online, updatedAt, now, usage, error) {
  var lines = [!online
    ? (updatedAt ? S.t("link.lastReading", shortAge(S, updatedAt, now)) : S.t("link.notConnected"))
    : S.t("link.via." + transportId(transport), shortAge(S, updatedAt, now))]
  var reasons = unreachableReasons(S, error)
  if (reasons) lines.push(reasons)
  if (online && usage)
    lines.push(S.t(usage.near ? "link.cloudUsageNear" : "link.cloudUsage", usage.used, usage.limit))
  return lines.join("\n")
}

function acDetail(S, t) {
  return unit(S, t.ac_out_v, "V") + " · " + unit(S, t.ac_out_hz, "Hz")
}

// In UPS mode with the grid present the outlets run straight from the grid,
// so they carry its voltage and frequency, and the station reads no output
// power. The station flags it as ups_status_hm.
function isBypass(t) {
  return t.ups_on === true
}

// Mains standards the widget knows, with the band of normal voltage: the
// nominal ±10 % for 230 V (EN 50160), and 110 V less 10 % up to 127 V for
// North American and Japanese mains. gridName() adds the unit.
var GRIDS = [
  { id: "230", range: "220–230", low: 207, high: 253 },
  { id: "110", range: "110–120", low: 99, high: 127 }
]

function gridName(S, grid) {
  return grid.range + " " + unitLabel(S, "V")
}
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

function bypassNotice(S, t, gridId) {
  var fault = gridFault(t, gridId)
  if (fault === "low") return S.t("output.gridLow", S.num(t.ac_out_v))
  if (fault === "high") return S.t("output.gridHigh", S.num(t.ac_out_v))
  return S.t("output.bypassNotice")
}

function isNumber(value) {
  return typeof value === "number" && isFinite(value)
}

// Typographic minus, so negative numbers line up with positive ones.
function signed(S, value) {
  if (!isNumber(value)) return "—"
  return value < 0 ? "−" + S.num(Math.abs(value)) : S.num(value)
}

function storedWh(t) {
  if (!isNumber(t.capacity_wh) || !isNumber(t.soc)) return null
  return Math.round(t.capacity_wh * t.soc / 100)
}

// A measured capacity: "≈ 2917 Wh · 95 %", the percent of the rated one.
function capacityFigure(S, m) {
  var amount = isNumber(m.wh) ? "≈ " + unit(S, m.wh, "Wh") : "≈ " + unit(S, m.ah, "Ah")
  return isNumber(m.percent) ? amount + " · " + S.num(m.percent) + " %" : amount
}

// The pack's capacity as measured in amp-hours, from the bridge's
// measured_capacity: the median of the latest runs once one is done, else
// how far the first run has got.
function measuredCapacity(S, m) {
  if (!m) return "—"
  if (isNumber(m.ah)) return capacityFigure(S, m)
  return S.t("battery.measuring", S.num(m.span || 0), S.num(m.min_span))
}

// The latest run on its own, beside the median.
function lastMeasured(S, m) {
  return m && m.last && isNumber(m.last.ah) ? capacityFigure(S, m.last) : "—"
}

// The run being counted now, once an earlier one gave a figure.
function measuringProgress(S, m) {
  if (!m) return "—"
  if (!m.open) return S.t("battery.measureWaiting")
  // Past the minimum the run goes on until the charge turns: a longer run
  // only makes the figure more exact.
  if ((m.span || 0) >= m.min_span) return S.t("battery.progressEnough", S.num(m.span))
  return S.t("battery.progress", S.num(m.span || 0), S.num(m.min_span))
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
function durationParts(S, minutes, estimated) {
  if (!isNumber(minutes) || minutes <= 0) return []
  var d = S.t("duration.days"), h = S.t("duration.hours"), m = S.t("duration.minutes")
  if (estimated === true) {
    if (minutes >= 1440) return [{ value: "~" + Math.round(minutes / 1440), unit: d }]
    if (minutes >= 60) return [{ value: "~" + Math.round(minutes / 60), unit: h }]
    return [{ value: "~" + minutes, unit: m }]
  }
  var days = Math.floor(minutes / 1440)
  var hours = Math.floor((minutes % 1440) / 60)
  var mins = minutes % 60
  if (days > 0) return [{ value: days, unit: d }, { value: hours, unit: h }]
  if (hours > 0) return [{ value: hours, unit: h }, { value: mins, unit: m }]
  return [{ value: mins, unit: m }]
}

// "1h22m" in English; duration.pair puts a space between the two parts in
// languages whose units are longer than a letter. A catalog value cannot be
// empty, as Translations takes "" for a missing string.
function shortDuration(S, minutes, estimated) {
  var parts = durationParts(S, minutes, estimated).map(function(p) { return p.value + p.unit })
  return parts.length === 2 ? S.t("duration.pair", parts[0], parts[1]) : parts.join("")
}

function clock(S, minutes, now) {
  if (!isNumber(minutes) || minutes <= 0) return "—"
  var at = new Date(now + minutes * 60000)
  var pad = function(n) { return (n < 10 ? "0" : "") + n }
  var time = pad(at.getHours()) + ":" + pad(at.getMinutes())
  // Past tomorrow a bare time is ambiguous, so name the weekday.
  if (minutes >= 1440) return Qt.locale(S.locale).dayName(at.getDay(), 1) + " " + time
  return time
}

function timeLabel(S, state) {
  return S.t(state === "charging" ? "time.toFull" : "time.left")
}

function etaLabel(S, t, now) {
  if (t.minutes_estimated === true) return S.t("time.estimate")
  if (t.state === "charging") return S.t("time.fullAt", clock(S, t.minutes, now))
  if (t.state === "discharging") return S.t("time.emptyAt", clock(S, t.minutes, now))
  return S.t("time.steady")
}

// Layout B1's balance row: input + battery = output + losses, in W. The
// battery counts what it gives, so it is negative while charging.
function powerBalance(S, t) {
  return [
    { label: S.t("balance.input"), w: t.input_w },
    { label: S.t("balance.battery"), w: isNumber(t.battery_w) ? -t.battery_w : null },
    { label: S.t("balance.output"), w: t.output_w },
    { label: S.t("balance.losses"), w: lossW(t) }
  ]
}

function batteryFlow(S, t) {
  if (!isNumber(t.battery_w)) return "—"
  if (t.battery_w < 0) return S.t("battery.fromBattery", signed(S, t.battery_w))
  if (t.battery_w > 0) return S.t("battery.intoBattery", S.num(t.battery_w))
  return S.t("battery.still")
}

// The panel layouts there are. A saved one not listed, such as an id from
// before a layout was dropped, falls back to DEFAULT_LAYOUT. Names and
// hints are layout.<id>.name and .hint.
var LAYOUTS = [
  { id: "a2" },
  { id: "flow" }
]

function layouts(S) {
  return translated(S, LAYOUTS, "layout", ["name", "hint"])
}

var BAR_ITEMS = [
  { id: "soc" },
  { id: "time" },
  { id: "power" },
  { id: "energy" },
  { id: "runtime" }
]

function barItems(S) {
  return translated(S, BAR_ITEMS, "bar", ["label", "hint"])
}

// The widget's language setting: "system", which follows Setup > Language,
// or the code of a catalog in i18n/, as Omarchy names its languages (uk,
// pt-BR). Any catalog found there counts, so one dropped in shows up.
var DEFAULT_LANGUAGE = "system"

function languageSetting(value) {
  var code = String(value || "")
  return /^[a-z]{2,3}(-[A-Za-z]{2})?$/.test(code) ? code : DEFAULT_LANGUAGE
}

// The catalog to show for a setting, given the codes with one: the language
// picked, or the system's, or its base language (pt-BR to pt), else English.
function shownLanguage(setting, systemLanguage, available) {
  var code = setting === "system" ? String(systemLanguage || "en") : setting
  if (available.indexOf(code) >= 0) return code
  var base = code.split("-")[0]
  return available.indexOf(base) >= 0 ? base : "en"
}

var DEFAULT_LAYOUT = "a2"
var DEFAULT_BAR_ITEMS = ["soc", "time"]

// Charge, in percent, at or below which the bar's icons and values turn the
// theme's yellow, then red. Each colour has its own switch and level in the
// settings, set in steps of CHARGE_STEP.
var DEFAULT_LOW_CHARGE = 20
var DEFAULT_CRITICAL_CHARGE = 10
var CHARGE_STEP = 5

// A charge level setting: a whole percent from one step to one step short
// of full, else fallback.
function chargeSetting(value, fallback) {
  var n = Math.round(Number(value))
  return isFinite(n) && n >= CHARGE_STEP && n <= 100 - CHARGE_STEP ? n : fallback
}

// level moved a step up (+1) or down (-1), onto the steps and within range.
function steppedCharge(level, direction) {
  var next = (Math.round(level / CHARGE_STEP) + direction) * CHARGE_STEP
  return Math.max(CHARGE_STEP, Math.min(100 - CHARGE_STEP, next))
}

// The bar's colour for a reading: "charging" while the station charges and
// chargingColor is on, else "critical" or "low" by its charge, given the
// levels of the two colours, 0 for one switched off. Red wins where both
// apply, and a charging station is never low: its charge is on the way up.
// An offline station's reading is stale, so it gives "".
function chargeLevel(t, online, low, critical, chargingColor) {
  if (!online || !t) return ""
  if (t.state === "charging") return chargingColor ? "charging" : ""
  if (!isNumber(t.soc)) return ""
  if (critical > 0 && t.soc <= critical) return "critical"
  if (low > 0 && t.soc <= low) return "low"
  return ""
}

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
  { id: "chart" },
  { id: "stats" },
  { id: "station_settings" }
]

function panelBlocks(S) {
  return translated(S, PANEL_BLOCKS, "block", ["label", "hint"])
}

function hiddenBlocks(value) {
  return knownIds(value, PANEL_BLOCKS, [])
}

// The blocks left open, kept across restarts: a block opens or folds as it
// was last left. The chart starts open, the others folded.
var DEFAULT_OPEN_BLOCKS = ["chart"]

function openBlocks(value) {
  return knownIds(value, PANEL_BLOCKS, DEFAULT_OPEN_BLOCKS)
}

// The list after a block opened or folded.
function blocksWith(order, id, open) {
  var next = order.filter(function(other) { return other !== id })
  if (open) next.push(id)
  return next
}

// The list after ticking or unticking one item: a new one goes last.
function toggledIds(order, id) {
  var next = order.filter(function(other) { return other !== id })
  if (next.length === order.length) next.push(id)
  return next
}

function power(S, w, unitName) {
  if (!isNumber(w)) return "—"
  return unitName === "kW" ? S.num(w / 1000, 2) + unitLabel(S, "kW") : S.num(w) + unitLabel(S, "W")
}

function energy(S, wh, unitName) {
  if (!isNumber(wh)) return "—"
  return unitName === "kW" ? S.num(wh / 1000, 2) + unitLabel(S, "kWh") : S.num(wh) + unitLabel(S, "Wh")
}

// An energy counter from the station: Wh below 1 kWh, else kWh to the
// station's own 10 Wh step.
function energyAmount(S, wh) {
  if (!isNumber(wh)) return "—"
  return wh < 1000 ? unit(S, wh, "Wh") : S.num(wh / 1000, 2) + " " + unitLabel(S, "kWh")
}

// Rows of the stats block, as the bridge's energy counters name them.
var ENERGY_FLOWS = [
  { id: "ac_in" },
  { id: "pv_in" },
  { id: "ac_out" },
  { id: "dc_out" }
]

function energyFlows(S) {
  return translated(S, ENERGY_FLOWS, "stats", ["label"])
}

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
function chargeCycles(S, counters, capacityWh) {
  var charged = energyIn(counters)
  if (charged === null || !isNumber(capacityWh) || capacityWh <= 0) return "—"
  return "≈ " + S.num(charged / capacityWh, 1)
}

// Charged minus delivered, Wh, or null.
function energyNet(counters) {
  var charged = energyIn(counters), delivered = energyOut(counters)
  if (charged === null || delivered === null) return null
  return charged - delivered
}

function energySigned(S, wh) {
  if (!isNumber(wh)) return "—"
  return (wh < 0 ? "−" : wh > 0 ? "+" : "") + energyAmount(S, Math.abs(wh))
}

// What the pack and inverter lost over the station's life, as a share of
// what came in. Rough: the charge stored now counts as lost, which matters
// only while the totals are small, so it waits for this many full charges.
var LOSSES_AFTER_CHARGES = 5

function lossesShare(S, counters, capacityWh) {
  var charged = energyIn(counters), delivered = energyOut(counters)
  if (charged === null || delivered === null || !isNumber(capacityWh) || capacityWh <= 0) return "—"
  if (charged < LOSSES_AFTER_CHARGES * capacityWh) return "—"
  return "≈ " + S.num(Math.round(Math.max(0, charged - delivered) / charged * 100)) + " %"
}

// The stats block's periods: three from the widget's own record, from the
// bridge's history, and the station's own counters.
var STATS_PERIODS = [
  { id: "today" },
  { id: "week" },
  { id: "tracked" },
  { id: "station" }
]

function statsPeriods(S) {
  return translated(S, STATS_PERIODS, "stats.period", ["label"])
}

// The line under the periods, saying what the chosen one covers.
function statsPeriodNote(S, id, since) {
  if (id === "tracked") return S.t("stats.note.tracked", isNumber(since) ? dateTime(S, since * 1000) : "—")
  return S.t("stats.note." + id)
}

// The widget's record for a period, { energy, battery_s, spells }, or null
// from a bridge that keeps none.
function statsPeriod(history, id) {
  var periods = history && history.periods
  return periods && periods[id] ? periods[id] : null
}

// Time on battery and how many spells: "2h10m, 3 times".
function batteryTime(S, period) {
  if (!period || !isNumber(period.battery_s)) return "—"
  if (!period.spells) return S.t("stats.never")
  var minutes = Math.round(period.battery_s / 60)
  var spent = minutes > 0 ? shortDuration(S, minutes) : S.t("stats.underMinute")
  return S.t("stats.batteryTime", spent, S.tn("stats.spells", period.spells))
}

// The week's days as bars, oldest first: { date (ms, local midnight), label
// (short weekday), today, recorded, in, out (Wh or null), inShare, outShare
// (0..1 of the week's biggest flow) }. Empty from a bridge that keeps none.
function dayBars(S, history, capacityWh) {
  var days = history && history.days
  if (!days || !days.length) return []
  var bars = days.map(function(day, index) {
    var parts = String(day.date).split("-").map(Number)
    var at = new Date(parts[0], parts[1] - 1, parts[2])
    return {
      date: at.getTime(),
      label: Qt.locale(S.locale).dayName(at.getDay(), 1),
      today: index === days.length - 1,
      recorded: !!day.energy,
      in: energyIn(day.energy),
      out: energyOut(day.energy),
      // Drawn from the pack, from the fall of its charge: an estimate, as
      // the station reads loads below about 20 W as 0 W and counts none.
      drain: day.energy && isNumber(day.drained) && isNumber(capacityWh)
        ? Math.round(day.drained * capacityWh / 100) : null,
      battery_s: day.battery_s,
      spells: day.spells
    }
  })
  var peak = bars.reduce(function(top, bar) { return Math.max(top, bar.in || 0, bar.out || 0, bar.drain || 0) }, 0)
  bars.forEach(function(bar) {
    bar.inShare = peak > 0 ? (bar.in || 0) / peak : 0
    bar.outShare = peak > 0 ? (bar.out || 0) / peak : 0
    bar.drainShare = peak > 0 ? (bar.drain || 0) / peak : 0
  })
  return bars
}

// The line under the bars, for the day pointed at: "Wed 10 Dec · in 1.2 kWh
// · out 340 Wh · from the pack ≈ 180 Wh · on battery 2h10m, 3 times", the
// pack's part where the station's capacity is known.
function dayLine(S, bar) {
  if (!bar) return ""
  var when = bar.today ? S.t("stats.period.today.label") : Qt.locale(S.locale).toString(new Date(bar.date), "ddd d MMM")
  if (!bar.recorded) return S.t("stats.day.none", when)
  if (isNumber(bar.drain))
    return S.t("stats.day.lineDrain", when, energyAmount(S, bar.in), energyAmount(S, bar.out),
      energyAmount(S, bar.drain), batteryTime(S, bar))
  return S.t("stats.day.line", when, energyAmount(S, bar.in), energyAmount(S, bar.out), batteryTime(S, bar))
}

// The folded stats line: today's in and out from the widget's record, or
// the station's all-time totals from a bridge that keeps none.
function statsSummary(S, energy, history) {
  var today = statsPeriod(history, "today")
  if (today && (energyIn(today.energy) !== null || energyOut(today.energy) !== null))
    return S.t("stats.summaryToday", energyAmount(S, energyIn(today.energy)), energyAmount(S, energyOut(today.energy)))
  var total = energy ? energy.total : null
  if (energyIn(total) === null && energyOut(total) === null) return S.t("common.notReadYet")
  return S.t("stats.summary", energyAmount(S, energyIn(total)), energyAmount(S, energyOut(total)))
}

// "12 Dec 14:02": a moment within the week or so the record keeps.
function dateTime(S, ms) {
  var at = new Date(ms)
  return Qt.locale(S.locale).toString(at, "d MMM") + " " + clockAt(ms)
}

function clockAt(ms) {
  var at = new Date(ms)
  var pad = function(n) { return (n < 10 ? "0" : "") + n }
  return pad(at.getHours()) + ":" + pad(at.getMinutes())
}

// The charge chart: the last span of the widget's record, then half as long
// again of forecast at the present rate, dashed. The span is the Chart span
// setting, which the bridge takes as --chart-span.
var CHART_SPANS = [
  { id: "1h", hours: 1 },
  { id: "6h", hours: 6 },
  { id: "24h", hours: 24 }
]
var DEFAULT_CHART_SPAN = "1h"
// Points further apart than this are not joined, unless the bridge says
// otherwise for points that each cover several minutes.
var CHART_GAP = 330
// The charge axis spans at least this many points, in steps of CHART_STEP.
var CHART_MIN_SPAN = 10
var CHART_STEP = 5

function chartSpanSetting(value) {
  var id = String(value)
  return CHART_SPANS.some(function(span) { return span.id === id }) ? id : DEFAULT_CHART_SPAN
}

function chartSpans(S) {
  return CHART_SPANS.map(function(span) {
    return { id: span.id, label: S.t("setting.duration.h", S.num(span.hours)) }
  })
}

function chartSpanSeconds(id) {
  var span = CHART_SPANS.filter(function(s) { return s.id === chartSpanSetting(id) })[0]
  return span.hours * 3600
}

// Where the charge goes from now at the present rate, within future
// seconds: { minutes, soc }, or null when it holds steady or is unknown.
// A full pack giving a little beside the grid or the sun comes from the
// bridge as idle, holding steady, so it gets none.
function chartForecast(t, online, future) {
  if (!online || !isNumber(t.soc) || !isNumber(t.minutes) || t.minutes <= 0) return null
  if (t.state !== "charging" && t.state !== "discharging") return null
  var target = t.state === "charging" ? 100 : 0
  var minutes = Math.min(t.minutes, (future || 1800) / 60)
  return { minutes: minutes, soc: t.soc + (target - t.soc) * minutes / t.minutes }
}

// The chart drawn in a width × height box, now in ms. points are the
// bridge's [t, soc, on battery, in W, out W]; options are span and gap, in
// seconds, powerHeight, the power band's height, acEvents, the bridge's
// [t, 1 if back] for AC input. Returns
// { segments: [[{x, y}]], spans: [{x, width}], forecast: {x1, y1, x2, y2},
//   low, high, nowX, past, future, power: { into, out, peak, peakIn, peakOut },
//   acMarks: [{x, back}] }.
// A segment breaks where the record has a gap; spans shade the time on
// battery. The power band has input above its middle and output below,
// each an SVG path to fill, to the same scale up to peak watts: the higher
// of peakIn and peakOut, so a small load is not blown up beside a charge.
function chartGeometry(points, t, online, now, width, height, options) {
  options = options || {}
  var past = options.span || 3600
  var future = past / 2
  var gap = options.gap || CHART_GAP
  var end = now / 1000
  var start = end - past
  var shown = (points || []).filter(function(p) { return p[0] >= start && p[0] <= end && isNumber(p[1]) })
  var forecast = chartForecast(t, online, future)
  var values = shown.map(function(p) { return p[1] })
  if (forecast) values.push(t.soc, forecast.soc)
  var low = 0, high = 100
  if (values.length) {
    low = Math.max(0, Math.floor((Math.min.apply(null, values) - 2) / CHART_STEP) * CHART_STEP)
    high = Math.min(100, Math.ceil((Math.max.apply(null, values) + 2) / CHART_STEP) * CHART_STEP)
    if (high - low < CHART_MIN_SPAN) {
      if (high + CHART_MIN_SPAN - (high - low) <= 100) high = low + CHART_MIN_SPAN
      else low = high - CHART_MIN_SPAN
    }
  }
  var x = function(at) { return (at - start) / (past + future) * width }
  var y = function(soc) { return height - (soc - low) / (high - low) * height }
  var segments = [], spans = []
  for (var i = 0; i < shown.length; i++) {
    var p = shown[i], before = shown[i - 1], after = shown[i + 1]
    if (!before || p[0] - before[0] > gap) segments.push([])
    segments[segments.length - 1].push({ x: x(p[0]), y: y(p[1]) })
    if (p[2]) {
      var until = after && after[0] - p[0] <= gap ? after[0] : Math.min(end, p[0] + Math.max(30, gap - CHART_GAP))
      var last = spans[spans.length - 1]
      if (last && Math.abs(last.x + last.width - x(p[0])) < 0.5) last.width = x(until) - last.x
      else spans.push({ x: x(p[0]), width: x(until) - x(p[0]) })
    }
  }
  return {
    segments: segments,
    spans: spans,
    forecast: forecast ? { x1: x(end), y1: y(t.soc), x2: x(end + forecast.minutes * 60), y2: y(forecast.soc) } : null,
    low: low,
    high: high,
    nowX: x(end),
    past: past,
    future: future,
    power: chartPower(shown, x, gap, options.powerHeight || 0),
    acMarks: (options.acEvents || [])
      .filter(function(e) { return e[0] >= start && e[0] <= end })
      .map(function(e) { return { x: x(e[0]), back: e[1] === 1 } })
  }
}

// The power band's two areas; see chartGeometry.
function chartPower(shown, x, gap, height) {
  var peakIn = 0, peakOut = 0
  shown.forEach(function(p) {
    if (isNumber(p[3])) peakIn = Math.max(peakIn, p[3])
    if (isNumber(p[4])) peakOut = Math.max(peakOut, p[4])
  })
  var peak = Math.max(peakIn, peakOut)
  var middle = height / 2
  var area = function(index, sign) {
    var path = "", run = []
    var close = function() {
      if (run.length > 1) {
        path += "M " + run[0].x + " " + middle
        run.forEach(function(q) { path += " L " + q.x + " " + q.y })
        path += " L " + run[run.length - 1].x + " " + middle + " Z "
      }
      run = []
    }
    for (var i = 0; i < shown.length; i++) {
      var p = shown[i], before = shown[i - 1]
      if (!isNumber(p[index]) || (before && p[0] - before[0] > gap)) close()
      if (isNumber(p[index])) run.push({ x: x(p[0]), y: middle - sign * (peak > 0 ? p[index] / peak : 0) * middle })
    }
    close()
    return path.trim()
  }
  return { into: area(3, 1), out: area(4, -1), peak: peak, peakIn: peakIn, peakOut: peakOut }
}

// What the line under the chart tells of AC input: the latest event, or,
// when readings stopped and came again since, only what they showed from
// then, as whatever happened in between is unknown. {at: ms, back, resumed},
// or null when there is nothing to tell.
function acState(history) {
  if (!history) return null
  var last = history.ac_last, resumed = history.ac_resumed
  if (isNumber(resumed) && (!last || last[0] < resumed)) {
    if (history.ac_in !== true && history.ac_in !== false) return null
    return { at: resumed * 1000, back: history.ac_in, resumed: true }
  }
  return last ? { at: last[0] * 1000, back: last[1] === 1, resumed: false } : null
}

// The AC line under the chart: "AC IN lost 3m ago · 20:08", the weekday too
// past a day; after a gap in the readings, "No AC IN since readings resumed
// 2h ago · 14:02". Empty when there is nothing to tell.
function acStatus(S, history, now) {
  var state = acState(history)
  if (!state) return ""
  var at = state.at
  var when = now - at >= 86400000 ? Qt.locale(S.locale).dayName(new Date(at).getDay(), 1) + " " + clockAt(at) : clockAt(at)
  var key = state.resumed ? (state.back ? "chart.acOnSince" : "chart.acNoneSince") : (state.back ? "chart.acBack" : "chart.acLost")
  return S.t(key, shortAge(S, at, now), when)
}

// The folded chart line: "88% · empty ≈ 14:36".
function chartSummary(S, t, online, now) {
  if (!isNumber(t.soc)) return S.t("common.notReadYet")
  var soc = unit(S, t.soc, "%")
  return online ? soc + " · " + etaLabel(S, t, now) : soc
}

// Minutes the stored energy lasts at the present output, ignoring any input.
function runtimeAtLoad(t) {
  var stored = storedWh(t)
  if (stored === null || !isNumber(t.output_w) || t.output_w <= 0) return null
  return Math.round(stored / t.output_w * 60)
}

// One bar value as { icon, text }: each value has its own icon in front, so
// the values need no separators between them (design Bar1).
function barPart(S, id, t, unitName) {
  var glyph = String.fromCodePoint
  if (id === "soc") return { icon: glyph(0xF140B), text: isNumber(t.soc) ? t.soc + "%" : "—" } // lightning-bolt
  if (id === "time") {
    // A battery with an arrow: up to full while charging, down to empty.
    var charging = t.state === "charging"
    return {
      icon: glyph(charging ? 0xF17E1 : 0xF17DF), // battery-arrow-up/down-outline
      text: shortDuration(S, t.minutes, t.minutes_estimated) || "—"
    }
  }
  if (id === "power") {
    // Up while power comes in, down going out, as in the state line.
    var incoming = t.input_w > 0 && t.input_w >= (t.output_w || 0)
    return {
      icon: glyph(incoming ? 0xF005D : 0xF0045), // arrow-up/down
      text: power(S, incoming ? t.input_w : t.output_w, unitName)
    }
  }
  // A car battery rather than a cell, so it doesn't read as the laptop's own.
  if (id === "energy") return { icon: glyph(0xF010C), text: energy(S, storedWh(t), unitName) }
  if (id === "runtime") {
    var minutes = runtimeAtLoad(t)
    return { icon: glyph(0xF051B), text: minutes === null ? "—" : "~" + shortDuration(S, minutes) } // timer-outline
  }
  return { icon: "", text: "" }
}

// A bar value as one string, for the samples in settings.
function barSample(S, id, t, unitName) {
  var part = barPart(S, id, t, unitName)
  return part.icon ? part.icon + " " + part.text : part.text
}

// The bar's values, in the order they were added. Empty when none is
// chosen, so the caller can fall back to the icon.
function barParts(S, t, order, unitName) {
  return order.map(function(id) { return barPart(S, id, t, unitName) })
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
  { value: "na" },
  { value: "eu" },
  { value: "cn" }
]
var DEFAULT_REGION = "na"

function regions(S) {
  return translated(S, REGIONS, "region", ["label"])
}

// The setup step after a list of stations comes back: straight to the IP
// with one, a choice with several, the Device Key form with none.
function stepForDevices(devices) {
  var count = devices ? devices.length : 0
  if (count === 1) return "ip"
  if (count > 1) return "devices"
  return "key"
}

function setupBusyText(S, step) {
  if (step === "login" || step === "find" || step === "connect" || step === "search") return S.t("setup.busy." + step)
  return S.t("setup.busy.other")
}
