pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons

// Small spaced-out section label.
Text {
  required property Theme theme

  textFormat: Text.PlainText
  color: theme.foreground
  opacity: 0.6
  font.family: theme.fontFamily
  font.pixelSize: Style.font.caption
  font.letterSpacing: 1.6
}
