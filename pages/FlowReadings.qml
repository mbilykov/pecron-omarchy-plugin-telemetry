pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Ui
import "../components"
import "../Model.js" as Model

// Layout B1, "Flow": where the power comes from and where it goes. Sources
// on the left, the battery in the middle, the outlets on the right, linked
// where power flows; then the power balance, the output switches, and the
// blocks shared with A2, drawn as cards.
Column {
  id: page
  required property Theme theme
  required property var station
  // Mains standard from the settings.
  property string grid: Model.DEFAULT_GRID
  // Ids of blocks the settings hide; see Model.PANEL_BLOCKS.
  property var hiddenBlocks: []
  // Ids of the blocks left open; see Model.openBlocks.
  property var openBlocks: Model.DEFAULT_OPEN_BLOCKS
  signal settingsRequested()
  // A block was opened or folded, for the settings to keep.
  signal blockFolded(string id, bool open)
  // A span was picked on the chart, for the settings to keep.
  signal chartSpanPicked(string id)
  // A folding block opened: the panel scrolls it into view.
  signal revealRequested(Item item)

  readonly property var telemetry: station.telemetry
  // The widget's Strings: tr.t(key) is text in the user's language.
  readonly property var tr: theme.strings
  readonly property color fg: theme.foreground
  readonly property real dimmed: station.online ? 1 : 0.5
  readonly property bool live: station.online
  readonly property bool acIn: live && telemetry.ac_in_w > 0
  readonly property bool pvIn: live && telemetry.dc_in_w > 0
  readonly property bool acOut: live && station.isOn("ac")
  readonly property bool dcOut: live && station.isOn("dc")
  // In bypass the outlets run straight from the grid and the station reads
  // no output power, so AC OUT says so in place of the watts, as A2 does.
  readonly property bool acBypass: acOut && Model.isBypass(telemetry)
  // The flow's widths: sources and outlets, the links, the battery between.
  readonly property real sideWidth: Math.round(width * 0.26)
  readonly property real linkWidth: Math.round(width * 0.065)
  readonly property real nodeGap: Style.space(12)

  spacing: Style.space(16)

  // Header: icon, name and state; connection; settings.
  Item {
    width: parent.width
    implicitHeight: Math.max(headerLabels.implicitHeight, settingsButton.implicitHeight)

    Text {
      id: headerIcon
      textFormat: Text.PlainText
      text: Model.icon(page.telemetry.state, page.station.online, page.station.storeIssue)
      color: page.fg
      font.family: page.theme.fontFamily
      font.pixelSize: Style.font.iconLarge
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
    }

    Column {
      id: headerLabels
      anchors.left: headerIcon.right
      anchors.leftMargin: Style.space(10)
      anchors.right: headerLink.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(4)

      Text {
        textFormat: Text.PlainText
        text: page.telemetry.name || "Pecron"
        color: page.fg
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.title
        font.bold: true
        elide: Text.ElideRight
        width: parent.width
      }

      Text {
        textFormat: Text.PlainText
        text: Model.stateArrow(page.telemetry.state, page.station.online)
          + Model.stateLabel(page.tr, page.telemetry.state, page.station.online, page.station.storeIssue).toUpperCase()
        color: page.fg
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.4
        elide: Text.ElideRight
        width: parent.width
      }
    }

    LinkStatus {
      id: headerLink
      anchors.right: linkDivider.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      theme: page.theme
      station: page.station
    }

    Rectangle {
      id: linkDivider
      anchors.right: settingsButton.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      width: 1
      height: Style.space(20)
      color: Qt.rgba(page.fg.r, page.fg.g, page.fg.b, 0.2)
    }

    Button {
      id: settingsButton
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      iconText: String.fromCodePoint(0xF0493) // cog
      bordered: true
      foreground: page.fg
      fontFamily: page.theme.fontFamily
      tooltipText: page.tr.t("common.settings")
      readonly property bool keyStop: true
      onClicked: page.settingsRequested()
    }
  }

  Notices {
    width: parent.width
    theme: page.theme
    station: page.station
  }

  // The flow: sources, links in, the battery, links out, outlets.
  Row {
    width: parent.width
    opacity: page.dimmed

    Column {
      width: page.sideWidth
      spacing: page.nodeGap

      FlowNode {
        id: acInNode
        width: parent.width
        theme: page.theme
        caption: page.tr.t("flow.acIn")
        icon: 0xF06A5 // power-plug
        value: Model.watts(page.tr, page.telemetry.ac_in_w)
        active: page.acIn
      }

      FlowNode {
        width: parent.width
        theme: page.theme
        caption: page.tr.t("flow.pvIn")
        icon: 0xF0A72 // solar-power
        value: Model.watts(page.tr, page.telemetry.dc_in_w)
        active: page.pvIn
      }
    }

    Column {
      width: page.linkWidth
      spacing: page.nodeGap
      FlowLink { width: parent.width; height: acInNode.height; theme: page.theme; active: page.acIn }
      FlowLink { width: parent.width; height: acInNode.height; theme: page.theme; active: page.pvIn }
    }

    // The battery: its power, charge, and pack readings.
    Rectangle {
      width: parent.width - 2 * (page.sideWidth + page.linkWidth)
      height: acInNode.height * 2 + page.nodeGap
      color: Qt.rgba(page.fg.r, page.fg.g, page.fg.b, 0.04)
      border.width: 1
      border.color: page.theme.border

      // Caption on top, pack readings at the bottom, charge between.
      Column {
        id: batteryColumn
        anchors.fill: parent
        anchors.margins: Style.space(12)
        spacing: Math.max(Style.space(6), (height - batteryCaption.implicitHeight - socRow.implicitHeight
          - Style.space(5) - packVoltage.implicitHeight) / 3)

        Item {
          width: parent.width
          implicitHeight: batteryCaption.implicitHeight

          Text {
            id: batteryCaption
            textFormat: Text.PlainText
            text: page.tr.t("battery.title")
            color: page.fg
            opacity: 0.6
            font.family: page.theme.fontFamily
            font.pixelSize: Style.font.caption
            font.letterSpacing: 1.4
          }

          Text {
            anchors.right: parent.right
            textFormat: Text.PlainText
            text: Model.signed(page.tr, page.telemetry.battery_w) + " " + Model.unitLabel(page.tr, "W")
            color: page.fg
            opacity: 0.6
            font.family: page.theme.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        // Charge on the left, the time to empty or to full on the right,
        // as in layout A2.
        Item {
          id: socRow
          readonly property real figures: Math.max(chargeColumn.implicitHeight, timeColumn.implicitHeight)
          width: parent.width
          implicitHeight: socRow.figures + Style.space(3) + etaText.implicitHeight

          Column {
            id: chargeColumn
            spacing: Style.space(3)

            // The card is the battery's, so the charge needs no caption; an
            // empty one keeps it level with the time.
            Caption { theme: page.theme; text: " " }

            BigFigure {
              theme: page.theme
              numberSize: page.theme.boxFigureSize
              unitSize: Style.font.body
              parts: Model.isNumber(page.telemetry.soc) ? [{ value: page.telemetry.soc, unit: "%" }] : []
            }
          }

          Column {
            id: timeColumn
            anchors.right: parent.right
            spacing: Style.space(3)

            Caption {
              anchors.right: parent.right
              theme: page.theme
              text: Model.timeLabel(page.tr, page.telemetry.state).toUpperCase()
            }

            BigFigure {
              anchors.right: parent.right
              theme: page.theme
              numberSize: page.theme.boxFigureSize
              unitSize: Style.font.body
              parts: Model.durationParts(page.tr, page.telemetry.minutes, page.telemetry.minutes_estimated)
            }
          }

          // Under the time, as wide as the card: in the time's column it
          // would widen it past the card's left edge.
          Text {
            id: etaText
            y: socRow.figures + Style.space(3)
            width: parent.width
            horizontalAlignment: Text.AlignRight
            textFormat: Text.PlainText
            text: Model.etaLabel(page.tr, page.telemetry, page.station.now)
            color: page.fg
            opacity: 0.6
            font.family: page.theme.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }
        }

        Rectangle {
          width: parent.width
          height: Style.space(5)
          color: page.theme.faint

          Rectangle {
            height: parent.height
            width: parent.width * Math.max(0, Math.min(100, page.telemetry.soc || 0)) / 100
            color: page.fg
            Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
          }
        }

        Item {
          width: parent.width
          implicitHeight: packVoltage.implicitHeight

          Text {
            id: packVoltage
            textFormat: Text.PlainText
            text: Model.unit(page.tr, page.telemetry.voltage, "V")
            color: page.fg
            font.family: page.theme.fontFamily
            font.pixelSize: Style.font.caption
          }

          // Midway between its neighbours, which keeps clear of both as
          // their widths change.
          Text {
            x: Math.round((packVoltage.width + packTemp.x - width) / 2)
            textFormat: Text.PlainText
            text: Model.signed(page.tr, page.telemetry.current) + " " + Model.unitLabel(page.tr, "A")
            color: page.fg
            font.family: page.theme.fontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            id: packTemp
            anchors.right: parent.right
            textFormat: Text.PlainText
            text: Model.temperature(page.tr, page.telemetry.temperature, page.station.temperatureUnit)
            color: page.fg
            font.family: page.theme.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }

    Column {
      width: page.linkWidth
      spacing: page.nodeGap
      FlowLink { width: parent.width; height: acInNode.height; theme: page.theme; active: page.acOut }
      FlowLink { width: parent.width; height: acInNode.height; theme: page.theme; active: page.dcOut }
    }

    Column {
      width: page.sideWidth
      spacing: page.nodeGap

      FlowNode {
        width: parent.width
        height: acInNode.height
        theme: page.theme
        caption: page.tr.t("flow.acOut")
        icon: 0xF07E7 // power-socket-eu
        value: !page.acOut ? page.tr.t("output.off") : page.acBypass ? page.tr.t("output.bypass") : Model.watts(page.tr, page.telemetry.ac_out_w)
        detail: page.acOut ? Model.unit(page.tr, page.telemetry.ac_out_v, "V") + " · " + Model.unit(page.tr, page.telemetry.ac_out_hz, "Hz") : ""
        active: page.acOut
      }

      FlowNode {
        width: parent.width
        height: acInNode.height
        theme: page.theme
        caption: page.tr.t("flow.dcOut")
        icon: 0xF095C // current-dc
        value: page.dcOut ? Model.watts(page.tr, page.telemetry.dc_out_w) : page.tr.t("output.off")
        active: page.dcOut
      }
    }
  }

  // The power balance: input + battery = output + losses.
  Rectangle {
    width: parent.width
    height: balanceRow.implicitHeight
    color: "transparent"
    border.width: 1
    border.color: page.theme.faint
    opacity: page.dimmed

    Row {
      id: balanceRow
      width: parent.width

      Repeater {
        model: Model.powerBalance(page.tr, page.telemetry)

        Item {
          id: balance
          required property var modelData
          required property int index
          width: balanceRow.width / 4
          implicitHeight: balanceCell.implicitHeight + Style.space(20)

          Rectangle {
            visible: balance.index > 0
            width: 1
            height: parent.height
            color: page.theme.faint
          }

          Column {
            id: balanceCell
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Style.space(12)
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: balance.modelData.label
              color: page.fg
              opacity: 0.6
              font.family: page.theme.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 1.4
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: Model.isNumber(balance.modelData.w) ? Model.signed(page.tr, balance.modelData.w) + " " + Model.unitLabel(page.tr, "W") : "—"
              color: page.fg
              opacity: balance.modelData.w ? 1 : 0.55
              font.family: page.theme.fontFamily
              font.pixelSize: Style.font.body
              font.bold: true
              elide: Text.ElideRight
            }
          }
        }
      }
    }
  }

  // Temperatures some models give besides the pack's, in the balance's
  // style; none for most.
  Rectangle {
    id: tempBox
    readonly property var rows: Model.temperatureRows(page.tr, page.telemetry, page.station.temperatureUnit)
    visible: rows.length > 0
    width: parent.width
    height: tempRow.implicitHeight
    color: "transparent"
    border.width: 1
    border.color: page.theme.faint
    opacity: page.dimmed

    Row {
      id: tempRow
      width: parent.width

      Repeater {
        model: tempBox.rows

        Item {
          id: tempCell
          required property var modelData
          required property int index
          width: tempRow.width / tempBox.rows.length
          implicitHeight: tempColumn.implicitHeight + Style.space(20)

          Rectangle {
            visible: tempCell.index > 0
            width: 1
            height: parent.height
            color: page.theme.faint
          }

          Column {
            id: tempColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Style.space(12)
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: tempCell.modelData.label.toUpperCase()
              color: page.fg
              opacity: 0.6
              font.family: page.theme.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 1.4
              elide: Text.ElideRight
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: tempCell.modelData.value
              color: page.fg
              font.family: page.theme.fontFamily
              font.pixelSize: Style.font.body
              font.bold: true
              elide: Text.ElideRight
            }
          }
        }
      }
    }
  }

  // The output switches, side by side.
  Row {
    id: toggleRow
    width: parent.width
    spacing: Style.space(12)
    // The two cards match, whichever has the longer state line.
    readonly property real tallest: {
      var most = 0
      for (let i = 0; i < children.length; i++) most = Math.max(most, children[i].implicitHeight || 0)
      return most
    }

    Repeater {
      model: page.station.outputs

      OutputToggle {
        required property string modelData
        required property int index
        width: (toggleRow.width - toggleRow.spacing * (page.station.outputs.length - 1)) / page.station.outputs.length
        height: toggleRow.tallest
        theme: page.theme
        station: page.station
        output: modelData
        grid: page.grid
        // The keyboard cursor starts on the first switch.
        readonly property bool keyHome: index === 0
      }
    }
  }

  ChargeChart {
    id: chargeChart
    visible: page.hiddenBlocks.indexOf("chart") < 0
    variant: "card"
    width: parent.width
    theme: page.theme
    station: page.station
    onSpanPicked: id => page.chartSpanPicked(id)
    expanded: page.openBlocks.indexOf("chart") >= 0
    onExpandedChanged: {
      page.blockFolded("chart", expanded)
      if (expanded) page.revealRequested(chargeChart)
    }
  }

  StationStats {
    id: stationStats
    visible: page.hiddenBlocks.indexOf("stats") < 0
    variant: "card"
    width: parent.width
    theme: page.theme
    station: page.station
    expanded: page.openBlocks.indexOf("stats") >= 0
    onExpandedChanged: {
      page.blockFolded("stats", expanded)
      if (expanded) page.revealRequested(stationStats)
    }
  }

  StationSettings {
    id: stationSettings
    visible: page.hiddenBlocks.indexOf("station_settings") < 0
    variant: "card"
    width: parent.width
    theme: page.theme
    station: page.station
    expanded: page.openBlocks.indexOf("station_settings") >= 0
    onExpandedChanged: {
      page.blockFolded("station_settings", expanded)
      if (expanded) page.revealRequested(stationSettings)
    }
  }
}
