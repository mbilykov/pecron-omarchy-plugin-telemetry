import QtQuick
import Quickshell.Io
import "Model.js" as Model

// The station as the panel sees it: the latest reading from pecron-bridge,
// whether it is reachable, and the AC/DC switches with their pending and
// confirm states. Not visual; Panel.qml owns one.
Item {
  id: station

  // Polls every pollSeconds, or every 15 s while the panel is open.
  property int pollSeconds: 30
  property bool opened: false

  // A single missed session is routine: the station refuses bursts of them.
  readonly property int offlineAfterFailures: 2
  readonly property string bridgePath: Qt.resolvedUrl("pecron-bridge").toString().replace("file://", "")

  property var telemetry: ({})
  property int failures: 0
  property double updatedAt: 0
  // Ticks every second while the panel is open, for ages and clock times.
  property double now: Date.now()
  property string errorText: ""
  // Set when the bridge could not read the station's key from the secret
  // store: "locked", "unavailable" or "missing". See Model.STORE_LABELS.
  property string storeIssue: ""
  // False once the bridge says no station is set up; the panel then shows
  // the setup page instead of readings.
  property bool configured: true
  // Set when setup finishes while a poll is running: that poll started
  // before the config existed and would report it missing.
  property bool skipPoll: false
  // Bumped when a setting the bridge reports back changes: the transport,
  // the IP mode or the cloud. A poll that started before then read the old
  // config and would put the old setting back, so its answer is dropped and
  // a fresh poll follows.
  property int settingsVersion: 0
  property int pollVersion: 0
  property bool pollAgain: false
  // "ac" or "dc" while a switch runs, or "setting:<code>" for a station
  // setting, with its value in pendingValue. Polls wait for either.
  property string pendingOutput: ""
  property var pendingValue: null
  readonly property bool settingPending: pendingOutput.indexOf("setting:") === 0
  property bool pendingState: false
  property string confirmOutput: ""
  // How long the second click is awaited, and the whole seconds left of it.
  readonly property int confirmSeconds: 5
  property int confirmSecondsLeft: 0

  readonly property bool online: updatedAt > 0 && failures < offlineAfterFailures && storeIssue === ""
  readonly property var outputs: ["ac", "dc"]

  // Turning one of these off always takes a second click, load or not: the
  // station reads small loads as 0 W, so a load can't be ruled out.
  readonly property var guardedOutputs: ["ac"]

  function needsConfirm(output) {
    return station.guardedOutputs.indexOf(output) >= 0 || station.telemetry[output + "_out_w"] > 0
  }

  function bridgeCommand(args) {
    return [station.bridgePath].concat(args)
  }

  function refresh() {
    if (station.pendingOutput === "" && !pollProc.running) pollProc.running = true
  }

  function applyResult(raw) {
    var result = Model.parseResult(raw)
    station.storeIssue = result.ok ? "" : (result.store || "")
    if (result.configured === false) station.configured = false
    else if (result.ok) station.configured = true
    if (Model.hasTelemetry(result)) {
      station.telemetry = result
      // A reading relayed by the cloud is as old as the station's last
      // report to it, not as old as the poll.
      station.updatedAt = typeof result.read_at === "number" ? result.read_at * 1000 : Date.now()
      station.failures = 0
    }
    return result
  }

  function handlePoll(raw) {
    // A reading that started before the click would undo the pending switch.
    if (station.pendingOutput !== "") return
    if (station.skipPoll) {
      station.skipPoll = false
      return
    }
    if (station.pollVersion !== station.settingsVersion) {
      // The process may have exited before its output was handled.
      if (pollProc.running) station.pollAgain = true
      else Qt.callLater(station.refresh)
      return
    }
    var result = applyResult(raw)
    if (result.ok) {
      station.errorText = ""
    } else {
      // A locked keyring says nothing about the station itself.
      if (!result.store) station.failures += 1
      station.errorText = result.error || "Bridge failed"
    }
  }

  function handleAction(raw) {
    var result = applyResult(raw)
    station.errorText = result.ok ? "" : (result.error || "Bridge failed")
    station.pendingOutput = ""
  }

  // The answer of a successful `setup` connect step, which carries a reading.
  function setupFinished(raw) {
    station.skipPoll = pollProc.running
    station.failures = 0
    applyResult(raw)
    station.configured = true
    station.errorText = ""
  }

  // Removes the config and the station's key; see `pecron-bridge forget`.
  function forget() {
    cancelConfirm()
    if (!forgetProc.running) forgetProc.running = true
  }

  function handleForget(raw) {
    var result = Model.parseResult(raw)
    if (!result.ok) {
      station.errorText = result.error || "Bridge failed"
      return
    }
    station.skipPoll = pollProc.running
    station.configured = false
    station.telemetry = ({})
    station.updatedAt = 0
    station.failures = 0
    station.storeIssue = ""
    station.errorText = ""
  }

  // "auto" searches the home network when the saved IP stops answering;
  // "fixed" never does. See `pecron-bridge ip-mode`.
  function setIpMode(mode) {
    if (ipModeProc.running) return
    ipModeProc.command = station.bridgeCommand(["ip-mode", mode])
    ipModeProc.running = true
  }

  // "auto", "wifi", "bluetooth" or "cloud"; see `pecron-bridge transport`. Choosing
  // Bluetooth may first scan for the station, which takes a few seconds.
  property bool transportBusy: false
  property string transportError: ""

  function setTransport(mode) {
    if (transportProc.running) return
    station.transportBusy = true
    station.transportError = ""
    transportProc.command = station.bridgeCommand(["transport", mode])
    transportProc.running = true
  }

  function handleTransport(raw) {
    station.transportBusy = false
    var result = Model.parseResult(raw)
    if (!result.ok) {
      station.transportError = result.error || "Bridge failed"
      return
    }
    station.telemetry = Object.assign({}, station.telemetry,
      { transport_mode: result.transport_mode, bluetooth: result.bluetooth })
    station.settingsChanged()
  }

  // Shows the keyring's password prompt; see `pecron-bridge unlock`. Only
  // ever on a click, never from a poll.
  property bool unlockBusy: false
  property string unlockError: ""

  function unlock() {
    if (unlockProc.running) return
    station.unlockBusy = true
    station.unlockError = ""
    unlockProc.running = true
  }

  function handleUnlock(raw) {
    station.unlockBusy = false
    var result = Model.parseResult(raw)
    if (!result.ok) {
      station.unlockError = result.error || "Bridge failed"
      return
    }
    station.storeIssue = ""
    station.errorText = ""
    station.refresh()
  }

  // Signs in to the Pecron cloud and keeps the account in the keyring, or
  // forgets it; see `pecron-bridge cloud`. The password goes over stdin.
  property bool cloudBusy: false
  property string cloudError: ""

  function enableCloud(email, password) {
    if (cloudProc.running) return
    station.cloudBusy = true
    station.cloudError = ""
    cloudProc.payload = JSON.stringify({ email: email, password: password })
    cloudProc.command = station.bridgeCommand(["cloud", "enable"])
    cloudProc.running = true
  }

  function disableCloud() {
    if (cloudProc.running) return
    station.cloudBusy = true
    station.cloudError = ""
    cloudProc.payload = ""
    cloudProc.command = station.bridgeCommand(["cloud", "disable"])
    cloudProc.running = true
  }

  function handleCloud(raw) {
    var result = Model.parseResult(raw)
    if (!result.ok) {
      station.cloudError = result.error || "Bridge failed"
      station.cloudBusy = false
      return
    }
    var changes = { cloud: result.cloud === true }
    if (result.transport_mode) changes.transport_mode = result.transport_mode
    station.telemetry = Object.assign({}, station.telemetry, changes)
    station.cloudBusy = false
    station.settingsChanged()
  }

  function handleIpMode(raw) {
    var result = Model.parseResult(raw)
    if (!result.ok) {
      station.errorText = result.error || "Bridge failed"
      return
    }
    station.telemetry = Object.assign({}, station.telemetry, { lan_ip_mode: result.lan_ip_mode })
    station.settingsChanged()
  }

  // A poll already running is stale now; see settingsVersion.
  function settingsChanged() {
    station.settingsVersion += 1
    if (pollProc.running) station.pollAgain = true
    else station.refresh()
  }

  function isOn(output) {
    if (station.pendingOutput === output) return station.pendingState
    return station.telemetry[output + "_on"] === true
  }

  function outputDetail(output) {
    if (station.pendingOutput === output) return "Switching…"
    if (!station.isOn(output)) return "Off"
    return output === "ac" ? Model.acDetail(station.telemetry) : ""
  }

  // Shown on the row while it waits for the second click.
  function confirmText(output) {
    var name = output.toUpperCase()
    return station.telemetry[output + "_out_w"] > 0
      ? name + " is carrying a load. Click again to turn it off"
      : "Click again to turn " + name + " off"
  }

  function requestToggle(output) {
    if (!station.online || station.pendingOutput !== "") return
    var turnOn = !station.isOn(output)
    // Cutting a live load is the one click worth a second thought.
    if (!turnOn && station.needsConfirm(output) && station.confirmOutput !== output) {
      station.confirmOutput = output
      station.confirmSecondsLeft = station.confirmSeconds
      confirmTimer.restart()
      return
    }
    cancelConfirm()
    station.errorText = ""
    station.pendingOutput = output
    station.pendingState = turnOn
    actionProc.command = station.bridgeCommand(["set", output, turnOn ? "on" : "off"])
    actionProc.running = true
  }

  // A station setting, as shown: the value being written, else the reading's.
  function settingValue(code) {
    if (station.pendingOutput === "setting:" + code) return station.pendingValue
    var settings = station.telemetry.settings
    return settings ? settings[code] : undefined
  }

  // Changes a station setting; see `pecron-bridge setting`. value is a bool
  // for an on/off setting, else the option's index.
  function setSetting(code, value) {
    if (!station.online || station.pendingOutput !== "") return
    cancelConfirm()
    station.errorText = ""
    station.pendingOutput = "setting:" + code
    station.pendingValue = value
    actionProc.command = station.bridgeCommand(["setting", code,
      typeof value === "boolean" ? (value ? "on" : "off") : String(value)])
    actionProc.running = true
  }

  function cancelConfirm() {
    confirmTimer.stop()
    station.confirmOutput = ""
    station.confirmSecondsLeft = 0
  }

  onOpenedChanged: {
    if (opened) {
      station.now = Date.now()
      station.refresh()
    } else {
      station.cancelConfirm()
    }
  }

  Process {
    id: pollProc
    command: station.bridgeCommand(["status"])
    onStarted: station.pollVersion = station.settingsVersion
    onExited: {
      if (!station.pollAgain) return
      station.pollAgain = false
      Qt.callLater(station.refresh)
    }
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: station.handlePoll(text) }
  }

  Process {
    id: forgetProc
    command: station.bridgeCommand(["forget"])
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: station.handleForget(text) }
  }

  Process {
    id: transportProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: station.handleTransport(text) }
  }

  Process {
    id: unlockProc
    command: station.bridgeCommand(["unlock"])
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: station.handleUnlock(text) }
  }

  Process {
    id: cloudProc
    property string payload: ""
    stdinEnabled: true
    onStarted: {
      write(payload + "\n")
      payload = ""
    }
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: station.handleCloud(text) }
  }

  Process {
    id: ipModeProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: station.handleIpMode(text) }
  }

  Process {
    id: actionProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: station.handleAction(text) }
  }

  Timer {
    interval: (station.opened ? 15 : station.pollSeconds) * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: station.refresh()
  }

  Timer {
    interval: 1000
    running: station.opened
    repeat: true
    onTriggered: station.now = Date.now()
  }

  Timer {
    id: confirmTimer
    interval: 1000
    repeat: true
    onTriggered: {
      station.confirmSecondsLeft -= 1
      if (station.confirmSecondsLeft <= 0) station.cancelConfirm()
    }
  }
}
