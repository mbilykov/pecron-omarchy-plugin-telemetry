pragma ComponentBehavior: Bound
import QtQuick
import "Model.js" as Model

// The widget's own settings, read from and saved to its shell.json entry.
// Not visual; Panel.qml owns one and passes itself as host.
QtObject {
  id: prefs

  // The Panel: its settings, setting(), moduleName and bar.
  required property var host

  readonly property int pollSeconds: Math.max(15, Number(host.setting("pollSeconds", 30)) || 30)
  // "a2" or "flow"; see Model.LAYOUTS.
  // "system" or the code of a catalog in i18n/; see Model.languageSetting.
  readonly property string language: Model.languageSetting(host.setting("language", Model.DEFAULT_LANGUAGE))
  readonly property string layout: Model.layoutSetting(host.setting("layout", Model.DEFAULT_LAYOUT))
  readonly property string powerUnit: Model.unitSetting(host.setting("powerUnit", "W"))
  readonly property string grid: Model.gridSetting(host.setting("gridVoltage", Model.DEFAULT_GRID))
  // "C" or "F". Saved from the account region when a station connects, or
  // on the first reading for a station connected before the setting was.
  readonly property string temperatureUnit: Model.temperatureSetting(host.setting("temperatureUnit", "C"))
  // Ids in the order they were added; see Model.barOrder.
  readonly property var barItems: Model.barOrder(host.setting("barItems", Model.DEFAULT_BAR_ITEMS))
  // The bar's icons and values turn the theme's yellow at lowCharge percent
  // and red at criticalCharge while the station is not charging, and green
  // while it charges, each while its switch is on.
  readonly property bool chargingColor: host.setting("chargingColor", true) !== false
  readonly property bool lowChargeColor: host.setting("lowChargeColor", true) !== false
  readonly property int lowCharge: Model.chargeSetting(host.setting("lowCharge", Model.DEFAULT_LOW_CHARGE), Model.DEFAULT_LOW_CHARGE)
  readonly property bool criticalChargeColor: host.setting("criticalChargeColor", true) !== false
  readonly property int criticalCharge: Model.chargeSetting(host.setting("criticalCharge", Model.DEFAULT_CRITICAL_CHARGE), Model.DEFAULT_CRITICAL_CHARGE)
  // Ids of the readings page's blocks to leave out; see Model.PANEL_BLOCKS.
  // Shutdown and Reboot in the Omarchy menu ask first while an output is
  // on; Panel.qml keeps the menu's rows in step with it.
  readonly property bool powerGuard: host.setting("powerGuard", false) === true
  readonly property var hiddenBlocks: Model.hiddenBlocks(host.setting("hiddenBlocks", []))
  // The chart's span; see Model.CHART_SPANS.
  readonly property string chartSpan: Model.chartSpanSetting(host.setting("chartSpan", Model.DEFAULT_CHART_SPAN))
  // Ids of the blocks left open; see Model.openBlocks.
  readonly property var openBlocks: Model.openBlocks(host.setting("openBlocks", Model.DEFAULT_OPEN_BLOCKS))

  // Applied locally first so the panel redraws on the click itself; the
  // shell.json write comes back through the bar as the same value. Without a
  // layout entry to write to, the choice lasts for the session only.
  function save(values) {
    var entry = { id: host.moduleName }
    for (let existing in host.settings) if (existing !== "id") entry[existing] = host.settings[existing]
    for (let key in values) entry[key] = values[key]

    host.settings = entry
    if (host.bar && host.bar.shell && typeof host.bar.shell.updateEntryInline === "function")
      host.bar.shell.updateEntryInline(host.moduleName, entry)
  }

  // Gives a station connected before the Temperature setting existed the
  // unit its account region suggests, once; the user's own choice stays.
  function adoptRegion(region) {
    if (region && host.setting("temperatureUnit", null) === null)
      save({ temperatureUnit: Model.regionTemperature(region) })
  }

  function toggleBarItem(id) {
    save({ barItems: Model.toggledIds(prefs.barItems, id) })
  }

  function setBlockOpen(id, open) {
    if ((prefs.openBlocks.indexOf(id) >= 0) !== open)
      save({ openBlocks: Model.blocksWith(prefs.openBlocks, id, open) })
  }

  function toggleBlock(id) {
    save({ hiddenBlocks: Model.toggledIds(prefs.hiddenBlocks, id) })
  }
}
