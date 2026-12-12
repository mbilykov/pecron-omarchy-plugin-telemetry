pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons

// Dimmed paragraph that wraps, for explanations next to a form.
Text {
  required property Theme theme

  width: parent ? parent.width : implicitWidth
  textFormat: Text.PlainText
  wrapMode: Text.Wrap
  color: theme.foreground
  opacity: 0.7
  font.family: theme.fontFamily
  font.pixelSize: Style.font.bodySmall
}
