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
  if (!t.ac_on) return "Off"
  return watts(t.ac_out_w) + " · " + unit(t.ac_out_v, "V") + " · " + unit(t.ac_out_hz, "Hz")
}

function dcDetail(t) {
  return t.dc_on ? watts(t.dc_out_w) : "Off"
}
