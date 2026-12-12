pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Ui
import "../components"
import "../Model.js" as Model

// Layout A2, "Battery first": charge and time left up top, then battery,
// input and output groups, then the output switches.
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

  spacing: Style.space(14)

  // Header: icon, name and state, data age, settings.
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
      anchors.right: headerAge.left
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

    // Connection: how the latest reading arrived and how old it is.
    LinkStatus {
      id: headerAge
      anchors.right: headerDivider.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      theme: page.theme
      station: page.station
    }

    Rectangle {
      id: headerDivider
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

  // CHARGE and TIME LEFT.
  Item {
    width: parent.width
    implicitHeight: Math.max(chargeBlock.implicitHeight, timeBlock.implicitHeight)
    opacity: page.dimmed

    Column {
      id: chargeBlock
      anchors.left: parent.left
      anchors.bottom: parent.bottom
      spacing: Style.space(6)

      Caption { theme: page.theme; text: page.tr.t("battery.charge") }

      BigFigure {
        theme: page.theme
        parts: typeof page.telemetry.soc === "number" ? [{ value: page.telemetry.soc, unit: "%" }] : []
      }

      Text {
        textFormat: Text.PlainText
        text: Model.batteryFlow(page.tr, page.telemetry)
        color: page.fg
        opacity: 0.6
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }

    Column {
      id: timeBlock
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      spacing: Style.space(6)

      Caption {
        theme: page.theme
        anchors.right: parent.right
        text: Model.timeLabel(page.tr, page.telemetry.state).toUpperCase()
      }

      BigFigure {
        theme: page.theme
        anchors.right: parent.right
        parts: Model.durationParts(page.tr, page.telemetry.minutes, page.telemetry.minutes_estimated)
      }

      Text {
        anchors.right: parent.right
        textFormat: Text.PlainText
        text: Model.etaLabel(page.tr, page.telemetry, page.station.now)
        color: page.fg
        opacity: 0.6
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }
  }

  // Charge as 20 segments of 5 %.
  Row {
    id: segments
    width: parent.width
    spacing: Style.space(3)
    opacity: page.dimmed
    readonly property int filled: Math.round((page.telemetry.soc || 0) / 5)

    Repeater {
      model: 20

      Rectangle {
        required property int index
        width: (segments.width - segments.spacing * 19) / 20
        height: Style.space(7)
        color: index < segments.filled ? page.fg : page.theme.faint
        Behavior on color { ColorAnimation { duration: 200 } }
      }
    }
  }

  Box {
    theme: page.theme
    title: page.tr.t("battery.title")
    width: parent.width
    opacity: page.dimmed

    Row {
      width: parent.width

      Column {
        width: parent.width / 2
        rightPadding: Style.space(12)
        spacing: Style.space(8)

        Row {
          spacing: Style.space(8)

          Text {
            id: storedText
            textFormat: Text.PlainText
            text: Model.storedWh(page.telemetry) === null ? "—" : page.tr.num(Model.storedWh(page.telemetry))
            color: page.fg
            font.family: page.theme.fontFamily
            font.pixelSize: page.theme.boxFigureSize
            font.bold: true
          }

          Text {
            anchors.baseline: storedText.baseline
            textFormat: Text.PlainText
            text: "/ " + Model.unit(page.tr, page.telemetry.capacity_wh, "Wh")
            color: page.fg
            opacity: 0.6
            font.family: page.theme.fontFamily
            font.pixelSize: Style.font.body
          }
        }

        Column {
          width: parent.width - parent.rightPadding
          spacing: Style.space(6)
          InfoPair { theme: page.theme; label: page.tr.t("battery.capacity"); value: Model.unit(page.tr, page.telemetry.capacity_wh, "Wh") }
          InfoPair { theme: page.theme; label: page.tr.t("battery.used"); value: Model.unit(page.tr, Model.usedWh(page.telemetry), "Wh") }
          InfoPair { theme: page.theme; label: page.tr.t("battery.power"); value: Model.signed(page.tr, page.telemetry.battery_w) + " " + Model.unitLabel(page.tr, "W") }
        }
      }

      Rectangle {
        width: 1
        height: batteryRight.height
        anchors.bottom: parent.bottom
        color: page.theme.faint
      }

      Column {
        id: batteryRight
        readonly property real innerWidth: width - leftPadding
        width: parent.width / 2 - 1
        leftPadding: Style.space(12)
        spacing: Style.space(6)
        anchors.bottom: parent.bottom
        InfoPair { theme: page.theme; width: batteryRight.innerWidth; label: page.tr.t("battery.voltage"); value: Model.unit(page.tr, page.telemetry.voltage, "V") }
        InfoPair { theme: page.theme; width: batteryRight.innerWidth; label: page.tr.t("battery.current"); value: Model.unit(page.tr, page.telemetry.current, "A") }
        InfoPair { theme: page.theme; width: batteryRight.innerWidth; label: page.tr.t("battery.temp"); value: Model.temperature(page.tr, page.telemetry.temperature, page.station.temperatureUnit) }
      }
    }

    // Temperatures some models give besides the pack's; none for most.
    Repeater {
      model: Model.temperatureRows(page.tr, page.telemetry, page.station.temperatureUnit)

      InfoPair {
        required property var modelData
        theme: page.theme
        label: modelData.label
        value: modelData.value
      }
    }

    // Counted by the bridge in amp-hours over long runs of charge or
    // discharge; see track_capacity in pecron-bridge.
    InfoPair {
      theme: page.theme
      label: page.tr.t("battery.realCapacity")
      value: Model.measuredCapacity(page.tr, page.telemetry.measured_capacity)
    }

    // Once there is a figure, the runs behind it and the one going on.
    InfoPair {
      theme: page.theme
      visible: ((page.telemetry.measured_capacity || {}).measurements || 0) > 1
      label: page.tr.t("battery.lastMeasurement")
      value: Model.lastMeasured(page.tr, page.telemetry.measured_capacity)
    }

    InfoPair {
      theme: page.theme
      visible: ((page.telemetry.measured_capacity || {}).measurements || 0) > 1
      label: page.tr.t("battery.measurements")
      value: page.tr.num((page.telemetry.measured_capacity || {}).measurements || 0)
    }

    InfoPair {
      theme: page.theme
      visible: ((page.telemetry.measured_capacity || {}).measurements || 0) > 0
      label: page.tr.t("battery.newMeasurement")
      value: Model.measuringProgress(page.tr, page.telemetry.measured_capacity)
    }

    Repeater {
      model: page.telemetry.packs || []

      InfoPair {
        required property var modelData
        required property int index
        theme: page.theme
        label: page.tr.t("battery.pack", index + 1)
        value: Model.unit(page.tr, modelData.soc, "%") + " · " + Model.unit(page.tr, modelData.voltage, "V")
      }
    }
  }

  Row {
    width: parent.width
    spacing: Style.space(10)
    opacity: page.dimmed

    Box {
      id: inputBox
      theme: page.theme
      title: page.tr.t("io.input")
      width: (parent.width - parent.spacing) / 2
      height: Math.max(inputBox.implicitHeight, outputBox.implicitHeight)
      BoxFigure { theme: page.theme; text: Model.watts(page.tr, page.telemetry.input_w); dim: !(page.telemetry.input_w > 0) }
      InfoPair { theme: page.theme; label: "AC"; value: Model.watts(page.tr, page.telemetry.ac_in_w) }
      InfoPair { theme: page.theme; label: "PV"; value: Model.watts(page.tr, page.telemetry.dc_in_w) }
    }

    Box {
      id: outputBox
      theme: page.theme
      title: page.tr.t("io.output")
      width: (parent.width - parent.spacing) / 2
      height: inputBox.height
      BoxFigure { theme: page.theme; text: Model.watts(page.tr, page.telemetry.output_w); dim: !(page.telemetry.output_w > 0) }
      InfoPair { theme: page.theme; label: page.tr.t("io.load"); value: Model.unit(page.tr, Model.loadPercent(page.telemetry), "%") }
      InfoPair { theme: page.theme; label: page.tr.t("io.rated"); value: Model.watts(page.tr, page.telemetry.rated_w) }
      InfoPair { theme: page.theme; label: page.tr.t("io.loss"); value: Model.watts(page.tr, Model.lossW(page.telemetry)) }
    }
  }

  Column {
    // A station with no switch the panel can use, such as a battery pack.
    visible: page.station.outputs.length > 0
    width: parent.width
    spacing: Style.space(6)

    Caption { theme: page.theme; text: page.tr.t("output.outputs") }

    Repeater {
      model: page.station.outputs

      OutputRow {
        required property string modelData
        required property int index
        theme: page.theme
        station: page.station
        width: parent.width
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
