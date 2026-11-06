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
  // Ids in the order they were added; see Model.barOrder.
  readonly property var barItems: Model.barOrder(host.setting("barItems", Model.DEFAULT_BAR_ITEMS))
  // Whether the bar's icons and values turn yellow, then red, as the charge runs low.
  readonly property bool chargeColors: host.setting("chargeColors", true) !== false
  // Ids of the readings page's blocks to leave out; see Model.PANEL_BLOCKS.
  readonly property var hiddenBlocks: Model.hiddenBlocks(host.setting("hiddenBlocks", []))

  // Applied locally first so the panel redraws on the click itself; the
  // shell.json write comes back through the bar as the same value. Without a
  // layout entry to write to, the choice lasts for the session only.
  function save(values) {
    var entry = { id: host.moduleName }
    for (var existing in host.settings) if (existing !== "id") entry[existing] = host.settings[existing]
    for (var key in values) entry[key] = values[key]

    host.settings = entry
    if (host.bar && host.bar.shell && typeof host.bar.shell.updateEntryInline === "function")
      host.bar.shell.updateEntryInline(host.moduleName, entry)
  }

  function toggleBarItem(id) {
    save({ barItems: Model.toggledIds(prefs.barItems, id) })
  }

  function toggleBlock(id) {
    save({ hiddenBlocks: Model.toggledIds(prefs.hiddenBlocks, id) })
  }
}
