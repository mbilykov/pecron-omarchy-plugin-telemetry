pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Ui
import "../Model.js" as Model

// How the latest reading arrived and how old it is: the transport's icon,
// the cloud requests used today while on the cloud, and the age. Hovering
// it names the transport.
Item {
  id: link
  required property Theme theme
  required property var station

  readonly property color fg: theme.foreground
  readonly property var cloudUsage: Model.cloudUsage(station.telemetry)

  implicitWidth: linkRow.implicitWidth
  implicitHeight: linkRow.implicitHeight

  Row {
    id: linkRow
    spacing: Style.space(6)

    Text {
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: Model.linkIcon(link.station.telemetry.transport, link.station.online)
      color: link.fg
      opacity: link.station.online ? 1 : 0.6
      font.family: link.theme.fontFamily
      font.pixelSize: Style.font.body
    }

    // Cloud requests made today, of the daily limit, then a separator.
    Row {
      anchors.verticalCenter: parent.verticalCenter
      visible: link.cloudUsage !== null
      spacing: Style.space(6)

      Row {
        Text {
          textFormat: Text.PlainText
          text: link.cloudUsage ? String(link.cloudUsage.used) : ""
          color: link.fg
          font.family: link.theme.fontFamily
          font.pixelSize: Style.font.caption
        }

        Text {
          textFormat: Text.PlainText
          text: link.cloudUsage ? "/" + link.cloudUsage.limit : ""
          color: link.fg
          opacity: 0.6
          font.family: link.theme.fontFamily
          font.pixelSize: Style.font.caption
        }
      }

      Text {
        textFormat: Text.PlainText
        text: "·"
        color: link.fg
        opacity: 0.45
        font.family: link.theme.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    Text {
      id: ageText
      anchors.verticalCenter: parent.verticalCenter
      // Room for the widest usual age, so the block keeps its width as the
      // seconds tick and the icon before it stays put.
      width: Math.max(implicitWidth, ageRoom.width)
      textFormat: Text.PlainText
      text: Model.shortAge(link.theme.strings, link.station.updatedAt, link.station.now)
      color: link.fg
      opacity: 0.6
      font.family: link.theme.fontFamily
      font.pixelSize: Style.font.caption
    }

    TextMetrics {
      id: ageRoom
      font: ageText.font
      text: link.theme.strings.t("age.seconds", "00")
    }
  }

  MouseArea {
    id: linkHover
    anchors.fill: parent
    hoverEnabled: true

    PanelToolTip {
      visible: linkHover.containsMouse
      text: Model.linkTooltip(link.theme.strings, link.station.telemetry.transport, link.station.online, link.station.updatedAt, link.station.now,
        link.cloudUsage, link.station.errorText)
    }
  }
}
