pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons

// A source or an outlet in the flow diagram of layout B1: a caption with its
// icon, the power, and an optional detail line. Active, power flows through
// it and the frame is solid in the accent colour; idle, it is dashed and dim.
Item {
  id: node
  required property Theme theme
  property string caption: ""
  property int icon: 0
  property string value: ""
  property string detail: ""
  property bool active: false

  readonly property color fg: theme.foreground

  implicitHeight: Style.space(68)

  DashedRect {
    anchors.fill: parent
    dashed: !node.active
    color: node.active ? Commons.Color.accent : node.theme.border
  }

  Column {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.space(10)
    anchors.rightMargin: Style.space(8)
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(4)

    Row {
      width: parent.width
      spacing: Style.space(6)
      opacity: 0.6

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: node.icon ? String.fromCodePoint(node.icon) : ""
        color: node.fg
        font.family: node.theme.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: node.caption
        color: node.fg
        font.family: node.theme.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.4
      }
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: node.value
      color: node.fg
      opacity: node.active ? 1 : 0.55
      font.family: node.theme.fontFamily
      font.pixelSize: Style.font.body
      font.bold: true
      elide: Text.ElideRight
    }

    Text {
      visible: node.detail !== ""
      width: parent.width
      textFormat: Text.PlainText
      text: node.detail
      color: node.fg
      opacity: 0.6
      font.family: node.theme.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
  }
}
