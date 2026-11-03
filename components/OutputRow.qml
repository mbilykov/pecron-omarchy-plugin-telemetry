import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../Model.js" as Model

// One output with its reading, an AC load bar, and the switch. The whole row
// takes the click, like Toggle.
BorderSurface {
  id: row
  required property Theme theme
  required property var station
  property string output: ""
  property bool hasCursor: false

  readonly property color fg: theme.foreground
  readonly property var telemetry: station.telemetry
  readonly property bool hot: hasCursor || rowMouse.containsMouse
  readonly property bool confirming: station.confirmOutput === output
  readonly property color warning: theme.warning
  readonly property bool showLoad: output === "ac" && station.isOn("ac") && station.pendingOutput === ""
    && !confirming && Model.loadPercent(telemetry) !== null

  // Every row is as tall as one with its second line, the load bar or the
  // confirm prompt, so AC and DC match and no row jumps when it changes.
  implicitHeight: titleRow.implicitHeight + rowContent.spacing
    + Math.max(loadText.implicitHeight, confirmLine.implicitHeight) + Style.space(20)
  radius: Style.cornerRadius
  opacity: station.online ? 1 : 0.5
  color: confirming ? Qt.rgba(warning.r, warning.g, warning.b, 0.12) : Style.controlFill(false, hot, fg, Commons.Color.accent)
  borderSpec: Border.controlSpec(hot ? "hover-cursor" : "normal", fg, Commons.Color.accent)

  Behavior on color { ColorAnimation { duration: 100 } }

  Column {
    id: rowContent
    anchors.left: parent.left
    anchors.right: rowSwitch.left
    anchors.leftMargin: Style.space(12)
    anchors.rightMargin: Style.space(14)
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(6)

    Row {
      id: titleRow
      spacing: Style.space(10)

      Text {
        id: rowLabel
        textFormat: Text.PlainText
        text: row.output.toUpperCase()
        color: row.fg
        font.family: row.theme.fontFamily
        font.pixelSize: Style.font.title
        font.bold: true
      }

      Text {
        anchors.baseline: rowLabel.baseline
        visible: row.station.online && row.station.isOn(row.output) && row.station.pendingOutput !== row.output
        textFormat: Text.PlainText
        text: Model.watts(row.telemetry[row.output + "_out_w"])
        color: row.fg
        font.family: row.theme.fontFamily
        font.pixelSize: Style.font.title
        font.bold: true
      }

      Text {
        anchors.baseline: rowLabel.baseline
        textFormat: Text.PlainText
        text: row.station.online ? row.station.outputDetail(row.output) : "Unavailable"
        color: row.fg
        opacity: 0.6
        font.family: row.theme.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }

    // Waiting for the second click to turn the output off.
    Text {
      id: confirmLine
      visible: row.confirming
      width: parent.width
      textFormat: Text.PlainText
      // The seconds left to click again follow the prompt.
      text: String.fromCodePoint(0xF0026) + "  " + row.station.confirmText(row.output) // alert
        + " (" + row.station.confirmSecondsLeft + " sec)"
      color: row.warning
      font.family: row.theme.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      elide: Text.ElideRight
    }

    Row {
      visible: row.showLoad
      width: parent.width
      spacing: Style.space(12)

      Rectangle {
        width: parent.width - loadText.width - parent.spacing
        height: Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        color: row.theme.faint

        Rectangle {
          height: parent.height
          width: parent.width * (Model.loadPercent(row.telemetry) || 0) / 100
          color: row.fg
          Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        }
      }

      Text {
        id: loadText
        textFormat: Text.PlainText
        text: Model.loadPercent(row.telemetry) + "% of " + Model.watts(row.telemetry.rated_w)
        color: row.fg
        opacity: 0.6
        font.family: row.theme.fontFamily
        font.pixelSize: Style.font.caption
      }
    }
  }

  ToggleSwitch {
    id: rowSwitch
    anchors.right: parent.right
    anchors.rightMargin: Style.space(12)
    anchors.verticalCenter: parent.verticalCenter
    checked: row.station.isOn(row.output)
    busy: row.station.pendingOutput === row.output
    foreground: row.fg
    interactive: false
  }

  Rectangle {
    anchors.fill: parent
    visible: row.confirming
    color: "transparent"
    radius: row.radius
    border.width: Math.max(1, Style.space(2))
    border.color: row.warning
  }

  MouseArea {
    id: rowMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: row.station.requestToggle(row.output)
  }
}
