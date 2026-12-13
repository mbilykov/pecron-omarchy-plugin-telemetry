// Model.js, the panel's pure helpers, run in node with a stand-in for the
// panel's Strings (components/Strings.qml) over the real catalogs in i18n/.
// Run with `node --test tests/*.test.mjs`.
import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..")
const LANGUAGES = ["en", "uk", "de", "pl", "ja"]

// Model.js is a QML JavaScript resource: its top-level functions and vars
// become the module's members.
const source = readFileSync(join(ROOT, "Model.js"), "utf8")
const names = [...source.matchAll(/^(?:function|var)\s+([A-Za-z_$][\w$]*)/gm)].map(m => m[1])
const Model = new Function("Qt", `${source}\nreturn { ${names.join(", ")} }`)({
  locale: () => ({ dayName: () => "Mon", toString: () => "Mon 8 Dec" })
})

const catalog = code => JSON.parse(readFileSync(join(ROOT, "i18n", `${code}.json`), "utf8"))
const english = catalog("en")

// QString.arg: fills the lowest-numbered %N, every place it occurs.
function arg(text, value) {
  const numbers = [...text.matchAll(/%(\d+)/g)].map(m => Number(m[1]))
  if (!numbers.length) return text
  const lowest = Math.min(...numbers)
  return text.replace(new RegExp(`%${lowest}(?!\\d)`, "g"), String(value))
}

function strings(code = "en", decimal = ".") {
  const own = code === "en" ? {} : catalog(code)
  const S = {
    locale: "en-US",
    entry: key => (own[key] !== undefined && own[key] !== "" ? own[key] : english[key]),
    t(key, ...args) {
      let value = S.entry(key)
      if (value && typeof value === "object") value = value.other
      if (typeof value !== "string" || value === "") value = key
      for (const a of args) value = arg(value, a)
      return value
    },
    tn(key, count, ...args) {
      const forms = S.entry(key)
      let value = typeof forms === "object" ? (count === 1 ? forms.one : null) || forms.other : forms
      value = arg(value, S.num(count))
      for (const a of args) value = arg(value, a)
      return value
    },
    num(value, decimals) {
      const written = decimals === undefined ? String(Number(value)) : Number(value).toFixed(decimals)
      return decimal === "." ? written : written.replace(".", decimal)
    }
  }
  return S
}

const S = strings()

// --- Catalogs ----------------------------------------------------------------

const placeholders = text => [...new Set([...String(text).matchAll(/%\d+/g)].map(m => m[0]))].sort()

for (const code of LANGUAGES.filter(c => c !== "en")) {
  test(`${code}.json keeps every placeholder of English`, () => {
    const strings = catalog(code)
    for (const [key, value] of Object.entries(strings)) {
      if (!(key in english)) continue
      const theirs = typeof value === "object" ? Object.values(value) : [value]
      const ours = typeof english[key] === "object" ? english[key].other : english[key]
      for (const text of theirs) assert.deepEqual(placeholders(text), placeholders(ours), `${code} ${key}`)
    }
  })

  test(`${code}.json has no key English lacks`, () => {
    assert.deepEqual(Object.keys(catalog(code)).filter(key => !(key in english)), [])
  })
}

test("every setting group in SETTING_ORDER is named in every language", () => {
  for (const code of LANGUAGES) {
    const strings = catalog(code)
    for (const group of Model.SETTING_ORDER) assert.ok(strings[`setting.${group}.label`], `${code} ${group}`)
  }
})

test("every option the panel translates has a string", () => {
  for (const key of new Set(Object.values(Model.SETTING_OPTIONS))) assert.ok(english[`setting.option.${key}`], key)
})

// --- Station settings ----------------------------------------------------------

test("settingOption writes durations, known names and percentages", () => {
  assert.equal(Model.settingOption(S, "30Minute"), arg(english["setting.duration.min"], 30))
  assert.equal(Model.settingOption(S, "2 Hours"), arg(english["setting.duration.h"], 2))
  assert.equal(Model.settingOption(S, "7Day"), arg(english["setting.duration.d"], 7))
  assert.equal(Model.settingOption(S, "10s"), arg(english["setting.duration.s"], 10))
  assert.equal(Model.settingOption(S, "OFF"), english["setting.option.off"])
  assert.equal(Model.settingOption(S, "市电输入电量"), english["setting.option.gridIn"])
  assert.equal(Model.settingOption(S, "50 %"), "50%")
  assert.equal(Model.settingOption(S, "Eco+"), "Eco+")
})

// Every option of an allowlisted ENUM in every product's TSL comes out as
// a duration, a translated name, a percentage or a bare number, such as
// the "0" before 25% in the AC charging speed of the E300LFP: none is
// shown in a language of its own.
test("every allowlisted option in every product is translated", () => {
  const groups = new Set(Model.SETTING_ORDER)
  const products = JSON.parse(readFileSync(join(ROOT, "tests", "fixtures", "products.json"), "utf8"))
  const codes = new Set(
    [...readFileSync(join(ROOT, "pecron_bridge", "tsl.py"), "utf8").matchAll(/^ {4}"(\w+)": "(\w+)",$/gm)]
      .filter(m => groups.has(m[2])).map(m => m[1])
  )
  const raw = []
  for (const [pk, product] of Object.entries(products)) {
    for (const prop of product.properties) {
      if (!codes.has(prop.code) || prop.dataType !== "ENUM" || !/W/.test(prop.subType)) continue
      for (const spec of prop.specs || []) {
        const name = String(spec.name).trim()
        const known = Model.SETTING_DURATION.test(name) || Model.SETTING_OPTIONS[name.toLowerCase()] || /^\d+\s*%?$/.test(name)
        if (!known) raw.push(`${product.name} ${prop.code}: ${spec.name}`)
      }
    }
  }
  assert.ok(codes.size > 20, "the allowlist was read from pecron_bridge/tsl.py")
  assert.deepEqual(raw, [])
})

const SPECS = [
  { code: "key_light_us", group: "keyBrightness", type: "ENUM", desc: "Key brightness", values: [0, 1, 2, 3], names: ["OFF", "10%", "50%", "100%"] },
  { code: "beep_voice_us", group: "buzzer", type: "BOOL", desc: "Buzzer" },
  { code: "odd_code", group: "unknownGroup", type: "BOOL", desc: "From the TSL" },
  { code: "eco_onoff_us", group: "eco", type: "BOOL", desc: "ECO" }
]

test("stationSettings orders by group and names from the catalog", () => {
  const settings = Model.stationSettings(S, SPECS)
  assert.deepEqual(settings.map(s => s.code), ["eco_onoff_us", "beep_voice_us", "key_light_us", "odd_code"])
  assert.equal(settings[0].label, english["setting.eco.label"])
  assert.equal(settings[3].label, "From the TSL")
  assert.equal(settings[3].hint, "")
  assert.deepEqual(settings[2].values, [0, 1, 2, 3])
  assert.equal(settings[2].options[0], english["setting.option.off"])
  assert.equal(settings[2].short, english["setting.keyBrightness.short"])
  assert.deepEqual(Model.stationSettings(S, undefined), [])
})

test("settingsSummary shows ECO and the short settings", () => {
  const values = { eco_onoff_us: true, key_light_us: 2 }
  const summary = Model.settingsSummary(S, code => values[code], SPECS)
  assert.equal(summary, `${english["setting.summary.ecoOn"]} · ${english["setting.keyBrightness.short"]} 50%`)
})

// --- Temperature -------------------------------------------------------------

test("temperature in °C or °F", () => {
  assert.equal(Model.temperature(S, 26, "C"), "26 °C")
  assert.equal(Model.temperature(S, 26, "F"), "79 °F")
  assert.equal(Model.temperature(S, -3, "F"), "27 °F")
  assert.equal(Model.temperature(S, 26, "nonsense"), "26 °C")
  assert.equal(Model.temperature(S, undefined, "F"), "—")
})

test("the account region picks the unit, °C when unknown", () => {
  assert.equal(Model.regionTemperature("na"), "F")
  assert.equal(Model.regionTemperature("eu"), "C")
  assert.equal(Model.regionTemperature("cn"), "C")
  assert.equal(Model.regionTemperature(undefined), "C")
})

test("the cold advice names its range in the unit", () => {
  for (const code of LANGUAGES) {
    const L = strings(code)
    assert.match(Model.faultAdvice(L, "Battery Pack Low Temperature", "C"), /0–30 °C/, code)
    assert.match(Model.faultAdvice(L, "Battery Pack Low Temperature", "F"), /32–86 °F/, code)
  }
  assert.equal(Model.faultAdvice(S, "Fan fault", "F"), english["fault.advice.fan"])
  assert.equal(Model.faultAdvice(S, "Something new", "C"), english["fault.advice.other"])
})

test("faultNotice", () => {
  assert.equal(Model.faultNotice(S, { faults: [] }, "C"), null)
  const one = Model.faultNotice(S, { faults: ["Battery Pack Low Temperature"] }, "F")
  assert.equal(one.title, "Battery Pack Low Temperature")
  assert.match(one.text, /°F/)
})

// --- Settings values -----------------------------------------------------------

test("settings fall back to their defaults", () => {
  assert.equal(Model.gridSetting("110"), "110")
  assert.equal(Model.gridSetting("999"), Model.DEFAULT_GRID)
  assert.equal(Model.unitSetting("kW"), "kW")
  assert.equal(Model.unitSetting("MW"), "W")
  assert.equal(Model.temperatureSetting("F"), "F")
  assert.equal(Model.temperatureSetting(undefined), "C")
  assert.equal(Model.layoutSetting("nope"), Model.DEFAULT_LAYOUT)
})

test("grid faults in bypass", () => {
  assert.equal(Model.gridFault({ ac_out_v: 200, ups_on: true, ac_in_w: 100 }, "230") !== undefined, true)
  const limits = Model.gridLimits("230")
  assert.deepEqual([limits.low, limits.high], [207, 253])
})

test("the chart: last hour, gaps, spans on battery and the forecast", () => {
  const now = 10_000_000 * 1000
  const end = now / 1000
  const points = [
    [end - 4000, 99, 0], // before the hour: left out
    [end - 3000, 90, 0],
    [end - 2970, 89, 1],
    [end - 2940, 88, 1],
    // a gap
    [end - 600, 80, 0],
    [end - 570, 80, 0]
  ]
  const t = { soc: 80, state: "discharging", minutes: 60 }
  const g = Model.chartGeometry(points, t, true, now, 900, 100)
  assert.deepEqual(g.segments.map(s => s.length), [3, 2])
  assert.equal(g.spans.length, 1)
  assert.equal(Math.round(g.spans[0].width), 10) // 60 s of 5400 s over 900 px
  // 30 min of a 60 min run from 80 % to empty: 40 %.
  assert.equal(Model.chartForecast(t, true, 1800).soc, 40)
  assert.equal(g.low, 35)
  assert.equal(g.high, 95)
  assert.equal(g.nowX, 600)
  assert.equal(g.forecast.x2, 900)
  assert.equal(Model.chartForecast(t, false), null)
  assert.equal(Model.chartForecast({ soc: 80, state: "idle", minutes: null }, true), null)
})

test("the charge axis spans at least 10 points, within 0–100", () => {
  const now = 10_000_000 * 1000
  const flat = Model.chartGeometry([[now / 1000 - 60, 100, 0], [now / 1000, 100, 0]], {}, true, now, 900, 100)
  assert.deepEqual([flat.low, flat.high], [90, 100])
  const low = Model.chartGeometry([[now / 1000 - 60, 1, 0], [now / 1000, 1, 0]], {}, true, now, 900, 100)
  assert.deepEqual([low.low, low.high], [0, 10])
  const none = Model.chartGeometry([], {}, true, now, 900, 100)
  assert.deepEqual([none.low, none.high, none.segments.length], [0, 100, 0])
})

test("stats periods from the record", () => {
  const history = {
    since: 1_000_000,
    periods: {
      today: { energy: { ac_in: 1500, pv_in: 0, ac_out: 400, dc_out: 0 }, battery_s: 7800, spells: 3 },
      week: { energy: {}, battery_s: 0, spells: 0 }
    }
  }
  const today = Model.statsPeriod(history, "today")
  assert.equal(Model.energyNet(today.energy), 1100)
  assert.equal(Model.energySigned(S, Model.energyNet(today.energy)), "+1.10 kWh")
  assert.equal(Model.energySigned(S, -400), "−400 Wh")
  assert.equal(Model.batteryTime(S, today), "2h10m, 3 times")
  assert.equal(Model.batteryTime(S, { battery_s: 20, spells: 1 }), "< 1 min, 1 time")
  assert.equal(Model.batteryTime(S, Model.statsPeriod(history, "week")), "not at all")
  assert.equal(Model.batteryTime(S, null), "—")
  assert.equal(Model.statsPeriod(history, "tracked"), null)
  assert.equal(Model.statsSummary(S, null, history), "In 1.50 kWh · out 400 Wh, today")
  assert.equal(Model.statsSummary(S, { total: { ac_in: 2000 } }, null), "In 2.00 kWh · out —, all time")
})

test("losses wait for enough charges", () => {
  assert.equal(Model.lossesShare(S, { ac_in: 10000, ac_out: 8000 }, 3000), "—")
  assert.equal(Model.lossesShare(S, { ac_in: 20000, ac_out: 17000 }, 3000), "≈ 15 %")
  assert.equal(Model.lossesShare(S, { ac_in: 20000, ac_out: 17000 }, null), "—")
})

test("the chart block is one the settings can hide", () => {
  assert.deepEqual(Model.hiddenBlocks(["chart", "nope"]), ["chart"])
})

test("open blocks: the chart by default, kept as they were left", () => {
  assert.deepEqual(Model.openBlocks(undefined), ["chart"])
  assert.deepEqual(Model.openBlocks([]), [])
  assert.deepEqual(Model.openBlocks(["stats", "nope", "stats"]), ["stats"])
  assert.deepEqual(Model.blocksWith(["chart"], "stats", true), ["chart", "stats"])
  assert.deepEqual(Model.blocksWith(["chart", "stats"], "chart", false), ["stats"])
  assert.deepEqual(Model.blocksWith(["chart"], "chart", true), ["chart"])
})


test("chart spans: the setting, labels and seconds", () => {
  assert.equal(Model.chartSpanSetting("6h"), "6h")
  assert.equal(Model.chartSpanSetting("2h"), "1h")
  assert.equal(Model.chartSpanSeconds("24h"), 86400)
  assert.deepEqual(Model.chartSpans(S).map(s => s.label), ["1h", "6h", "24h"])
})

test("a longer span forecasts half as far ahead, and joins the bridge's points", () => {
  const now = 10_000_000 * 1000
  const end = now / 1000
  // The day's points cover 5 minutes each; a missed reading leaves 400 s.
  const points = [0, 1, 2, 3].map(k => [end - 3000 + k * 400, 90 - k, 0, 100, 50])
  const t = { soc: 87, state: "discharging", minutes: 87 * 60 }
  const g = Model.chartGeometry(points, t, true, now, 1200, 100, { span: 86400, gap: 630 })
  assert.equal(g.segments.length, 1)
  assert.equal(g.future, 43200)
  // 12 h of an 87 h run.
  assert.equal(Math.round(Model.chartForecast(t, true, g.future).soc), 75)
  assert.equal(g.nowX, 800)
  // The same points with the default gap fall apart.
  assert.equal(Model.chartGeometry(points, t, true, now, 1200, 100, { span: 86400 }).segments.length, 4)
})

test("the power band: input up, output down, to one peak", () => {
  const now = 10_000_000 * 1000
  const end = now / 1000
  const points = [
    [end - 90, 80, 0, 0, 200],
    [end - 60, 80, 0, 400, 100],
    [end - 30, 80, 0, null, null],
    [end, 80, 0, 0, 0]
  ]
  const g = Model.chartGeometry(points, {}, true, now, 5400, 100, { span: 3600, powerHeight: 40 })
  assert.equal(g.power.peak, 400)
  assert.deepEqual([g.power.peakIn, g.power.peakOut], [400, 200])
  // Input: one area over the first two points, from the middle up to the top.
  assert.match(g.power.into, /^M 3510 20 L 3510 20 L 3540 0 L 3540 20 Z$/)
  // Output: below the middle, 200 W of 400 W is half way down.
  assert.match(g.power.out, /^M 3510 20 L 3510 30 L 3540 25 L 3540 20 Z$/)
  const none = Model.chartGeometry([], {}, true, now, 5400, 100, { powerHeight: 40 })
  assert.deepEqual(none.power, { into: "", out: "", peak: 0, peakIn: 0, peakOut: 0 })
})

test("AC input marks and the line under the chart", () => {
  const now = 10_000_000 * 1000
  const end = now / 1000
  const g = Model.chartGeometry([], {}, true, now, 5400, 100,
    { span: 3600, acEvents: [[end - 7200, 0], [end - 1800, 0], [end - 600, 1]] })
  assert.deepEqual(g.acMarks, [{ x: 1800, back: false }, { x: 3000, back: true }])
  const at = end - 180
  const clock = Model.clockAt(at * 1000)
  assert.equal(Model.acStatus(S, { ac_last: [at, 0] }, now), `AC IN lost 3m ago · ${clock}`)
  assert.equal(Model.acStatus(S, { ac_last: [at, 1] }, now), `AC IN back 3m ago · ${clock}`)
  assert.equal(Model.acStatus(S, { ac_last: [end - 90000, 0] }, now).startsWith("AC IN lost 25h ago · Mon "), true)
  assert.equal(Model.acStatus(S, { ac_last: null }, now), "")
  assert.equal(Model.acStatus(S, null, now), "")
  // Readings came again after a gap: only what they showed from then.
  const resumed = end - 7200
  const since = Model.clockAt(resumed * 1000)
  assert.equal(Model.acStatus(S, { ac_last: [end - 60000, 0], ac_resumed: resumed, ac_in: false }, now),
    `No AC IN since readings resumed 2h ago · ${since}`)
  assert.equal(Model.acStatus(S, { ac_last: [end - 60000, 0], ac_resumed: resumed, ac_in: true }, now),
    `AC IN on since readings resumed 2h ago · ${since}`)
  assert.equal(Model.acState({ ac_last: null, ac_resumed: resumed, ac_in: true }).back, true)
  assert.equal(Model.acStatus(S, { ac_last: [end - 60000, 0], ac_resumed: resumed, ac_in: null }, now), "")
  // An event after the gap is told as before.
  assert.equal(Model.acStatus(S, { ac_last: [at, 0], ac_resumed: resumed, ac_in: false }, now), `AC IN lost 3m ago · ${clock}`)
})

test("the week's days as bars, scaled to the busiest flow", () => {
  const history = {
    days: [
      { date: "2026-12-08", energy: null, battery_s: 0, spells: 0 },
      { date: "2026-12-09", energy: { ac_in: 2000, pv_in: 0, ac_out: 500, dc_out: 0 }, battery_s: 0, spells: 0 },
      { date: "2026-12-10", energy: { ac_in: 0, pv_in: 0, ac_out: 900, dc_out: 100 }, battery_s: 7800, spells: 3 }
    ]
  }
  const bars = Model.dayBars(S, history)
  assert.equal(bars.length, 3)
  assert.equal(new Date(bars[0].date).getDate(), 8)
  assert.deepEqual(bars.map(b => [b.recorded, b.today, b.in, b.out]),
    [[false, false, null, null], [true, false, 2000, 500], [true, true, 0, 1000]])
  assert.deepEqual(bars.map(b => [b.inShare, b.outShare]), [[0, 0], [1, 0.25], [0, 0.5]])
  assert.equal(Model.dayLine(S, bars[0]), "Mon 8 Dec: no readings")
  assert.equal(Model.dayLine(S, bars[1]), "Mon 8 Dec: in 2.00 kWh · out 500 Wh · on battery not at all")
  assert.equal(Model.dayLine(S, bars[2]), "Today: in 0 Wh · out 1.00 kWh · on battery 2h10m, 3 times")
  assert.deepEqual(Model.dayBars(S, null), [])
  assert.deepEqual(Model.dayBars(S, { days: [] }), [])
  assert.equal(Model.dayLine(S, null), "")
})

test("other temperatures, those the model sends", () => {
  const t = { temperatures: { inverter: 41, charger: 33 } }
  assert.deepEqual(Model.temperatureRows(S, t, "C").map(r => [r.id, r.label, r.value]),
    [["inverter", "Inverter temp", "41 °C"], ["charger", "Charger temp", "33 °C"]])
  assert.equal(Model.temperatureRows(S, t, "F")[0].value, "106 °F")
  assert.deepEqual(Model.temperatureRows(S, {}, "C"), [])
  assert.deepEqual(Model.temperatureRows(S, null, "C"), [])
})

test("a sleeping station's reasons, a line per connection", () => {
  const error = "station unreachable (wifi: not on the station's network; "
    + "bluetooth: asleep, sending no readings until an output is turned on; cloud: cloud unreachable)"
  // Shown in the tooltip, not as an error banner: the asleep banner says it.
  assert.equal(Model.isUnreachable(error), true)
  assert.equal(Model.unreachableReasons(S, error), [
    "Wi-Fi: not on the station's network",
    "Bluetooth: asleep, sending no readings until an output is turned on",
    "Cloud: unreachable",
  ].join("\n"))
})

test("the asleep banner is in every catalog", () => {
  for (const code of LANGUAGES) {
    const strings = catalog(code)
    assert.ok(strings["notice.asleep"], code)
    assert.ok(strings["notice.asleepText"], code)
  }
})

test("the charge drawn from the pack, behind the out bar and in the day's line", () => {
  const history = {
    days: [
      { date: "2026-12-12", energy: { ac_in: 420, pv_in: 0, ac_out: 0, dc_out: 0 }, battery_s: 8067, spells: 2, drained: 2 },
      { date: "2026-12-13", energy: { ac_in: 0, pv_in: 0, ac_out: 0, dc_out: 0 }, battery_s: 28883, spells: 4, drained: 6 },
      // From before the bridge counted it.
      { date: "2026-12-14", energy: { ac_in: 0, pv_in: 0, ac_out: 0, dc_out: 0 }, battery_s: 0, spells: 0 },
    ]
  }
  const bars = Model.dayBars(S, history, 3072)
  assert.deepEqual(bars.map(b => b.drain), [61, 184, null])
  // The biggest of in, out and drawn sets the scale.
  assert.deepEqual(bars.map(b => [b.inShare, b.drainShare]), [[420 / 420, 61 / 420], [0, 184 / 420], [0, 0]])
  assert.equal(Model.dayLine(S, bars[1]), "Mon 8 Dec: in 0 Wh · out 0 Wh · from the pack ≈ 184 Wh · on battery 8h1m, 4 times")
  assert.equal(Model.dayLine(S, bars[2]).includes("from the pack"), false)
  // No capacity, no estimate.
  assert.deepEqual(Model.dayBars(S, history, null).map(b => b.drain), [null, null, null])
})
