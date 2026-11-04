import QtQuick
import qs.Commons
import qs.Commons as Commons

// Boxed notice in the accent colour: an icon, a bold title and a line of
// detail, for something worth acting on that is not an error.
Rectangle {
  id: banner
  required property Theme theme
  property string title: ""
  property string text: ""
  property int icon: 0xF0026 // alert

  readonly property color accent: Commons.Color.accent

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
    anchors.right: parent.right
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
}
