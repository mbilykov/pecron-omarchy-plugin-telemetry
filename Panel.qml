import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "michael.pecron"
  ipcTarget: "michael.pecron"

  // A single missed session is routine: the station refuses bursts of them.
  readonly property int offlineAfterFailures: 2
  readonly property string bridgePath: Qt.resolvedUrl("pecron-bridge").toString().replace("file://", "")
  readonly property string monitorPath: String(setting("monitorPath", "~/Work/pecron-monitor"))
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
    return [root.bridgePath, "--monitor-dir", root.monitorPath].concat(args)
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
    if (root.confirmOutput === output)
      return Model.watts(root.telemetry[output + "_out_w"]) + " load — click again to turn off"
    return output === "ac" ? Model.acDetail(root.telemetry) : Model.dcDetail(root.telemetry)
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
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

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

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    readonly property bool showPercent: root.online && !vertical
    text: showPercent
      ? root.telemetry.soc + "% " + Model.icon(root.telemetry.state, true)
      : Model.icon(root.telemetry.state, root.online)
    slotSize: Style.bar.iconSlot * (showPercent ? 2 : 1)
    tooltipText: ""
    onPressed: function(b) {
      if (b === Qt.MiddleButton) root.refresh()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (dy !== 0) root.cursorIndex = dy > 0 ? 1 : 0
        else if (root.cursorIndex < 0) root.cursorIndex = 0
      }
      onActivateRequested: {
        if (root.cursorIndex >= 0) root.requestToggle(root.outputs[root.cursorIndex])
      }
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(14)

        Item {
          width: parent.width
          implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, heroPercent.implicitHeight)

          Text {
            id: heroIcon
            textFormat: Text.PlainText
            text: Model.icon(root.telemetry.state, root.online)
            color: root.bar.foreground
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.display
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
          }

          Column {
            id: heroLabels
            anchors.left: heroIcon.right
            anchors.leftMargin: Style.space(14)
            anchors.right: heroPercent.left
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Text {
              textFormat: Text.PlainText
              text: root.telemetry.name || "Pecron"
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
              width: parent.width
            }

            Text {
              textFormat: Text.PlainText
              text: Model.stateLabel(root.telemetry.state, root.online).toUpperCase()
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
              elide: Text.ElideRight
              width: parent.width
            }
          }

          Text {
            id: heroPercent
            textFormat: Text.PlainText
            text: typeof root.telemetry.soc === "number" ? root.telemetry.soc + "%" : "—"
            color: root.bar.foreground
            opacity: root.online ? 1 : 0.5
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.displayLarge
            font.bold: true
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Item {
          width: parent.width
          implicitHeight: Style.space(8)

          Rectangle {
            id: barTrack
            anchors.fill: parent
            radius: height / 2
            color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.12)
          }

          Rectangle {
            anchors.left: barTrack.left
            anchors.verticalCenter: barTrack.verticalCenter
            height: barTrack.height
            radius: barTrack.radius
            color: root.bar.foreground
            opacity: root.online ? 1 : 0.5
            width: Math.max(barTrack.height, barTrack.width * root.socFraction)

            Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
          }
        }

        Row {
          visible: root.updatedAt > 0
          width: parent.width
          spacing: Style.space(20)

          Column {
            width: (parent.width - parent.spacing) / 2
            spacing: Style.spacing.labelGap
            InfoPair { label: "Input"; value: Model.watts(root.telemetry.input_w) }
            InfoPair { label: "AC in"; value: Model.watts(root.telemetry.ac_in_w) }
            InfoPair { label: "DC / PV in"; value: Model.watts(root.telemetry.dc_in_w) }
            InfoPair {
              label: root.telemetry.state === "charging" ? "Time to full" : "Time left"
              value: Model.duration(root.telemetry.minutes)
            }
          }

          Column {
            width: (parent.width - parent.spacing) / 2
            spacing: Style.spacing.labelGap
            InfoPair { label: "Output"; value: Model.watts(root.telemetry.output_w) }
            InfoPair { label: "Voltage"; value: Model.unit(root.telemetry.voltage, "V") }
            InfoPair { label: "Current"; value: Model.unit(root.telemetry.current, "A") }
            InfoPair { label: "Temperature"; value: Model.unit(root.telemetry.temperature, "°C") }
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

        PanelSeparator {
          foreground: root.bar.foreground
        }

        Column {
          width: parent.width
          spacing: Style.space(6)

          PanelSectionHeader {
            text: "OUTPUTS"
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
          }

          Repeater {
            model: root.outputs
            Toggle {
              required property string modelData
              required property int index
              width: parent.width
              opacity: root.online ? 1 : 0.5
              label: modelData.toUpperCase()
              description: root.online ? root.outputDetail(modelData) : "Unavailable"
              checked: root.isOn(modelData)
              hasCursor: root.cursorIndex === index
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              onClicked: root.requestToggle(modelData)
            }
          }
        }

        Text {
          visible: root.errorText !== ""
          width: parent.width
          textFormat: Text.PlainText
          text: root.errorText
          color: root.bar.foreground
          wrapMode: Text.Wrap
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: Model.age(root.updatedAt, root.now)
          color: root.bar.foreground
          opacity: 0.6
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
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
      color: root.bar.foreground
      opacity: 0.6
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Text {
      anchors.right: parent.right
      textFormat: Text.PlainText
      text: parent.value
      color: root.bar.foreground
      font.family: root.bar.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
  }
}
