pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons

// Selectable tile: a layout option or a unit.
Rectangle {
  id: choice
  required property Theme theme
  property string name: ""
  property string hint: ""
  property bool selected: false
  property bool centered: false
  // Under the panel's keyboard cursor; see KeyCursor.
  property bool hasCursor: false
  readonly property bool keyStop: true
  signal picked()
  function keyActivate() { picked() }

  readonly property color accent: Commons.Color.accent
  readonly property color fg: theme.foreground

  implicitHeight: choiceText.implicitHeight + Style.space(hint === "" ? 14 : 16)
  color: selected ? Qt.rgba(accent.r, accent.g, accent.b, 0.12)
    : Qt.rgba(fg.r, fg.g, fg.b, choiceMouse.containsMouse || hasCursor ? 0.08 : 0.04)
  border.width: 1
  border.color: selected ? accent : theme.border

  Column {
    id: choiceText
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.space(10)
    anchors.rightMargin: Style.space(10)
    spacing: Style.space(2)

    Text {
      width: parent.width
      horizontalAlignment: choice.centered ? Text.AlignHCenter : Text.AlignLeft
      textFormat: Text.PlainText
      text: choice.name
      color: choice.fg
      font.family: choice.theme.fontFamily
      font.pixelSize: Style.font.body
      font.bold: true
      elide: Text.ElideRight
    }

    Text {
      visible: choice.hint !== ""
      width: parent.width
      textFormat: Text.PlainText
      text: choice.hint
      color: choice.fg
      opacity: 0.6
      font.family: choice.theme.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
  }

  MouseArea {
    id: choiceMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: choice.picked()
  }
}
