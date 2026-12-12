pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// Colors, font and the panel's own type sizes, shared by every component so
// they follow the bar the widget sits on.
QtObject {
  id: theme

  property color foreground: "white"
  // The widget's Strings (Strings.qml), so every component that takes the
  // theme can put its text in the user's language: theme.strings.t(key).
  property var strings: null
  property string fontFamily: Style.font.family

  readonly property color faint: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.12)
  readonly property color border: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.3)
  readonly property int bigFigureSize: Math.round(Style.font.displayLarge * 1.45)
  readonly property int boxFigureSize: Math.round(Style.font.display * 0.75)

  // Orange for prompts that ask for care without alarm. The shell exposes no
  // orange, so it comes from the theme's colors.toml, then its yellow, then a
  // fixed one.
  readonly property color warning: themeColor(paletteFile.text(), "orange")
    || themeColor(paletteFile.text(), "yellow") || "#e5a050"

  // Yellow for charge running low in the bar. A theme's orange sits too near
  // its red to tell apart at a glance, as in Tokyo Night, so the bar takes
  // its yellow, then its orange.
  readonly property color caution: themeColor(paletteFile.text(), "yellow")
    || themeColor(paletteFile.text(), "orange") || "#e5c050"

  // Green for a station charging, in the bar: the theme's green.
  readonly property color positive: themeColor(paletteFile.text(), "green") || "#8fbf6f"

  // Cyan for AC outlets in bypass, running straight from the grid: the
  // theme's cyan, then its blue, so it stays apart from charging's green.
  readonly property color passThrough: themeColor(paletteFile.text(), "cyan")
    || themeColor(paletteFile.text(), "blue") || "#6fb7cf"

  // The bar's own red, as other widgets show trouble in it: the bar's
  // active colour, which is the theme's red unless its shell.toml says else.
  readonly property color urgent: Commons.Color.bar.active

  // Red for something wrong with the station, such as a fault it reports:
  // the shell's own colour for errors, as on the lock screen.
  readonly property color error: Commons.Color.urgent

  function themeColor(toml, key) {
    var match = new RegExp("^\\s*" + key + "\\s*=\\s*\"(#[0-9a-fA-F]{6})\"", "m").exec(toml || "")
    return match ? match[1] : ""
  }

  property FileView paletteFile: FileView {
    path: Commons.Color.currentThemePath + "/colors.toml"
    watchChanges: true
    onFileChanged: reload()
  }

  // A theme switch moves the current theme link rather than editing the file,
  // so reread it whenever the shell's own colors change.
  property Connections themeSwitch: Connections {
    target: Commons.Color
    function onAccentChanged() { theme.paletteFile.reload() }
  }
}
