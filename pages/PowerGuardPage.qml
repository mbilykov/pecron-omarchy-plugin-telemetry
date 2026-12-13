pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../components"

// Asked before the computer shuts down or reboots from the Omarchy menu while
// the station's outputs are on: turn them off first, go ahead anyway, or
// cancel. Panel.qml opens it through the michael.pecron.power IPC target and
// runs the action the page asks for.
Column {
  id: page
  required property Theme theme
  required property var station
  // "shutdown" or "reboot".
  property string action: "shutdown"
  // The outputs are being turned off, and the action follows if that works.
  property bool switchingOff: false
  // Turning them off failed; the station's error shows until the next try.
  property bool failed: false
  signal proceedRequested()
  signal cancelRequested()

  readonly property color fg: theme.foreground
  readonly property var tr: theme.strings
  readonly property var outputsOn: station.outputsOn()
  // The outputs being turned off, kept from the click: while the switch
  // runs the station reads them as off already.
  property var switchedOutputs: []
  readonly property string switchedNames: switchedOutputs.map(function(output) { return output.toUpperCase() })
    .join(tr.t("guard.and"))
  readonly property string what: action === "reboot" ? "reboot" : "shutdown"

  spacing: Style.space(18)

  // The keyboard cursor over the buttons, top to bottom: turn off first, go
  // ahead, cancel. It starts on the first, the safe choice, and skips a
  // button that is hidden or disabled; the mouse moves it too.
  property int cursor: 0
  // The button under the cursor wears a thick border in the theme's accent;
  // the theme's own cursor border can be too close to the text to tell.
  readonly property var cursorBorder: Border.flat(Commons.Color.accent, Math.max(2, Style.normalBorderWidth * 2))
  function borderFor(button) {
    return button.hasCursor ? page.cursorBorder : Border.controlSpec("normal", button.foreground, button.accent)
  }
  readonly property var buttons: [offFirstButton, goButton, cancelButton]
  function usable(index) { return buttons[index].visible && buttons[index].enabled }
  readonly property int cursorIndex: {
    for (let step = 0; step < buttons.length; step++) {
      let index = (cursor + step) % buttons.length
      if (usable(index)) return index
    }
    return -1
  }

  function moveCursor(direction) {
    var from = page.cursorIndex < 0 ? 0 : page.cursorIndex
    for (let step = 1; step <= page.buttons.length; step++) {
      let index = (from + direction * step + page.buttons.length * step) % page.buttons.length
      if (page.usable(index)) {
        page.cursor = index
        return
      }
    }
  }

  // Up and Down, j and k, Tab and Shift+Tab move the cursor; Enter or Space
  // presses its button; Esc cancels. True when the key was used.
  function handleKey(event) {
    if (event.key === Qt.Key_Escape) {
      page.cancelRequested()
    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab || event.text === "j") {
      page.moveCursor(1)
    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || event.text === "k") {
      page.moveCursor(-1)
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
      if (page.cursorIndex >= 0) page.buttons[page.cursorIndex].clicked()
    } else {
      return false
    }
    return true
  }

  function switchOffAndProceed() {
    if (page.outputsOn.length === 0) {
      page.proceedRequested()
      return
    }
    page.failed = false
    page.switchedOutputs = page.outputsOn
    page.switchingOff = page.station.switchOffAll()
  }

  onVisibleChanged: if (!visible) {
    switchingOff = false
    failed = false
    cursor = 0
  }

  Connections {
    target: page.station
    function onSwitchFinished(ok, sent) {
      if (!page.switchingOff) return
      page.switchingOff = false
      // Sent, then silence: most likely the outputs went off and took the
      // station's link with them, as when they power the router. The
      // computer is going down anyway, so the action goes ahead.
      if (ok || sent) page.proceedRequested()
      else page.failed = true
    }
  }

  Row {
    width: parent.width
    spacing: Style.space(10)

    Text {
      id: guardIcon
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: String.fromCodePoint(page.what === "reboot" ? 0xF0709 : 0xF0425) // restart / power
      color: page.theme.warning
      font.family: page.theme.fontFamily
      font.pixelSize: Style.font.iconLarge
    }

    Text {
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - guardIcon.width - parent.spacing
      textFormat: Text.PlainText
      text: page.tr.t("guard." + page.what + ".title")
      color: page.fg
      font.family: page.theme.fontFamily
      font.pixelSize: Style.font.title
      font.bold: true
      wrapMode: Text.Wrap
    }
  }

  // Which outputs are on, from the latest reading; a poll may turn it to
  // none, and the buttons follow. While they turn off, which ones, and what
  // comes after.
  Text {
    width: parent.width
    textFormat: Text.PlainText
    text: page.switchingOff ? page.tr.t("guard." + page.what + ".switchingOff", page.switchedNames)
      : page.outputsOn.length === 0 ? page.tr.t("guard.allOff")
      : page.tr.t("guard.stillOn", page.outputsOn.map(function(output) { return output.toUpperCase() })
        .join(page.tr.t("guard.and")))
    color: page.switchingOff || page.outputsOn.length === 0 ? page.fg : page.theme.warning
    font.family: page.theme.fontFamily
    font.pixelSize: Style.font.body
    font.bold: page.outputsOn.length > 0 && !page.switchingOff
    wrapMode: Text.Wrap
  }

  Note {
    theme: page.theme
    visible: page.outputsOn.length > 0 && !page.switchingOff
    text: page.tr.t("guard.hint")
  }

  // The outputs did not turn off; the station's error, and the choice again.
  Text {
    width: parent.width
    visible: page.failed
    textFormat: Text.PlainText
    text: String.fromCodePoint(0xF0026) + "  " // alert
      + (page.station.errorText || page.tr.t("notice.bridgeFailed"))
    color: page.theme.warning
    font.family: page.theme.fontFamily
    font.pixelSize: Style.font.bodySmall
    wrapMode: Text.Wrap
  }

  Column {
    width: parent.width
    spacing: Style.space(8)

    Button {
      id: offFirstButton
      borderSpec: page.borderFor(offFirstButton)
      width: parent.width
      visible: page.outputsOn.length > 0 || page.switchingOff
      hasCursor: page.cursorIndex === 0
      onHovered: function(isHovered) { if (isHovered && enabled) page.cursor = 0 }
      text: page.switchingOff ? page.tr.t("guard.wait") : page.tr.t("guard." + page.what + ".offFirst")
      iconText: page.switchingOff ? String.fromCodePoint(0xF0450) : "" // refresh
      iconSpinning: page.switchingOff
      bordered: true
      foreground: page.fg
      fontFamily: page.theme.fontFamily
      enabled: !page.switchingOff && page.station.online
      onClicked: page.switchOffAndProceed()
    }

    // Hidden while the outputs turn off: the action follows by itself.
    Button {
      id: goButton
      borderSpec: page.borderFor(goButton)
      width: parent.width
      visible: !page.switchingOff
      hasCursor: page.cursorIndex === 1
      onHovered: function(isHovered) { if (isHovered) page.cursor = 1 }
      text: page.outputsOn.length > 0 ? page.tr.t("guard." + page.what + ".anyway") : page.tr.t("guard." + page.what + ".go")
      bordered: true
      // In the warning color while it leaves outputs on.
      foreground: page.outputsOn.length > 0 ? page.theme.warning : page.fg
      fontFamily: page.theme.fontFamily
      enabled: !page.switchingOff
      onClicked: page.proceedRequested()
    }

    Button {
      id: cancelButton
      borderSpec: page.borderFor(cancelButton)
      width: parent.width
      hasCursor: page.cursorIndex === 2
      onHovered: function(isHovered) { if (isHovered) page.cursor = 2 }
      text: page.tr.t("common.cancel")
      bordered: true
      foreground: page.fg
      fontFamily: page.theme.fontFamily
      onClicked: page.cancelRequested()
    }
  }
}
