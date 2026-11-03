import QtQuick
import qs.Commons

// Colors, font and the panel's own type sizes, shared by every component so
// they follow the bar the widget sits on.
QtObject {
  property color foreground: "white"
  property string fontFamily: Style.font.family

  readonly property color faint: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.12)
  readonly property color border: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.3)
  readonly property int bigFigureSize: Math.round(Style.font.displayLarge * 1.45)
  readonly property int boxFigureSize: Math.round(Style.font.display * 0.75)
}
