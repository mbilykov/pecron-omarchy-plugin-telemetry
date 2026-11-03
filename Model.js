// Pure formatting and parsing helpers for Panel.qml.

function parseResult(raw) {
  try {
    var parsed = JSON.parse(raw)
    return parsed && typeof parsed === "object" ? parsed : { ok: false, error: "invalid bridge output" }
  } catch (e) {
    return { ok: false, error: "invalid bridge output" }
  }
}

function hasTelemetry(result) {
  return typeof result.soc === "number"
}

function icon(state, online) {
  if (!online) return String.fromCodePoint(0xF06A6) // power-plug-off
  if (state === "charging") return String.fromCodePoint(0xF0084) // battery-charging
  return String.fromCodePoint(0xF140B) // lightning-bolt
}

function stateLabel(state, online) {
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

function acDetail(t) {
  return unit(t.ac_out_v, "V") + " · " + unit(t.ac_out_hz, "Hz")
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
function durationParts(minutes) {
  if (!isNumber(minutes) || minutes <= 0) return []
  var days = Math.floor(minutes / 1440)
  var hours = Math.floor((minutes % 1440) / 60)
  var mins = minutes % 60
  if (days > 0) return [{ value: days, unit: "d" }, { value: hours, unit: "h" }]
  if (hours > 0) return [{ value: hours, unit: "h" }, { value: mins, unit: "m" }]
  return [{ value: mins, unit: "m" }]
}

function shortDuration(minutes) {
  return durationParts(minutes).map(function(p) { return p.value + p.unit }).join("")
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
  if (t.state === "charging") return "full ≈ " + clock(t.minutes, now)
  if (t.state === "discharging") return "empty ≈ " + clock(t.minutes, now)
  return "holding steady"
}

function batteryFlow(t) {
  if (!isNumber(t.battery_w)) return "—"
  if (t.battery_w < 0) return signed(t.battery_w) + " W from battery"
  if (t.battery_w > 0) return "+" + t.battery_w + " W into battery"
  return "0 W battery"
}

function barText(t) {
  var text = t.soc + "% " + icon(t.state, true)
  var time = shortDuration(t.minutes)
  return time ? text + " " + time : text
}

function stateArrow(state, online) {
  if (!online) return ""
  if (state === "charging") return "↑ "
  if (state === "discharging") return "↓ "
  return ""
}
