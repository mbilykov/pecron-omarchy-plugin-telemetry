pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../Model.js" as Model

// One output's switch in layout B1, half the page wide: its name, a line on
// its state, and the switch. Turning it off asks for a second click as in
// OutputRow, and the whole card takes the click.
Rectangle {
  id: card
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
  readonly property bool hot: hasCursor || cardMouse.containsMouse
  readonly property bool confirming: station.confirmOutput === output
  readonly property color warning: theme.warning
  readonly property bool bypass: output === "ac" && station.isOn("ac") && Model.isBypass(telemetry)
  readonly property bool gridFault: bypass && Model.gridFault(telemetry, grid) !== ""
  readonly property bool active: station.switchable && station.isOn(output) && !confirming
    && !station.switching(output)
  // Green when live, cyan in bypass, as in OutputRow.
  readonly property color tint: bypass ? theme.passThrough : theme.positive
  readonly property bool alert: confirming || (gridFault && !station.switching(output))

  // The state line: the prompt while confirming, else what the output does.
  readonly property string detail: {
    var S = theme.strings
    if (!station.switchable) return S.t("common.unavailable")
    if (confirming) return S.t("output.confirmSeconds", station.confirmText(output), station.confirmSecondsLeft)
    if (station.switching(output)) return S.t("output.switching")
    if (!station.isOn(output)) return S.t("output.off")
    if (bypass) return Model.bypassNotice(S, telemetry, grid)
    if (output === "ac") {
      let load = Model.loadPercent(telemetry)
      return load === null ? S.t("output.on") : S.t("output.onLoad", load)
    }
    return S.t("output.onPower", Model.watts(S, telemetry.dc_out_w))
  }

  implicitHeight: Math.max(cardText.implicitHeight, cardSwitch.implicitHeight) + Style.space(24)
  opacity: station.switchable ? 1 : 0.5
  color: confirming ? Qt.rgba(warning.r, warning.g, warning.b, 0.12)
    : active ? Qt.rgba(tint.r, tint.g, tint.b, hot ? 0.16 : 0.09)
    : Qt.rgba(fg.r, fg.g, fg.b, hot ? 0.08 : 0.04)
  border.width: confirming ? Math.max(1, Style.space(2)) : 1
  border.color: confirming ? warning : hot ? Commons.Color.accent
    : active ? Qt.rgba(tint.r, tint.g, tint.b, 0.7) : theme.border

  Behavior on color { ColorAnimation { duration: 100 } }

  Column {
    id: cardText
    anchors.left: parent.left
    anchors.right: cardSwitch.left
    anchors.leftMargin: Style.space(14)
    anchors.rightMargin: Style.space(12)
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(4)

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: card.theme.strings.t("output.title", card.output.toUpperCase())
      color: card.active ? card.tint : card.fg
      font.family: card.theme.fontFamily
      font.pixelSize: Style.font.body
      font.bold: true
      elide: Text.ElideRight
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: (card.alert ? String.fromCodePoint(0xF0026) + "  " : "") + card.detail // alert
      color: card.alert ? card.warning : card.bypass && card.active ? card.tint : card.fg
      opacity: card.alert ? 1 : card.bypass && card.active ? 0.85 : 0.6
      font.family: card.theme.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: card.alert
      wrapMode: Text.Wrap
    }
  }

  ToggleSwitch {
    id: cardSwitch
    anchors.right: parent.right
    anchors.rightMargin: Style.space(12)
    anchors.verticalCenter: parent.verticalCenter
    checked: card.station.isOn(card.output)
    busy: card.station.switching(card.output)
    foreground: card.fg
    accent: card.active ? card.tint : Commons.Color.accent
    interactive: false
  }

  MouseArea {
    id: cardMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: card.station.requestToggle(card.output)
  }
}
