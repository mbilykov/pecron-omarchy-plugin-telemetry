import QtQuick
import "Model.js" as Model

// The widget's own settings, read from and saved to its shell.json entry.
// Not visual; Panel.qml owns one and passes itself as host.
QtObject {
  id: prefs

  // The Panel: its settings, setting(), moduleName and bar.
  required property var host

  readonly property int pollSeconds: Math.max(15, Number(host.setting("pollSeconds", 30)) || 30)
  // Recorded only for now, as A2 is the one layout there is.
  readonly property string layout: Model.layoutSetting(host.setting("layout", Model.DEFAULT_LAYOUT))
  readonly property string powerUnit: Model.unitSetting(host.setting("powerUnit", "W"))
  readonly property string grid: Model.gridSetting(host.setting("gridVoltage", Model.DEFAULT_GRID))
  readonly property var barItems: Model.barChoice(host.setting("barItems", Model.DEFAULT_BAR_ITEMS))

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
    var next = {}
    for (var key in prefs.barItems) next[key] = prefs.barItems[key]
    next[id] = !next[id]
    save({ barItems: Model.barItemList(next) })
  }
}
