import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "michael.pecron"
  ipcTarget: "michael.pecron"

  // A single missed session is routine: the station refuses bursts of them.
  readonly property int offlineAfterFailures: 2
  readonly property string bridgePath: Qt.resolvedUrl("pecron-bridge").toString().replace("file://", "")
  readonly property int pollSeconds: Math.max(15, Number(setting("pollSeconds", 30)) || 30)

  property var telemetry: ({})
  property int failures: 0
  property double updatedAt: 0
  property double now: Date.now()
  property string errorText: ""
  property string pendingOutput: ""
  property bool pendingState: false
  property string confirmOutput: ""
  property int cursorIndex: -1

  readonly property bool online: updatedAt > 0 && failures < offlineAfterFailures
  readonly property var outputs: ["ac", "dc"]
  readonly property real socFraction: typeof telemetry.soc === "number"
    ? Math.max(0, Math.min(1, telemetry.soc / 100)) : 0

  function bridgeCommand(args) {
    return [root.bridgePath].concat(args)
  }

  function refresh() {
    if (root.pendingOutput === "" && !pollProc.running) pollProc.running = true
  }

  function applyResult(raw) {
    var result = Model.parseResult(raw)
    if (Model.hasTelemetry(result)) {
      root.telemetry = result
      root.updatedAt = Date.now()
      root.failures = 0
    }
    return result
  }

  function handlePoll(raw) {
    // A reading that started before the click would undo the pending switch.
    if (root.pendingOutput !== "") return
    var result = applyResult(raw)
    if (result.ok) {
      root.errorText = ""
    } else {
      root.failures += 1
      root.errorText = result.error || "Bridge failed"
    }
  }

  function handleAction(raw) {
    var result = applyResult(raw)
    root.errorText = result.ok ? "" : (result.error || "Bridge failed")
    root.pendingOutput = ""
  }

  function isOn(output) {
    if (root.pendingOutput === output) return root.pendingState
    return root.telemetry[output + "_on"] === true
  }

  function outputDetail(output) {
    if (root.pendingOutput === output) return "Switching…"
    if (root.confirmOutput === output) return "carrying a load — click again to turn off"
    if (!root.isOn(output)) return "Off"
    return output === "ac" ? Model.acDetail(root.telemetry) : ""
  }

  function requestToggle(output) {
    if (!root.online || root.pendingOutput !== "") return
    var turnOn = !root.isOn(output)
    // Cutting a live load is the one click worth a second thought.
    if (!turnOn && root.telemetry[output + "_out_w"] > 0 && root.confirmOutput !== output) {
      root.confirmOutput = output
      confirmTimer.restart()
      return
    }
    confirmTimer.stop()
    root.confirmOutput = ""
    root.errorText = ""
    root.pendingOutput = output
    root.pendingState = turnOn
    actionProc.command = root.bridgeCommand(["set", output, turnOn ? "on" : "off"])
    actionProc.running = true
  }

  onOpenedChanged: {
    if (opened) {
      root.cursorIndex = -1
      root.now = Date.now()
      root.refresh()
    } else {
      root.confirmOutput = ""
      root.settingsOpen = false
    }
  }

  // Settings page. Choices are saved in this widget's shell.json entry. The
  // layout is only recorded for now, as A2 is the one layout there is.
  property bool settingsOpen: false
  readonly property string layoutChoice: Model.layoutSetting(setting("layout", Model.DEFAULT_LAYOUT))
  readonly property string powerUnit: Model.unitSetting(setting("powerUnit", "W"))
  readonly property var barChoice: Model.barChoice(setting("barItems", Model.DEFAULT_BAR_ITEMS))

  // Applied locally first so the panel redraws on the click itself; the
  // shell.json write comes back through the bar as the same value. Without a
  // layout entry to write to, the choice lasts for the session only.
  function persistSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) entry[key] = values[key]

    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  function toggleBarItem(id) {
    var next = {}
    for (var key in root.barChoice) next[key] = root.barChoice[key]
    next[id] = !next[id]
    root.persistSettings({ barItems: Model.barItemList(next) })
  }

  readonly property bool showText: root.online && !(root.bar && root.bar.vertical)
  implicitWidth: showText ? textButton.implicitWidth : button.implicitWidth
  implicitHeight: showText ? textButton.implicitHeight : button.implicitHeight

  Process {
    id: pollProc
    command: root.bridgeCommand(["status"])
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.handlePoll(text) }
  }

  Process {
    id: actionProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.handleAction(text) }
  }

  Timer {
    interval: (root.opened ? 15 : root.pollSeconds) * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Timer {
    interval: 1000
    running: root.opened
    repeat: true
    onTriggered: root.now = Date.now()
  }

  Timer {
    id: confirmTimer
    interval: 5000
    onTriggered: root.confirmOutput = ""
  }

  function onBarPressed(b) {
    if (b === Qt.MiddleButton) root.refresh()
    else root.toggle()
  }

  WidgetButton {
    id: textButton
    anchors.fill: parent
    visible: root.showText
    bar: root.bar
    text: Model.barText(root.telemetry, root.barChoice, root.powerUnit) || Model.icon(root.telemetry.state, true)
    tooltipText: ""
    onPressed: function(b) { root.onBarPressed(b) }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    visible: !root.showText
    bar: root.bar
    text: Model.icon(root.telemetry.state, root.online)
    tooltipText: ""
    onPressed: function(b) { root.onBarPressed(b) }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.showText ? textButton : button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(440))
    contentHeight: panel.fittedContentHeight(root.settingsOpen ? settingsColumn.implicitHeight : column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (root.settingsOpen) return
        if (dy !== 0) root.cursorIndex = dy > 0 ? 1 : 0
        else if (root.cursorIndex < 0) root.cursorIndex = 0
      }
      onActivateRequested: {
        if (!root.settingsOpen && root.cursorIndex >= 0) root.requestToggle(root.outputs[root.cursorIndex])
      }
      onCloseRequested: {
        if (root.settingsOpen) root.settingsOpen = false
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        visible: !root.settingsOpen
        spacing: Style.space(14)

        // Header: icon, name and state, data age, settings.
        Item {
          width: parent.width
          implicitHeight: Math.max(headerLabels.implicitHeight, settingsButton.implicitHeight)

          Text {
            id: headerIcon
            textFormat: Text.PlainText
            text: Model.icon(root.telemetry.state, root.online)
            color: root.fg
            font.family: root.bar.fontFamily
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
              text: root.telemetry.name || "Pecron"
              color: root.fg
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
              width: parent.width
            }

            Text {
              textFormat: Text.PlainText
              text: Model.stateArrow(root.telemetry.state, root.online)
                + Model.stateLabel(root.telemetry.state, root.online).toUpperCase()
              color: root.fg
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 1.4
              elide: Text.ElideRight
              width: parent.width
            }
          }

          Text {
            id: headerAge
            textFormat: Text.PlainText
            text: Model.age(root.updatedAt, root.now).toLowerCase()
            color: root.fg
            opacity: 0.6
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.caption
            anchors.right: settingsButton.left
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
          }

          Button {
            id: settingsButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            iconText: String.fromCodePoint(0xF0493) // cog
            bordered: true
            foreground: root.fg
            fontFamily: root.bar.fontFamily
            tooltipText: "Settings"
            onClicked: root.settingsOpen = true
          }
        }

        // CHARGE and TIME LEFT.
        Item {
          width: parent.width
          implicitHeight: Math.max(chargeBlock.implicitHeight, timeBlock.implicitHeight)
          opacity: root.online ? 1 : 0.5

          Column {
            id: chargeBlock
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            spacing: Style.space(6)

            Caption { text: "CHARGE" }

            BigFigure {
              parts: typeof root.telemetry.soc === "number" ? [{ value: root.telemetry.soc, unit: "%" }] : []
            }

            Text {
              textFormat: Text.PlainText
              text: Model.batteryFlow(root.telemetry)
              color: root.fg
              opacity: 0.6
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
          }

          Column {
            id: timeBlock
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            spacing: Style.space(6)

            Caption {
              anchors.right: parent.right
              text: Model.timeLabel(root.telemetry.state).toUpperCase()
            }

            BigFigure {
              anchors.right: parent.right
              parts: Model.durationParts(root.telemetry.minutes)
            }

            Text {
              anchors.right: parent.right
              textFormat: Text.PlainText
              text: Model.etaLabel(root.telemetry, root.now)
              color: root.fg
              opacity: 0.6
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
          }
        }

        // Charge as 20 segments of 5 %.
        Row {
          id: segments
          width: parent.width
          spacing: Style.space(3)
          opacity: root.online ? 1 : 0.5
          readonly property int filled: Math.round((root.telemetry.soc || 0) / 5)

          Repeater {
            model: 20
            Rectangle {
              required property int index
              width: (segments.width - segments.spacing * 19) / 20
              height: Style.space(7)
              color: index < segments.filled ? root.fg : root.faint
              Behavior on color { ColorAnimation { duration: 200 } }
            }
          }
        }

        Box {
          title: "BATTERY"
          width: parent.width
          opacity: root.online ? 1 : 0.5

          Row {
            width: parent.width
            spacing: 0

            Column {
              width: parent.width / 2
              rightPadding: Style.space(12)
              spacing: Style.space(8)

              Row {
                spacing: Style.space(8)
                Text {
                  textFormat: Text.PlainText
                  text: Model.storedWh(root.telemetry) === null ? "—" : String(Model.storedWh(root.telemetry))
                  color: root.fg
                  font.family: root.bar.fontFamily
                  font.pixelSize: root.boxFigureSize
                  font.bold: true
                }
                Text {
                  anchors.baseline: parent.children[0].baseline
                  textFormat: Text.PlainText
                  text: "/ " + Model.unit(root.telemetry.capacity_wh, "Wh")
                  color: root.fg
                  opacity: 0.6
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.body
                }
              }

              Column {
                width: parent.width - parent.rightPadding
                spacing: Style.space(6)
                InfoPair { label: "Capacity"; value: Model.unit(root.telemetry.capacity_wh, "Wh") }
                InfoPair { label: "Used"; value: Model.unit(Model.usedWh(root.telemetry), "Wh") }
                InfoPair { label: "Power"; value: Model.signed(root.telemetry.battery_w) + " W" }
              }
            }

            Rectangle {
              width: 1
              height: batteryRight.height
              anchors.bottom: parent.bottom
              color: root.faint
            }

            Column {
              id: batteryRight
              width: parent.width / 2 - 1
              leftPadding: Style.space(12)
              spacing: Style.space(6)
              anchors.bottom: parent.bottom
              InfoPair { width: batteryRight.width - batteryRight.leftPadding; label: "Voltage"; value: Model.unit(root.telemetry.voltage, "V") }
              InfoPair { width: batteryRight.width - batteryRight.leftPadding; label: "Current"; value: Model.unit(root.telemetry.current, "A") }
              InfoPair { width: batteryRight.width - batteryRight.leftPadding; label: "Temp"; value: Model.unit(root.telemetry.temperature, "°C") }
            }
          }

          Repeater {
            model: root.telemetry.packs || []
            InfoPair {
              required property var modelData
              required property int index
              label: "Pack " + (index + 1)
              value: Model.unit(modelData.soc, "%") + " · " + Model.unit(modelData.voltage, "V")
            }
          }
        }

        Row {
          width: parent.width
          spacing: Style.space(10)
          opacity: root.online ? 1 : 0.5

          Box {
            id: inputBox
            title: "INPUT"
            width: (parent.width - parent.spacing) / 2
            height: Math.max(inputBox.implicitHeight, outputBox.implicitHeight)
            BoxFigure { text: Model.watts(root.telemetry.input_w); dim: !(root.telemetry.input_w > 0) }
            InfoPair { label: "AC"; value: Model.watts(root.telemetry.ac_in_w) }
            InfoPair { label: "PV"; value: Model.watts(root.telemetry.dc_in_w) }
          }

          Box {
            id: outputBox
            title: "OUTPUT"
            width: (parent.width - parent.spacing) / 2
            height: inputBox.height
            BoxFigure { text: Model.watts(root.telemetry.output_w); dim: !(root.telemetry.output_w > 0) }
            InfoPair { label: "Load"; value: Model.unit(Model.loadPercent(root.telemetry), "%") }
            InfoPair { label: "Rated"; value: Model.watts(root.telemetry.rated_w) }
            InfoPair { label: "Loss"; value: Model.watts(Model.lossW(root.telemetry)) }
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(6)

          Caption { text: "OUTPUTS" }

          Repeater {
            model: root.outputs
            OutputRow {
              required property string modelData
              required property int index
              width: parent.width
              output: modelData
              hasCursor: root.cursorIndex === index
            }
          }
        }

        Text {
          visible: root.errorText !== ""
          width: parent.width
          textFormat: Text.PlainText
          text: root.errorText
          color: root.fg
          wrapMode: Text.Wrap
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.bodySmall
        }
      }

      Column {
        id: settingsColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        visible: root.settingsOpen
        spacing: Style.space(18)

        Item {
          width: parent.width
          implicitHeight: Math.max(settingsLabels.implicitHeight, closeButton.implicitHeight)

          Text {
            id: settingsIcon
            textFormat: Text.PlainText
            text: String.fromCodePoint(0xF0493) // cog
            color: root.fg
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.iconLarge
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
          }

          Column {
            id: settingsLabels
            anchors.left: settingsIcon.right
            anchors.leftMargin: Style.space(10)
            anchors.right: closeButton.left
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)

            Text {
              textFormat: Text.PlainText
              text: "Settings"
              color: root.fg
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
            }

            Caption { text: (root.telemetry.name || "Pecron").toUpperCase() }
          }

          Button {
            id: closeButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            iconText: String.fromCodePoint(0xF0156) // close
            bordered: true
            foreground: root.fg
            fontFamily: root.bar.fontFamily
            tooltipText: "Back"
            onClicked: root.settingsOpen = false
          }
        }

        Box {
          title: "LAYOUT"
          width: parent.width

          Grid {
            id: layoutGrid
            width: parent.width
            columns: 3
            spacing: Style.space(6)

            Repeater {
              model: Model.LAYOUTS
              Choice {
                required property var modelData
                width: (layoutGrid.width - layoutGrid.spacing * 2) / 3
                name: modelData.name
                hint: modelData.hint
                selected: root.layoutChoice === modelData.id
                onPicked: root.persistSettings({ layout: modelData.id })
              }
            }
          }
        }

        Box {
          title: "POWER UNITS"
          width: parent.width

          Item {
            width: parent.width
            implicitHeight: unitRow.implicitHeight

            Text {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "e.g. " + Model.power(root.telemetry.output_w, root.powerUnit)
                + " · " + Model.energy(Model.storedWh(root.telemetry), root.powerUnit)
              color: root.fg
              opacity: 0.6
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Row {
              id: unitRow
              anchors.right: parent.right

              Repeater {
                model: ["W", "kW"]
                Choice {
                  required property string modelData
                  width: Style.space(64)
                  name: modelData
                  centered: true
                  selected: root.powerUnit === modelData
                  onPicked: root.persistSettings({ powerUnit: modelData })
                }
              }
            }
          }
        }

        Box {
          title: "STATUS BAR"
          width: parent.width

          Repeater {
            model: Model.BAR_ITEMS
            CheckRow {
              required property var modelData
              required property int index
              width: parent.width
              label: modelData.label
              hint: modelData.hint
              sample: Model.barSample(modelData.id, root.telemetry, root.powerUnit)
              checked: root.barChoice[modelData.id] === true
              last: index === Model.BAR_ITEMS.length - 1
              onToggled: root.toggleBarItem(modelData.id)
            }
          }
        }
      }
    }
  }

  readonly property color fg: root.bar.foreground
  readonly property int bigFigureSize: Math.round(Style.font.displayLarge * 1.45)
  readonly property int boxFigureSize: Math.round(Style.font.display * 0.75)
  readonly property color faint: Qt.rgba(fg.r, fg.g, fg.b, 0.12)

  // Small spaced-out section label.
  component Caption: Text {
    textFormat: Text.PlainText
    color: root.fg
    opacity: 0.6
    font.family: root.bar.fontFamily
    font.pixelSize: Style.font.caption
    font.letterSpacing: 1.6
  }

  // Large figure built from number and unit pairs, such as 1h 22m or 83%.
  component BigFigure: Row {
    property var parts: []
    spacing: Style.space(2)

    Text {
      visible: parent.parts.length === 0
      textFormat: Text.PlainText
      text: "—"
      color: root.fg
      font.family: root.bar.fontFamily
      font.pixelSize: root.bigFigureSize
      font.bold: true
    }

    Repeater {
      model: parent.parts
      Row {
        required property var modelData
        required property int index
        rightPadding: index < parent.parts.length - 1 ? Style.space(8) : 0

        Text {
          id: figure
          textFormat: Text.PlainText
          text: String(modelData.value)
          color: root.fg
          font.family: root.bar.fontFamily
          font.pixelSize: root.bigFigureSize
          font.bold: true
        }

        Text {
          anchors.baseline: figure.baseline
          textFormat: Text.PlainText
          text: modelData.unit
          color: root.fg
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.iconLarge
        }
      }
    }
  }

  // Bordered group with its title set into the top border.
  component Box: Item {
    id: box
    property string title: ""
    default property alias content: boxColumn.data

    implicitHeight: boxColumn.implicitHeight + boxColumn.anchors.topMargin + Style.space(10)

    Rectangle {
      anchors.fill: parent
      anchors.topMargin: boxTitle.height / 2
      color: "transparent"
      border.width: 1
      border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.3)
    }

    Text {
      id: boxTitle
      x: Style.space(8)
      leftPadding: Style.space(5)
      rightPadding: Style.space(5)
      textFormat: Text.PlainText
      text: box.title
      color: root.fg
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.caption
      font.letterSpacing: 1.6

      Rectangle {
        anchors.fill: parent
        z: -1
        color: Commons.Color.popups.background
      }
    }

    Column {
      id: boxColumn
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.topMargin: boxTitle.height + Style.space(6)
      anchors.leftMargin: Style.space(12)
      anchors.rightMargin: Style.space(12)
      spacing: Style.space(5)
    }
  }

  component BoxFigure: Text {
    property bool dim: false
    bottomPadding: Style.space(3)
    textFormat: Text.PlainText
    color: root.fg
    opacity: dim ? 0.55 : 1
    font.family: root.bar.fontFamily
    font.pixelSize: root.boxFigureSize
    font.bold: true
  }

  // One output with its reading, an AC load bar, and the switch. The whole row
  // takes the click, like Toggle.
  component OutputRow: BorderSurface {
    id: row
    property string output: ""
    property bool hasCursor: false
    readonly property bool hot: hasCursor || rowMouse.containsMouse
    readonly property bool isAc: output === "ac"
    readonly property bool showLoad: isAc && root.isOn("ac") && root.pendingOutput === "" && root.confirmOutput !== "ac"
      && Model.loadPercent(root.telemetry) !== null

    // Every row is as tall as one with the load bar, so AC and DC match and
    // the AC row keeps its size when the bar hides.
    implicitHeight: titleRow.implicitHeight + rowContent.spacing + loadText.implicitHeight + Style.space(20)
    radius: Style.cornerRadius
    opacity: root.online ? 1 : 0.5
    color: Style.controlFill(false, hot, root.fg, Commons.Color.accent)
    borderSpec: Border.controlSpec(hot ? "hover-cursor" : "normal", root.fg, Commons.Color.accent)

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
          color: root.fg
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
        }

        Text {
          anchors.baseline: rowLabel.baseline
          visible: root.online && root.isOn(row.output) && root.pendingOutput !== row.output
          textFormat: Text.PlainText
          text: Model.watts(root.telemetry[row.output + "_out_w"])
          color: root.fg
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
        }

        Text {
          anchors.baseline: rowLabel.baseline
          textFormat: Text.PlainText
          text: root.online ? root.outputDetail(row.output) : "Unavailable"
          color: root.fg
          opacity: 0.6
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.bodySmall
        }
      }

      Row {
        visible: row.showLoad
        width: parent.width
        spacing: Style.space(12)

        Rectangle {
          width: parent.width - loadText.width - parent.spacing
          height: Style.space(4)
          anchors.verticalCenter: parent.verticalCenter
          color: root.faint

          Rectangle {
            height: parent.height
            width: parent.width * (Model.loadPercent(root.telemetry) || 0) / 100
            color: root.fg
            Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
          }
        }

        Text {
          id: loadText
          textFormat: Text.PlainText
          text: Model.loadPercent(root.telemetry) + "% of " + Model.watts(root.telemetry.rated_w)
          color: root.fg
          opacity: 0.6
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }

    ToggleSwitch {
      id: rowSwitch
      anchors.right: parent.right
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      checked: root.isOn(row.output)
      busy: root.pendingOutput === row.output
      foreground: root.fg
      interactive: false
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.requestToggle(row.output)
    }
  }

  // Selectable tile: a layout option or a unit.
  component Choice: Rectangle {
    id: choice
    property string name: ""
    property string hint: ""
    property bool selected: false
    property bool centered: false
    signal picked()

    readonly property color accent: Commons.Color.accent
    implicitHeight: choiceText.implicitHeight + Style.space(hint === "" ? 14 : 16)
    color: selected ? Qt.rgba(accent.r, accent.g, accent.b, 0.12)
      : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, choiceMouse.containsMouse ? 0.08 : 0.04)
    border.width: 1
    border.color: selected ? accent : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.3)

    Column {
      id: choiceText
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(2)

      Text {
        width: parent.width
        horizontalAlignment: choice.centered ? Text.AlignHCenter : Text.AlignLeft
        textFormat: Text.PlainText
        text: choice.name
        color: root.fg
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
        elide: Text.ElideRight
      }

      Text {
        visible: choice.hint !== ""
        width: parent.width
        textFormat: Text.PlainText
        text: choice.hint
        color: root.fg
        opacity: 0.6
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }

    MouseArea {
      id: choiceMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: choice.picked()
    }
  }

  // Checkbox row with a hint and a live sample of the value.
  component CheckRow: Item {
    id: check
    property string label: ""
    property string hint: ""
    property string sample: ""
    property bool checked: false
    property bool last: false
    signal toggled()

    implicitHeight: checkLabels.implicitHeight + Style.space(14)

    Rectangle {
      id: checkBox
      width: Style.space(14)
      height: width
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      color: check.checked ? root.fg : "transparent"
      border.width: 1
      border.color: check.checked ? root.fg : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.45)

      Text {
        anchors.centerIn: parent
        visible: check.checked
        textFormat: Text.PlainText
        text: String.fromCodePoint(0xF012C) // check
        color: Commons.Color.popups.background
        font.family: root.bar.fontFamily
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
        color: root.fg
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: check.hint
        color: root.fg
        opacity: 0.6
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }

    Text {
      id: checkSample
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: check.sample
      color: root.fg
      opacity: check.checked ? 1 : 0.6
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Rectangle {
      visible: !check.last
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: 1
      color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08)
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: check.toggled()
    }
  }

  component InfoPair: Item {
    property string label: ""
    property string value: ""

    width: parent.width
    implicitHeight: labelText.implicitHeight

    Text {
      id: labelText
      anchors.left: parent.left
      textFormat: Text.PlainText
      text: parent.label
      color: root.fg
      opacity: 0.6
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Text {
      anchors.right: parent.right
      textFormat: Text.PlainText
      text: parent.value
      color: root.fg
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
  }
}
