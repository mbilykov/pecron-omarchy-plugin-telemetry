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
      page.errorText = result.error || "Setup failed"
      page.errorKind = result.setup || result.store || ""
      if (page.errorKind === "session") page.step = "login"
      if (sent === "search") page.manualIp = true
      return
    }
    if (sent === "login" || sent === "find") {
      var list = result.devices || []
      // A key lookup that finds nothing is an error, so its list is never
      // empty; only sign-in falls through to the Device Key form.
      if (sent === "login") page.devices = list
      else if (list.length > 1) page.devices = list
      var next = Model.stepForDevices(list)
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
        text: "Connect a station"
        color: page.fg
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.title
        font.bold: true
      }

      Caption {
        theme: page.theme
        text: page.step === "login" ? "1 / 3 · SIGN IN"
          : page.step === "ip" ? "3 / 3 · NETWORK"
          : "2 / 3 · STATION"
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
      tooltipText: "Back"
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
        ? "Sign in with your Pecron app account. It fetches the station's key, and is kept, encrypted on this computer, for the cloud."
        : "Sign in with your Pecron app account. It is used once, to fetch the station's key, and the password is not saved."
    }

    TextField {
      id: emailField
      width: parent.width
      foreground: page.fg
      placeholderText: "Email"
      inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase
      enabled: !page.busy
      onAccepted: passwordField.forceActiveFocus()
    }

    TextField {
      id: passwordField
      width: parent.width
      foreground: page.fg
      password: true
      placeholderText: "Password"
      enabled: !page.busy
      onAccepted: page.signIn()
    }

    Dropdown {
      width: parent.width
      label: "REGION"
      value: page.region
      options: Model.REGIONS
      foreground: page.fg
      fontFamily: page.theme.fontFamily
      onChanged: function(value) { page.region = value }
    }

    CheckRow {
      theme: page.theme
      width: parent.width
      label: "Also use the Pecron cloud"
      hint: "reach the station from anywhere; keeps the password"
      checked: page.keepCloud
      last: true
      onToggled: if (!page.busy) page.keepCloud = !page.keepCloud
    }

    Button {
      text: "Sign in"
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

    Note { theme: page.theme; text: "Choose the station to show." }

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
      text: "Enter a Device Key instead"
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
      text: "Enter the station's Device Key. It is in the Pecron app under Device → Settings → Device Info, as 12 characters such as AABBCCDDEEFF; some versions call it Device Code."
    }

    TextField {
      id: keyField
      width: parent.width
      foreground: page.fg
      placeholderText: "Device Key"
      inputMethodHints: Qt.ImhUppercaseOnly | Qt.ImhNoPredictiveText
      enabled: !page.busy
      onAccepted: page.findKey()
    }

    Button {
      text: "Find station"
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
        ? "Enter the station's IP address on your Wi-Fi. Your router's list of clients shows it; reserve it there so it does not change."
        : "The station is looked for on this computer's network. It needs to be on and on the same Wi-Fi."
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
        text: "Connect"
        bordered: true
        focusable: true
        foreground: page.fg
        fontFamily: page.theme.fontFamily
        onClicked: page.connect(ipField.text, false)
      }

      // The station may simply be off; its key is worth keeping anyway.
      Button {
        visible: page.manualIp && page.errorKind === "unreachable"
        text: "Save anyway"
        bordered: true
        focusable: true
        foreground: page.fg
        fontFamily: page.theme.fontFamily
        onClicked: page.connect(ipField.text, true)
      }

      Button {
        text: "Search again"
        bordered: true
        focusable: true
        foreground: page.fg
        fontFamily: page.theme.fontFamily
        onClicked: page.search()
      }

      Button {
        visible: !page.manualIp
        text: "Enter IP"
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

      Note { theme: page.theme; text: Model.setupBusyText(page.sentStep) }

      Note {
        visible: page.progressText !== ""
        theme: page.theme
        text: page.progressText
        opacity: 0.5
      }
    }
  }

  Text {
    visible: !page.busy && page.errorText !== ""
    width: parent.width
    textFormat: Text.PlainText
    text: page.errorText
    color: page.theme.warning
    wrapMode: Text.Wrap
    font.family: page.theme.fontFamily
    font.pixelSize: Style.font.bodySmall
  }
}
