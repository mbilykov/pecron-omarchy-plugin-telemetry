pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons

// Checkbox row with a hint and a live sample of the value.
Item {
  id: check
  required property Theme theme
  property string label: ""
  property string hint: ""
  property string sample: ""
  property bool checked: false
  property bool last: false
  // Wrap a long hint onto more lines instead of cutting it short.
  property bool wrapHint: false
  // Room kept clear on the right for a control laid over the row.
  property real trailing: 0
  // A stop of the panel's keyboard cursor, unless a row around it is one.
  property bool keyStop: true
  readonly property real keyRingX: Style.space(6)
  signal toggled()
  function keyActivate() { toggled() }

  readonly property color fg: theme.foreground

  implicitHeight: checkLabels.implicitHeight + Style.space(14)

  Rectangle {
    id: checkBox
    width: Style.space(14)
    height: width
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    color: check.checked ? check.fg : "transparent"
    border.width: 1
    border.color: check.checked ? check.fg : Qt.rgba(check.fg.r, check.fg.g, check.fg.b, 0.45)

    Text {
      anchors.centerIn: parent
      visible: check.checked
      textFormat: Text.PlainText
      text: String.fromCodePoint(0xF012C) // check
      color: Commons.Color.popups.background
      font.family: check.theme.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  Column {
    id: checkLabels
    anchors.left: checkBox.right
    anchors.leftMargin: Style.space(12)
    anchors.right: checkSample.left
    anchors.rightMargin: Style.space(10)
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(2)

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: check.label
      color: check.fg
      font.family: check.theme.fontFamily
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: check.hint
      color: check.fg
      opacity: 0.6
      font.family: check.theme.fontFamily
      font.pixelSize: Style.font.caption
      elide: check.wrapHint ? Text.ElideNone : Text.ElideRight
      wrapMode: check.wrapHint ? Text.Wrap : Text.NoWrap
    }
  }

  Text {
    id: checkSample
    anchors.right: parent.right
    anchors.rightMargin: check.trailing
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: check.sample
    color: check.fg
    opacity: check.checked ? 1 : 0.6
    font.family: check.theme.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  Rectangle {
    visible: !check.last
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: 1
    color: Qt.rgba(check.fg.r, check.fg.g, check.fg.b, 0.08)
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: check.toggled()
  }
}
