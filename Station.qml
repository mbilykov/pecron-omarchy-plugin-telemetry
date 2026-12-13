pragma ComponentBehavior: Bound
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
  // The widget's Strings, for the switches' state lines.
  property var strings: null
  property bool opened: false
  // The panel's Grid voltage, "230" or "110": the bridge picks the station's
  // spec-sheet ratings for it.
  property string grid: Model.DEFAULT_GRID
  // The panel's Temperature setting, "C" or "F"; see Model.temperature.
  property string temperatureUnit: "C"
  // The chart's span, "1h", "6h" or "24h"; see Model.CHART_SPANS. The bridge
  // returns the chart for it with every reading.
  property string chartSpan: Model.DEFAULT_CHART_SPAN

  // A station was just connected; suggested holds the settings its account
  // region suggests, gridVoltage and temperatureUnit, for the panel to save.
  signal connected(var suggested)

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
  // store: "locked", "unavailable" or "missing". See Model.STORE_ISSUES.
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
  // "ac" or "dc" while a switch runs, or "all" while switchOffAll runs.
  // Polls wait for it.
  property string pendingOutput: ""
  // Station settings changed in the panel, code → value: queued ones wait
  // for clicks to settle, sending ones are out to the station in one write.
  // Both show over the reading until it confirms them; polls go on.
  property var queuedSettings: ({})
  property var sendingSettings: ({})
  readonly property bool settingPending: Object.keys(queuedSettings).length > 0
    || Object.keys(sendingSettings).length > 0
  // How long after the last click the queued settings go out together.
  readonly property int settingsBatchDelay: 1500
  property bool pendingState: false
  property string confirmOutput: ""
  // How long the second click is awaited, and the whole seconds left of it.
  readonly property int confirmSeconds: 5
  property int confirmSecondsLeft: 0

  readonly property bool online: updatedAt > 0 && failures < offlineAfterFailures && storeIssue === ""
  // The last poll found the station asleep over Bluetooth: no readings
  // until an output is turned on, though a switch still reaches it.
  property bool asleep: false
  // The outputs can be switched: online, or asleep, to wake it.
  readonly property bool switchable: online || (asleep && storeIssue === "")
  // The outputs the station has a switch for, as the bridge reports them.
  readonly property var outputs: Array.isArray(telemetry.outputs) ? telemetry.outputs : ["ac", "dc"]

  // Turning one of these off always takes a second click, load or not: the
  // station reads small loads as 0 W, so a load can't be ruled out.
  readonly property var guardedOutputs: ["ac"]

  function needsConfirm(output) {
    return station.guardedOutputs.indexOf(output) >= 0 || station.telemetry[output + "_out_w"] > 0
  }

  function bridgeCommand(args) {
    return [station.bridgePath, "--grid", station.grid, "--chart-span", station.chartSpan].concat(args)
  }

  // A new span shows at once, from the history as it stands: no session
  // with the station, which a reading would cost.
  onChartSpanChanged: if (station.configured && station.updatedAt > 0 && !historyProc.running) historyProc.running = true

  function handleHistory(raw) {
    var result = Model.parseResult(raw)
    if (result.ok && result.history && Model.hasTelemetry(station.telemetry))
      station.telemetry = Object.assign({}, station.telemetry, { history: result.history })
    // The span changed again while this one was read.
    if (result.history && result.history.chart_span !== Model.chartSpanSeconds(station.chartSpan))
      Qt.callLater(function() { historyProc.running = true })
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
      // A poll that started before the span changed brings the old chart:
      // the one read for the new span stays until the next poll.
      const held = station.telemetry.history
      const span = Model.chartSpanSeconds(station.chartSpan)
      if (result.history && result.history.chart_span !== span && held && held.chart_span === span)
        result.history = held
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
    station.asleep = !result.ok && result.asleep === true
    if (result.ok) {
      station.errorText = ""
    } else {
      // A locked keyring says nothing about the station itself.
      if (!result.store) station.failures += 1
      station.errorText = result.error || station.strings.t("notice.bridgeFailed")
    }
  }

  function handleAction(raw) {
    var result = applyResult(raw)
    // Switched and confirmed, or at least sent: it is awake now, or the
    // next poll says it still sleeps.
    if (result.ok || result.sent) station.asleep = false
    station.errorText = result.ok ? "" : (result.error || station.strings.t("notice.bridgeFailed"))
    station.pendingOutput = ""
    station.switchFinished(result.ok === true, result.sent === true)
  }

  // The answer of a successful `setup` connect step, which carries a reading.
  function setupFinished(raw) {
    station.skipPoll = pollProc.running
    station.failures = 0
    var result = applyResult(raw)
    station.configured = true
    station.errorText = ""
    if (result.grid) station.connected({
      gridVoltage: Model.gridSetting(result.grid),
      temperatureUnit: Model.regionTemperature(result.region)
    })
  }

  // Removes the config and the station's key; see `pecron-bridge forget`.
  function forget() {
    cancelConfirm()
    if (!forgetProc.running) forgetProc.running = true
  }

  function handleForget(raw) {
    var result = Model.parseResult(raw)
    if (!result.ok) {
      station.errorText = result.error || station.strings.t("notice.bridgeFailed")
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
      station.transportError = result.error || station.strings.t("notice.bridgeFailed")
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
      station.unlockError = result.error || station.strings.t("notice.bridgeFailed")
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
      station.cloudError = result.error || station.strings.t("notice.bridgeFailed")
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
      station.errorText = result.error || station.strings.t("notice.bridgeFailed")
      return
    }
    station.telemetry = Object.assign({}, station.telemetry, { lan_ip_mode: result.lan_ip_mode })
    station.settingsChanged()
  }

  // Puts the guarded Shutdown and Reboot rows in the Omarchy menu, or takes
  // them out; see `pecron-bridge power-guard`. Safe to repeat: the bridge
  // writes only what changed.
  property string powerGuardError: ""
  property bool powerGuardAgain: false

  function syncPowerGuard(on) {
    if (powerGuardProc.running) {
      station.powerGuardAgain = true
      return
    }
    powerGuardProc.command = station.bridgeCommand(["power-guard", on ? "on" : "off"])
    powerGuardProc.running = true
  }

  signal powerGuardSynced()

  function handlePowerGuard(raw) {
    var result = Model.parseResult(raw)
    station.powerGuardError = result.ok ? "" : (result.error || station.strings.t("notice.bridgeFailed"))
    if (station.powerGuardAgain) {
      station.powerGuardAgain = false
      station.powerGuardSynced()
    }
  }

  // A poll already running is stale now; see settingsVersion.
  function settingsChanged() {
    station.settingsVersion += 1
    if (pollProc.running) station.pollAgain = true
    else station.refresh()
  }

  // The ratings come with the reading, so a new grid takes a fresh one. Only
  // once there is a station to read.
  onGridChanged: if (station.configured && station.updatedAt > 0) station.settingsChanged()

  // Sent when a switch the panel asked for is done, ok or not. sent: not
  // confirmed, but sent, and nothing was heard from the station after it.
  signal switchFinished(bool ok, bool sent)

  // This output is being switched, on its own or with the rest.
  function switching(output) {
    return station.pendingOutput === output || station.pendingOutput === "all"
  }

  // The outputs on now, as the panel shows them.
  function outputsOn() {
    return station.outputs.filter(function(output) { return station.isOn(output) })
  }

  function isOn(output) {
    if (station.switching(output)) return station.pendingState
    return station.telemetry[output + "_on"] === true
  }

  function outputDetail(output) {
    if (station.switching(output)) return station.strings.t("output.switching")
    if (!station.isOn(output)) return station.strings.t("output.offRow")
    return output === "ac" ? Model.acDetail(station.strings, station.telemetry) : ""
  }

  // Shown on the row while it waits for the second click.
  function confirmText(output) {
    var name = output.toUpperCase()
    return station.telemetry[output + "_out_w"] > 0
      ? station.strings.t("output.confirmLoad", name)
      : station.strings.t("output.confirm", name)
  }

  function requestToggle(output) {
    if (!station.switchable || station.pendingOutput !== "") return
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

  // Turns every output that is on off in one write, with no second click:
  // the caller has asked already. False when there is nothing to do or the
  // station is busy; else switchFinished follows.
  function switchOffAll() {
    var on = station.outputsOn()
    if (!station.switchable || station.pendingOutput !== "" || on.length === 0) return false
    cancelConfirm()
    station.errorText = ""
    station.pendingOutput = "all"
    station.pendingState = false
    actionProc.command = station.bridgeCommand(["set"].concat(on, ["off"]))
    actionProc.running = true
    return true
  }

  // A station setting, as shown: queued, else being sent, else the reading's.
  function settingValue(code) {
    if (code in station.queuedSettings) return station.queuedSettings[code]
    if (code in station.sendingSettings) return station.sendingSettings[code]
    var settings = station.telemetry.settings
    return settings ? settings[code] : undefined
  }

  function isSettingPending(code) {
    return code in station.queuedSettings || code in station.sendingSettings
  }

  // Queues a station setting; value is a bool for an on/off setting, else
  // the option's value. Clicks on one setting keep only the last value, and
  // one that ends where the station already is leaves the queue.
  function setSetting(code, value) {
    if (!station.online) return
    station.errorText = ""
    var queued = Object.assign({}, station.queuedSettings)
    var settings = station.telemetry.settings || {}
    var current = code in station.sendingSettings ? station.sendingSettings[code] : settings[code]
    if (value === current) delete queued[code]
    else queued[code] = value
    station.queuedSettings = queued
    if (Object.keys(queued).length > 0) settingsTimer.restart()
    else settingsTimer.stop()
  }

  // Sends the queue in one `pecron-bridge settings` run; clicks meanwhile
  // queue up for the next.
  function flushSettings() {
    var codes = Object.keys(station.queuedSettings)
    if (codes.length === 0 || settingsProc.running) return
    // An AC/DC switch holds the station; go right after it.
    if (station.pendingOutput !== "") {
      settingsTimer.restart()
      return
    }
    var args = ["settings"]
    for (let i = 0; i < codes.length; i++) {
      let value = station.queuedSettings[codes[i]]
      args.push(codes[i] + "=" + (typeof value === "boolean" ? (value ? "on" : "off") : String(value)))
    }
    station.sendingSettings = station.queuedSettings
    station.queuedSettings = ({})
    // A poll already running read the settings before this write.
    station.settingsVersion += 1
    settingsProc.command = station.bridgeCommand(args)
    settingsProc.running = true
  }

  function handleSettings(raw) {
    var result = applyResult(raw)
    station.errorText = result.ok ? "" : (result.error || station.strings.t("notice.bridgeFailed"))
    station.sendingSettings = ({})
    if (Object.keys(station.queuedSettings).length > 0) settingsTimer.restart()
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
    id: historyProc
    command: station.bridgeCommand(["history"])
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: station.handleHistory(text) }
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
    id: powerGuardProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: station.handlePowerGuard(text) }
  }

  Process {
    id: settingsProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: station.handleSettings(text) }
  }

  Timer {
    id: settingsTimer
    interval: station.settingsBatchDelay
    onTriggered: station.flushSettings()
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
