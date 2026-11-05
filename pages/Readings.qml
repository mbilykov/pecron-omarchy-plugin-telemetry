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
  // Index into station.outputs of the row under the keyboard cursor, or -1.
  property int cursorIndex: -1
  // Mains standard from the settings.
  property string grid: Model.DEFAULT_GRID
  // Ids of blocks the settings hide; see Model.PANEL_BLOCKS.
  property var hiddenBlocks: []
  signal settingsRequested()
  // A folding block opened: the panel scrolls it into view.
  signal revealRequested(Item item)

  readonly property var telemetry: station.telemetry
  readonly property color fg: theme.foreground
  readonly property real dimmed: station.online ? 1 : 0.5
  readonly property var cloudUsage: Model.cloudUsage(telemetry)
  readonly property var faultNotice: Model.faultNotice(telemetry)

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
          + Model.stateLabel(page.telemetry.state, page.station.online, page.station.storeIssue).toUpperCase()
        color: page.fg
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.caption
        font.letterSpacing: 1.4
        elide: Text.ElideRight
        width: parent.width
      }
    }

    // Connection: how the latest reading arrived and how old it is.
    Row {
      id: headerAge
      anchors.right: headerDivider.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: Model.linkIcon(page.telemetry.transport, page.station.online)
        color: page.fg
        opacity: page.station.online ? 1 : 0.6
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.body
      }

      // Cloud requests made today, of the daily limit, then a separator.
      Row {
        anchors.verticalCenter: parent.verticalCenter
        visible: page.cloudUsage !== null
        spacing: Style.space(6)

        Row {
          Text {
            textFormat: Text.PlainText
            text: page.cloudUsage ? String(page.cloudUsage.used) : ""
            color: page.fg
            font.family: page.theme.fontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            textFormat: Text.PlainText
            text: page.cloudUsage ? "/" + page.cloudUsage.limit : ""
            color: page.fg
            opacity: 0.6
            font.family: page.theme.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Text {
          textFormat: Text.PlainText
          text: "·"
          color: page.fg
          opacity: 0.45
          font.family: page.theme.fontFamily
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
        text: Model.shortAge(page.station.updatedAt, page.station.now)
        color: page.fg
        opacity: 0.6
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.caption
      }

      TextMetrics {
        id: ageRoom
        font: ageText.font
        text: "00s ago"
      }
    }

    MouseArea {
      id: linkHover
      anchors.fill: headerAge
      hoverEnabled: true

      PanelToolTip {
        visible: linkHover.containsMouse
        text: Model.linkTooltip(page.telemetry.transport, page.station.online, page.station.updatedAt, page.station.now,
          page.cloudUsage)
      }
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
      tooltipText: "Settings"
      onClicked: page.settingsRequested()
    }
  }

  // A fault the station reports, or its protection mode.
  Banner {
    visible: page.faultNotice !== null
    width: parent.width
    theme: page.theme
    level: "error"
    notice: page.faultNotice
  }

  // The last poll, switch or setting failed. A locked keyring has its own
  // banner below.
  Banner {
    visible: page.station.errorText !== "" && page.station.storeIssue !== "locked"
    width: parent.width
    theme: page.theme
    level: "error"
    notice: Model.errorNotice(page.station.errorText)
  }

  // The keyring holding the station's key is locked.
  Banner {
    visible: page.station.storeIssue === "locked"
    width: parent.width
    theme: page.theme
    icon: 0xF033E // lock
    title: "Keyring locked"
    text: page.station.unlockBusy ? "Enter the keyring password in the prompt…"
      : page.station.unlockError !== "" ? page.station.unlockError
      : "The station's key is in your keyring. Unlock it to reach the station."
    actionText: "Unlock"
    actionEnabled: !page.station.unlockBusy
    onActionClicked: page.station.unlock()
  }

  // The cloud's daily request limit is near.
  Banner {
    visible: page.cloudUsage !== null && page.cloudUsage.near
    width: parent.width
    theme: page.theme
    level: "warning"
    title: "Cloud quota running low"
    text: Model.cloudWarning(page.cloudUsage)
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

      Caption { theme: page.theme; text: "CHARGE" }

      BigFigure {
        theme: page.theme
        parts: typeof page.telemetry.soc === "number" ? [{ value: page.telemetry.soc, unit: "%" }] : []
      }

      Text {
        textFormat: Text.PlainText
        text: Model.batteryFlow(page.telemetry)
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
        text: Model.timeLabel(page.telemetry.state).toUpperCase()
      }

      BigFigure {
        theme: page.theme
        anchors.right: parent.right
        parts: Model.durationParts(page.telemetry.minutes, page.telemetry.minutes_estimated)
      }

      Text {
        anchors.right: parent.right
        textFormat: Text.PlainText
        text: Model.etaLabel(page.telemetry, page.station.now)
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
    title: "BATTERY"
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
            text: Model.storedWh(page.telemetry) === null ? "—" : String(Model.storedWh(page.telemetry))
            color: page.fg
            font.family: page.theme.fontFamily
            font.pixelSize: page.theme.boxFigureSize
            font.bold: true
          }

          Text {
            anchors.baseline: storedText.baseline
            textFormat: Text.PlainText
            text: "/ " + Model.unit(page.telemetry.capacity_wh, "Wh")
            color: page.fg
            opacity: 0.6
            font.family: page.theme.fontFamily
            font.pixelSize: Style.font.body
          }
        }

        Column {
          width: parent.width - parent.rightPadding
          spacing: Style.space(6)
          InfoPair { theme: page.theme; label: "Capacity"; value: Model.unit(page.telemetry.capacity_wh, "Wh") }
          InfoPair { theme: page.theme; label: "Used"; value: Model.unit(Model.usedWh(page.telemetry), "Wh") }
          InfoPair { theme: page.theme; label: "Power"; value: Model.signed(page.telemetry.battery_w) + " W" }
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
        InfoPair { theme: page.theme; width: batteryRight.innerWidth; label: "Voltage"; value: Model.unit(page.telemetry.voltage, "V") }
        InfoPair { theme: page.theme; width: batteryRight.innerWidth; label: "Current"; value: Model.unit(page.telemetry.current, "A") }
        InfoPair { theme: page.theme; width: batteryRight.innerWidth; label: "Temp"; value: Model.unit(page.telemetry.temperature, "°C") }
      }
    }

    // Counted by the bridge in amp-hours over long runs of charge or
    // discharge; see track_capacity in pecron-bridge.
    InfoPair {
      theme: page.theme
      label: "Real capacity"
      value: Model.measuredCapacity(page.telemetry.measured_capacity)
    }

    Repeater {
      model: page.telemetry.packs || []

      InfoPair {
        required property var modelData
        required property int index
        theme: page.theme
        label: "Pack " + (index + 1)
        value: Model.unit(modelData.soc, "%") + " · " + Model.unit(modelData.voltage, "V")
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
      title: "INPUT"
      width: (parent.width - parent.spacing) / 2
      height: Math.max(inputBox.implicitHeight, outputBox.implicitHeight)
      BoxFigure { theme: page.theme; text: Model.watts(page.telemetry.input_w); dim: !(page.telemetry.input_w > 0) }
      InfoPair { theme: page.theme; label: "AC"; value: Model.watts(page.telemetry.ac_in_w) }
      InfoPair { theme: page.theme; label: "PV"; value: Model.watts(page.telemetry.dc_in_w) }
    }

    Box {
      id: outputBox
      theme: page.theme
      title: "OUTPUT"
      width: (parent.width - parent.spacing) / 2
      height: inputBox.height
      BoxFigure { theme: page.theme; text: Model.watts(page.telemetry.output_w); dim: !(page.telemetry.output_w > 0) }
      InfoPair { theme: page.theme; label: "Load"; value: Model.unit(Model.loadPercent(page.telemetry), "%") }
      InfoPair { theme: page.theme; label: "Rated"; value: Model.watts(page.telemetry.rated_w) }
      InfoPair { theme: page.theme; label: "Loss"; value: Model.watts(Model.lossW(page.telemetry)) }
    }
  }

  Column {
    width: parent.width
    spacing: Style.space(6)

    Caption { theme: page.theme; text: "OUTPUTS" }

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
        hasCursor: page.cursorIndex === index
      }
    }
  }

  StationStats {
    id: stationStats
    visible: page.hiddenBlocks.indexOf("stats") < 0
    width: parent.width
    theme: page.theme
    station: page.station
    onExpandedChanged: if (expanded) page.revealRequested(stationStats)
  }

  StationSettings {
    id: stationSettings
    visible: page.hiddenBlocks.indexOf("station_settings") < 0
    width: parent.width
    theme: page.theme
    station: page.station
    onExpandedChanged: if (expanded) page.revealRequested(stationSettings)
  }
}
