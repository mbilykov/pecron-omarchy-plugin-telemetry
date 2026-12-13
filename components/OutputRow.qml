pragma ComponentBehavior: Bound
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
  readonly property bool keyStop: true
  function keyActivate() { station.requestToggle(output) }
  // Mains standard from the settings, for the bypass voltage warning.
  property string grid: Model.DEFAULT_GRID

  readonly property color fg: theme.foreground
  readonly property var telemetry: station.telemetry
  readonly property bool hot: hasCursor || rowMouse.containsMouse
  readonly property bool confirming: station.confirmOutput === output
  readonly property color warning: theme.warning
  // In bypass the outlets run from the grid and the station reads no load,
  // so a note about the grid takes the load bar's place.
  readonly property bool bypass: output === "ac" && station.isOn("ac") && Model.isBypass(telemetry)
  readonly property bool gridFault: bypass && Model.gridFault(telemetry, grid) !== ""
  // This row is neither switching nor asking to confirm. Another output
  // switching leaves it alone, as its own state has not changed.
  readonly property bool idle: !station.switching(output) && !confirming
  // A live output wears a tint so it reads as on at a glance: green as the
  // bar shows charging, or cyan in bypass, where the grid feeds the outlets.
  readonly property bool active: station.switchable && station.isOn(output) && idle
  readonly property color tint: bypass ? theme.passThrough : theme.positive
  readonly property bool showLoad: output === "ac" && station.isOn("ac") && idle && !bypass
    && Model.loadPercent(telemetry) !== null

  // Every row is as tall as one with its second line, the load bar, the
  // bypass note or the confirm prompt, so AC and DC match and no row jumps.
  implicitHeight: titleRow.implicitHeight + rowContent.spacing
    + Math.max(loadText.implicitHeight, confirmLine.implicitHeight, bypassLine.implicitHeight)
    + Style.space(20)
  radius: Style.cornerRadius
  opacity: station.switchable ? 1 : 0.5
  color: confirming ? Qt.rgba(warning.r, warning.g, warning.b, 0.12)
    : active ? Qt.rgba(tint.r, tint.g, tint.b, hot ? 0.16 : 0.09)
    : Style.controlFill(false, hot, fg, Commons.Color.accent)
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
        color: row.active ? row.tint : row.fg
        font.family: row.theme.fontFamily
        font.pixelSize: Style.font.title
        font.bold: true
      }

      Text {
        anchors.baseline: rowLabel.baseline
        // Hidden in bypass, where the station measures no output power.
        visible: row.station.switchable && row.station.isOn(row.output) && !row.station.switching(row.output)
          && !row.bypass
        textFormat: Text.PlainText
        text: Model.watts(row.theme.strings, row.telemetry[row.output + "_out_w"])
        color: row.fg
        font.family: row.theme.fontFamily
        font.pixelSize: Style.font.title
        font.bold: true
      }

      // Bypass gets its own badge, so it does not read as a plain detail.
      Rectangle {
        visible: row.bypass && row.station.switchable
        anchors.verticalCenter: rowLabel.verticalCenter
        width: badgeText.implicitWidth + Style.space(12)
        height: badgeText.implicitHeight + Style.space(4)
        radius: Style.cornerRadius > 0 ? height / 2 : 0
        color: Qt.rgba(row.tint.r, row.tint.g, row.tint.b, 0.2)
        border.width: 1
        border.color: row.tint

        Text {
          id: badgeText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: String.fromCodePoint(0xF06A5) + " " + row.theme.strings.t("output.bypass").toUpperCase() // power-plug
          color: row.tint
          font.family: row.theme.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }

      Text {
        anchors.baseline: rowLabel.baseline
        textFormat: Text.PlainText
        text: row.station.switchable ? row.station.outputDetail(row.output) : row.theme.strings.t("common.unavailable")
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
      text: String.fromCodePoint(0xF0026) + "  " // alert
        + row.theme.strings.t("output.confirmSeconds", row.station.confirmText(row.output), row.station.confirmSecondsLeft)
      color: row.warning
      font.family: row.theme.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      elide: Text.ElideRight
    }

    Text {
      id: bypassLine
      visible: row.bypass && row.idle
      width: parent.width
      textFormat: Text.PlainText
      text: (row.gridFault ? String.fromCodePoint(0xF0026) + "  " : "") // alert
        + Model.bypassNotice(row.theme.strings, row.telemetry, row.grid)
      color: row.gridFault ? row.warning : row.tint
      opacity: row.gridFault ? 1 : 0.85
      font.family: row.theme.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: row.gridFault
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
        text: row.theme.strings.t("output.loadOf", Model.loadPercent(row.telemetry), Model.watts(row.theme.strings, row.telemetry.rated_w))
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
    busy: row.station.switching(row.output)
    foreground: row.fg
    accent: row.active ? row.tint : Commons.Color.accent
    interactive: false
  }

  // The tinted edge of a live output; under the cursor the shell's own
  // hover border shows instead.
  Rectangle {
    anchors.fill: parent
    visible: row.active && !row.hot
    color: "transparent"
    radius: row.radius
    border.width: 1
    border.color: Qt.rgba(row.tint.r, row.tint.g, row.tint.b, 0.7)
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
