import QtQuick
import qs.Commons
import qs.Commons as Commons

// Bordered group with its title set into the top border. Children stack in a
// column inside it.
Item {
  id: box
  required property Theme theme
  property string title: ""
  default property alias content: boxColumn.data

  implicitHeight: boxColumn.implicitHeight + boxColumn.anchors.topMargin + Style.space(10)

  Rectangle {
    anchors.fill: parent
    anchors.topMargin: boxTitle.height / 2
    color: "transparent"
    border.width: 1
    border.color: box.theme.border
  }

  Text {
    id: boxTitle
    x: Style.space(8)
    leftPadding: Style.space(5)
    rightPadding: Style.space(5)
    textFormat: Text.PlainText
    text: box.title
    color: box.theme.foreground
    font.family: box.theme.fontFamily
    font.pixelSize: Style.font.caption
    font.letterSpacing: 1.6

    // Cuts the border behind the title.
    Rectangle {
      anchors.fill: parent
      z: -1
      color: Commons.Color.popups.background
    }
  }

  Column {
    id: boxColumn
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.topMargin: boxTitle.height + Style.space(6)
    anchors.leftMargin: Style.space(12)
    anchors.rightMargin: Style.space(12)
    spacing: Style.space(5)
  }
}
