pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Ui
import "../components"
import "../Model.js" as Model

// Connects a station from the panel, as pecron-monitor's --setup does: sign
// in, pick the station, find it on the network or take its IP. Each step is one run of
// `pecron-bridge setup`, with the request on stdin so the password never
// becomes a process argument.
Column {
  id: page
  required property Theme theme
  required property var station
  signal closeRequested()

  // "login", "devices", "key" or "ip".
  property string step: "login"
  property bool busy: false
  // The bridge step in flight, for the busy text and the answer.
  property string sentStep: ""
  // The bridge's latest progress line for that step, if it sends any.
  property string progressText: ""
  property string errorText: ""
  // The bridge's "setup" or "store" field for the last failure.
  property string errorKind: ""
  property var devices: []
  property var chosen: null
  property string region: Model.DEFAULT_REGION
  // The IP field shows once a search has failed, or on request.
  property bool manualIp: false
  // Keep the account for the cloud transport, as Use the Pecron cloud does.
  property bool keepCloud: false

  readonly property color fg: theme.foreground
  // The widget's Strings: tr.t(key) is text in the user's language.
  readonly property var tr: theme.strings
  // What takes the keyboard when the panel opens on this step.
  readonly property Item focusItem: step === "login" ? emailField
    : step === "key" ? keyField
    : step === "ip" && page.manualIp ? ipField
    : null

  spacing: Style.space(14)

  Keys.onEscapePressed: page.closeRequested()

  function send(request, label) {
    if (page.busy) return
    page.busy = true
    page.sentStep = label || request.step
    page.progressText = ""
    page.errorText = ""
    page.errorKind = ""
    setupProc.payload = JSON.stringify(request)
    setupProc.running = true
  }

  function signIn() {
    page.send({ step: "login", email: emailField.text, password: passwordField.text,
      region: page.region, cloud: page.keepCloud })
  }

  function findKey() {
    page.send({ step: "find", device_key: keyField.text })
  }

  // With no IP the bridge searches the network for the station.
  function connect(ip, force) {
    if (!page.chosen) return
    page.send({
      step: "connect",
      device_key: page.chosen.device_key,
      product_key: page.chosen.product_key,
      name: page.chosen.name,
      lan_ip: ip,
      force: force === true
    }, ip === "" ? "search" : "connect")
  }

  function search() {
    page.connect("", false)
  }

  function choose(device) {
    page.chosen = device
    page.manualIp = false
    page.errorText = ""
    page.errorKind = ""
    page.step = "ip"
    page.search()
  }

  function goTo(step) {
    page.errorText = ""
    page.errorKind = ""
    page.step = step
  }

  function back() {
    if (page.step === "ip" && page.devices.length > 1) page.goTo("devices")
    else if (page.step === "ip" && page.devices.length === 0) page.goTo("key")
    else page.goTo("login")
  }

  function handle(raw) {
    var sent = page.sentStep
    page.busy = false
    page.sentStep = ""
    // The password is needed for one request only.
    if (sent === "login") passwordField.text = ""

    var result = Model.parseResult(raw)
    if (!result.ok) {
      page.errorText = result.error || page.tr.t("setup.failed")
      page.errorKind = result.setup || result.store || ""
      if (page.errorKind === "session") page.step = "login"
      if (sent === "search") page.manualIp = true
      return
    }
    if (sent === "login" || sent === "find") {
      let list = result.devices || []
      // A key lookup that finds nothing is an error, so its list is never
      // empty; only sign-in falls through to the Device Key form.
      if (sent === "login") page.devices = list
      else if (list.length > 1) page.devices = list
      let next = Model.stepForDevices(list)
      if (next === "ip") page.choose(list[0])
      else page.goTo(next)
    } else if (sent === "connect" || sent === "search") {
      page.station.setupFinished(raw)
      page.reset()
    }
  }

  function reset() {
    page.step = "login"
    page.devices = []
    page.chosen = null
    page.manualIp = false
    page.keepCloud = false
    page.errorText = ""
    page.errorKind = ""
    passwordField.text = ""
    keyField.text = ""
    ipField.text = ""
  }

  Process {
    id: setupProc
    property string payload: ""
    command: page.station.bridgeCommand(["setup"])
    stdinEnabled: true
    onStarted: {
      write(payload + "\n")
      payload = ""
    }
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: page.handle(text) }
    stderr: SplitParser {
      onRead: function(line) {
        var text = String(line)
        if (text.indexOf("progress: ") === 0) page.progressText = text.slice(10)
      }
    }
  }

  // Header: icon, title and the step.
  Item {
    width: parent.width
    implicitHeight: Math.max(setupLabels.implicitHeight, backButton.implicitHeight)

    Text {
      id: setupIcon
      textFormat: Text.PlainText
      text: String.fromCodePoint(0xF06A5) // power-plug
      color: page.fg
      font.family: page.theme.fontFamily
      font.pixelSize: Style.font.iconLarge
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
    }

    Column {
      id: setupLabels
      anchors.left: setupIcon.right
      anchors.leftMargin: Style.space(10)
      anchors.right: backButton.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(4)

      Text {
        textFormat: Text.PlainText
        text: page.tr.t("setup.title")
        color: page.fg
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.title
        font.bold: true
      }

      Caption {
        theme: page.theme
        text: page.step === "login" ? page.tr.t("setup.stepLogin")
          : page.step === "ip" ? page.tr.t("setup.stepNetwork")
          : page.tr.t("setup.stepStation")
      }
    }

    Button {
      id: backButton
      visible: page.step !== "login"
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      iconText: String.fromCodePoint(0xF004D) // arrow-left
      bordered: true
      foreground: page.fg
      fontFamily: page.theme.fontFamily
      tooltipText: page.tr.t("common.back")
      onClicked: if (!page.busy) page.back()
    }
  }

  // Step 1: the Pecron account.
  Column {
    visible: page.step === "login"
    width: parent.width
    spacing: Style.space(8)

    Note {
      theme: page.theme
      text: page.keepCloud
        ? page.tr.t("setup.loginCloud")
        : page.tr.t("setup.loginOnce")
    }

    TextField {
      id: emailField
      width: parent.width
      foreground: page.fg
      placeholderText: page.tr.t("common.email")
      inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase
      enabled: !page.busy
      onAccepted: passwordField.forceActiveFocus()
    }

    TextField {
      id: passwordField
      width: parent.width
      foreground: page.fg
      password: true
      placeholderText: page.tr.t("common.password")
      enabled: !page.busy
      onAccepted: page.signIn()
    }

    Dropdown {
      width: parent.width
      label: page.tr.t("setup.region")
      value: page.region
      options: Model.regions(page.tr)
      foreground: page.fg
      fontFamily: page.theme.fontFamily
      onChanged: function(value) { page.region = value }
    }

    CheckRow {
      theme: page.theme
      width: parent.width
      label: page.tr.t("setup.alsoCloud")
      hint: page.tr.t("setup.alsoCloudHint")
      checked: page.keepCloud
      last: true
      onToggled: if (!page.busy) page.keepCloud = !page.keepCloud
    }

    Button {
      text: page.tr.t("common.signIn")
      bordered: true
      focusable: true
      foreground: page.fg
      fontFamily: page.theme.fontFamily
      onClicked: page.signIn()
    }
  }

  // Step 2: one of several stations on the account.
  Column {
    visible: page.step === "devices"
    width: parent.width
    spacing: Style.space(6)

    Note { theme: page.theme; text: page.tr.t("setup.choose") }

    Repeater {
      model: page.devices

      Choice {
        required property var modelData
        theme: page.theme
        width: parent.width
        name: modelData.name
        hint: modelData.device_key
        selected: page.chosen !== null && page.chosen.device_key === modelData.device_key
          && page.chosen.product_key === modelData.product_key
        onPicked: page.choose(modelData)
      }
    }

    Button {
      text: page.tr.t("setup.enterKeyInstead")
      foreground: page.fg
      fontFamily: page.theme.fontFamily
      onClicked: page.goTo("key")
    }
  }

  // Step 2, when the account lists no station: look the Device Key up.
  Column {
    visible: page.step === "key"
    width: parent.width
    spacing: Style.space(8)

    Note {
      theme: page.theme
      text: page.tr.t("setup.keyNote")
    }

    TextField {
      id: keyField
      width: parent.width
      foreground: page.fg
      placeholderText: page.tr.t("setup.deviceKey")
      inputMethodHints: Qt.ImhUppercaseOnly | Qt.ImhNoPredictiveText
      enabled: !page.busy
      onAccepted: page.findKey()
    }

    Button {
      text: page.tr.t("setup.findStation")
      bordered: true
      focusable: true
      foreground: page.fg
      fontFamily: page.theme.fontFamily
      onClicked: page.findKey()
    }
  }

  // Step 3: where the station is on the Wi-Fi.
  Column {
    visible: page.step === "ip"
    width: parent.width
    spacing: Style.space(8)

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: page.chosen ? page.chosen.name + " · " + page.chosen.device_key : ""
      color: page.fg
      font.family: page.theme.fontFamily
      font.pixelSize: Style.font.body
      font.bold: true
      elide: Text.ElideRight
    }

    Note {
      theme: page.theme
      text: page.manualIp
        ? page.tr.t("setup.ipManual")
        : page.tr.t("setup.ipSearch")
    }

    TextField {
      id: ipField
      visible: page.manualIp
      width: parent.width
      foreground: page.fg
      placeholderText: "192.168.0.200"
      inputMethodHints: Qt.ImhPreferNumbers
      enabled: !page.busy
      onAccepted: page.connect(ipField.text, false)
      onVisibleChanged: if (visible) Qt.callLater(forceActiveFocus)
    }

    Row {
      spacing: Style.space(8)
      visible: !page.busy

      Button {
        visible: page.manualIp
        text: page.tr.t("setup.connect")
        bordered: true
        focusable: true
        foreground: page.fg
        fontFamily: page.theme.fontFamily
        onClicked: page.connect(ipField.text, false)
      }

      // The station may simply be off; its key is worth keeping anyway.
      Button {
        visible: page.manualIp && page.errorKind === "unreachable"
        text: page.tr.t("setup.saveAnyway")
        bordered: true
        focusable: true
        foreground: page.fg
        fontFamily: page.theme.fontFamily
        onClicked: page.connect(ipField.text, true)
      }

      Button {
        text: page.tr.t("setup.searchAgain")
        bordered: true
        focusable: true
        foreground: page.fg
        fontFamily: page.theme.fontFamily
        onClicked: page.search()
      }

      Button {
        visible: !page.manualIp
        text: page.tr.t("setup.enterIp")
        foreground: page.fg
        fontFamily: page.theme.fontFamily
        onClicked: page.manualIp = true
      }
    }
  }

  // What the bridge is doing, with a spinner so a long search does not
  // look frozen.
  Row {
    visible: page.busy
    width: parent.width
    spacing: Style.space(10)

    Text {
      id: spinner
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: String.fromCodePoint(0xF0772) // loading
      color: page.fg
      font.family: page.theme.fontFamily
      font.pixelSize: Style.font.body
      transformOrigin: Item.Center

      RotationAnimation on rotation {
        from: 0
        to: 360
        duration: 900
        loops: Animation.Infinite
        running: page.busy
      }
    }

    Column {
      width: parent.width - spinner.width - parent.spacing
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)

      Note { theme: page.theme; text: Model.setupBusyText(page.tr, page.sentStep) }

      Note {
        visible: page.progressText !== ""
        theme: page.theme
        text: page.progressText
        opacity: 0.5
      }
    }
  }

  Banner {
    visible: !page.busy && page.errorText !== ""
    width: parent.width
    theme: page.theme
    level: "error"
    notice: Model.errorNotice(page.tr, page.errorText)
  }
}
