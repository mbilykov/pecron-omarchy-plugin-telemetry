pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons

// The headline number at the top of a Box.
Text {
  required property Theme theme
  property bool dim: false

  bottomPadding: Style.space(3)
  textFormat: Text.PlainText
  color: theme.foreground
  opacity: dim ? 0.55 : 1
  font.family: theme.fontFamily
  font.pixelSize: theme.boxFigureSize
  font.bold: true
}
