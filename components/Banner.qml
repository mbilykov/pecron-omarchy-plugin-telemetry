pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The panel's one way to tell the user something: a boxed notice with an
// icon, a bold title and lines of detail. With actionText it gets a button
// on the right. Every message goes through it, so they all look alike.
//
// level sets the colour and the icon:
//   "error"   red, alert-octagon: something failed or the station is wrong
//   "warning" orange, alert: fine for now, but worth acting on soon
//   "notice"  the accent, information: a state that needs a step from you
// A bridge error goes in as `notice: Model.errorNotice(theme.strings, text)`.
Rectangle {
  id: banner
  required property Theme theme
  property string level: "notice"
  property string title: notice ? notice.title : ""
  property string text: notice ? notice.text : ""
  // { title, text }, as Model.errorNotice and Model.faultNotice give.
  property var notice: null
  property int icon: level === "error" ? 0xF0029 // alert-octagon
    : level === "warning" ? 0xF0026 // alert
    : 0xF02FC // information
  property string actionText: ""
  property bool actionEnabled: true
  signal actionClicked()

  readonly property color accent: level === "error" ? theme.error
    : level === "warning" ? theme.warning
    : Commons.Color.accent

  implicitHeight: bannerText.implicitHeight + Style.space(24)
  color: Qt.rgba(accent.r, accent.g, accent.b, 0.1)
  border.width: 1
  border.color: accent

  Text {
    id: bannerIcon
    anchors.left: parent.left
    anchors.leftMargin: Style.space(14)
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: String.fromCodePoint(banner.icon)
    color: banner.theme.foreground
    font.family: banner.theme.fontFamily
    font.pixelSize: Style.font.iconLarge
  }

  Column {
    id: bannerText
    anchors.left: bannerIcon.right
    anchors.leftMargin: Style.space(14)
    anchors.right: actionButton.visible ? actionButton.left : parent.right
    anchors.rightMargin: Style.space(14)
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(3)

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: banner.title
      color: banner.theme.foreground
      font.family: banner.theme.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      wrapMode: Text.Wrap
    }

    Text {
      width: parent.width
      visible: banner.text !== ""
      textFormat: Text.PlainText
      text: banner.text
      color: banner.theme.foreground
      opacity: 0.75
      font.family: banner.theme.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.Wrap
    }
  }

  Button {
    id: actionButton
    visible: banner.actionText !== ""
    anchors.right: parent.right
    anchors.rightMargin: Style.space(14)
    anchors.verticalCenter: parent.verticalCenter
    text: banner.actionText
    bordered: true
    enabled: banner.actionEnabled
    readonly property bool keyStop: true
    foreground: banner.theme.foreground
    fontFamily: banner.theme.fontFamily
    onClicked: banner.actionClicked()
  }
}
