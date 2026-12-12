pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons

// Muted label on the left, value on the right.
Item {
  id: pair
  required property Theme theme
  property string label: ""
  property string value: ""

  width: parent ? parent.width : 0
  implicitHeight: labelText.implicitHeight

  Text {
    id: labelText
    anchors.left: parent.left
    textFormat: Text.PlainText
    text: pair.label
    color: pair.theme.foreground
    opacity: 0.6
    font.family: pair.theme.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  Text {
    anchors.right: parent.right
    textFormat: Text.PlainText
    text: pair.value
    color: pair.theme.foreground
    font.family: pair.theme.fontFamily
    font.pixelSize: Style.font.bodySmall
  }
}
