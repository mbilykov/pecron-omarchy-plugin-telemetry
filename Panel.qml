import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "components"
import "pages"
import "Model.js" as Model

// Bar widget and panel for a Pecron power station. The station's state lives
// in Station.qml, the widget's settings in Preferences.qml, and the panel
// pages under pages/: readings, settings, and setup while no station is
// connected.
Panel {
  id: root
  moduleName: "michael.pecron"
  ipcTarget: "michael.pecron"

  property bool settingsOpen: false
  // "shutdown" or "reboot" while the panel asks before it, else "".
  property string powerAsk: ""
  // Index into stationState.outputs of the row under the keyboard cursor, or -1.
  property int cursorIndex: -1

  // The bar's icons and values turn the theme's green while charging, its
  // yellow at low charge and red, the bar's own urgent colour, near empty;
  // see Model.chargeLevel.
  readonly property string chargeLevel: Model.chargeLevel(stationState.telemetry, stationState.online,
    widgetPrefs.lowChargeColor ? widgetPrefs.lowCharge : 0,
    widgetPrefs.criticalChargeColor ? widgetPrefs.criticalCharge : 0,
    widgetPrefs.chargingColor)
  readonly property color chargeColor: chargeLevel === "critical" ? widgetTheme.urgent
    : chargeLevel === "charging" ? widgetTheme.positive : widgetTheme.caution

  readonly property bool showText: (stationState.online || !stationState.configured) && !(root.bar && root.bar.vertical)

  implicitWidth: showText ? textButton.implicitWidth : button.implicitWidth
  implicitHeight: showText ? textButton.implicitHeight : button.implicitHeight

  onOpenedChanged: {
    if (opened) {
      root.cursorIndex = -1
    } else {
      root.settingsOpen = false
    }
  }

  // The Omarchy menu's Shutdown and Reboot rows land here while the power
  // guard is on; see `pecron-bridge power-guard`. With an output on, a
  // dialog in the middle of the focused screen asks first; else the action
  // runs at once.
  ShellIpc {
    target: "michael.pecron.power"

    function ask(action: string): void { root.askPower(action) }
  }

  function askPower(action) {
    if (action !== "shutdown" && action !== "reboot") return
    if (!widgetPrefs.powerGuard || !stationState.online || stationState.outputsOn().length === 0) {
      root.runPower(action)
      return
    }
    root.close()
    root.powerAsk = action
  }

  function runPower(action) {
    root.powerAsk = ""
    Quickshell.execDetached(["omarchy-system", action])
  }

  Strings {
    id: widgetStrings
    setting: widgetPrefs.language
  }

  Station {
    id: stationState
    strings: widgetStrings
    opened: root.opened
    pollSeconds: widgetPrefs.pollSeconds
  }

  Preferences {
    id: widgetPrefs
    host: root
    onPowerGuardChanged: stationState.syncPowerGuard(powerGuard)
  }

  // The menu's rows follow the setting, also when it was changed with the
  // shell stopped or the rows were edited by hand. A change made while a
  // sync ran is synced again once it ends.
  Component.onCompleted: stationState.syncPowerGuard(widgetPrefs.powerGuard)

  Connections {
    target: stationState
    function onPowerGuardSynced() { stationState.syncPowerGuard(widgetPrefs.powerGuard) }
  }

  Theme {
    id: widgetTheme
    foreground: root.bar.foreground
    fontFamily: root.bar.fontFamily
    strings: widgetStrings
  }

  function onBarPressed(b) {
    if (b === Qt.MiddleButton) stationState.refresh()
    else root.toggle()
  }

  WidgetButton {
    id: textButton
    anchors.fill: parent
    visible: root.showText
    bar: root.bar
    readonly property var parts: Model.barParts(widgetStrings, stationState.telemetry, widgetPrefs.barItems, widgetPrefs.powerUnit)
    // The bar's icon size rather than body text, matching the laptop's own
    // battery indicator next to it.
    fontSize: Style.bar.iconFont
    // Values are drawn by valuesRow; the label is the fallback icon when no
    // value is chosen.
    readonly property bool drawn: !stationState.configured || parts.length > 0
    text: !stationState.configured ? Model.SIGN_IN_LABEL : Model.icon(stationState.telemetry.state, true)
    tooltipText: ""
    // Colours the lone icon when no value is chosen.
    active: root.chargeLevel !== ""
    activeColor: root.chargeColor
    onPressed: function(b) { root.onBarPressed(b) }

    // The sign-in label and its icon, and each value and its icon, are drawn
    // apart with a third of a character between them: the bar font has no
    // narrow space, and a full one leaves the icon adrift.
    labelVisible: !drawn
    fixedWidth: !drawn ? -1
      : (stationState.configured ? valuesRow.implicitWidth : signInRow.implicitWidth)
        + Style.spaceReal(textButton.horizontalMargin) * 2

    Row {
      id: valuesRow
      visible: stationState.configured && textButton.parts.length > 0
      anchors.centerIn: parent
      spacing: Math.round(textButton.fontSize * 0.75)

      Repeater {
        model: textButton.parts

        Row {
          required property var modelData
          spacing: Math.round(textButton.fontSize * 0.3)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: modelData.icon
            color: root.chargeLevel !== "" ? root.chargeColor : textButton.foreground
            font.family: textButton.fontFamily
            font.pixelSize: textButton.fontSize
            renderType: Text.NativeRendering
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: modelData.text
            color: root.chargeLevel !== "" ? root.chargeColor : textButton.foreground
            font.family: textButton.fontFamily
            font.pixelSize: textButton.fontSize
            renderType: Text.NativeRendering
          }
        }
      }
    }

    Row {
      id: signInRow
      visible: !stationState.configured
      anchors.centerIn: parent
      spacing: Math.round(signInText.font.pixelSize * 0.3)

      Text {
        id: signInText
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: Model.SIGN_IN_LABEL
        color: textButton.foreground
        font.family: textButton.fontFamily
        font.pixelSize: textButton.fontSize
        renderType: Text.NativeRendering
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: Model.icon("", false, "", false)
        color: textButton.foreground
        font.family: textButton.fontFamily
        font.pixelSize: textButton.fontSize
        renderType: Text.NativeRendering
      }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    visible: !root.showText
    bar: root.bar
    text: Model.icon(stationState.telemetry.state, stationState.online, stationState.storeIssue, stationState.configured)
    tooltipText: ""
    active: root.chargeLevel !== ""
    activeColor: root.chargeColor
    onPressed: function(b) { root.onBarPressed(b) }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.showText ? textButton : button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: (setupPage.visible && setupPage.focusItem)
      || (settingsPage.visible && settingsPage.focusItem) || keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(440))
    contentHeight: panel.fittedContentHeight(pageScroll.contentHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      // The forms' fields need every key, j and k included.
      blocked: setupPage.visible || (settingsPage.visible && settingsPage.focusItem !== null)

      // The settings page is mouse-only for now; arrows and Enter work the
      // output switches on the readings page.
      onMoveRequested: function(dx, dy) {
        if (root.settingsOpen) return
        if (dy !== 0) root.cursorIndex = dy > 0 ? 1 : 0
        else if (root.cursorIndex < 0) root.cursorIndex = 0
      }
      onActivateRequested: {
        if (!root.settingsOpen && root.cursorIndex >= 0) stationState.requestToggle(stationState.outputs[root.cursorIndex])
      }
      onCloseRequested: {
        if (root.settingsOpen) root.settingsOpen = false
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }

      // The panel is capped at the screen's height, so a page taller than
      // that scrolls, by wheel or drag.
      Flickable {
        id: pageScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: setupPage.visible ? setupPage.implicitHeight
          : root.settingsOpen ? settingsPage.implicitHeight : readings.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        // Down just far enough for an opened block's bottom to show.
        function reveal(item) {
          Qt.callLater(function() {
            var bottom = item.mapToItem(pageScroll.contentItem, 0, item.height).y
            var most = Math.max(0, pageScroll.contentHeight - pageScroll.height)
            pageScroll.contentY = Math.min(most, Math.max(pageScroll.contentY, bottom - pageScroll.height))
          })
        }

        // The readings page in the layout the settings name: B1 for "flow",
        // else A2.
        Loader {
          id: readings
          width: pageScroll.width
          visible: stationState.configured && !root.settingsOpen
          sourceComponent: widgetPrefs.layout === "flow" ? flowLayout : batteryFirstLayout
        }

        Component {
          id: batteryFirstLayout
          Readings {
            theme: widgetTheme
            station: stationState
            grid: widgetPrefs.grid
            hiddenBlocks: widgetPrefs.hiddenBlocks
            cursorIndex: root.cursorIndex
            onSettingsRequested: root.settingsOpen = true
            onRevealRequested: function(item) { pageScroll.reveal(item) }
          }
        }

        Component {
          id: flowLayout
          FlowReadings {
            theme: widgetTheme
            station: stationState
            grid: widgetPrefs.grid
            hiddenBlocks: widgetPrefs.hiddenBlocks
            cursorIndex: root.cursorIndex
            onSettingsRequested: root.settingsOpen = true
            onRevealRequested: function(item) { pageScroll.reveal(item) }
          }
        }

        SettingsPage {
          id: settingsPage
          width: pageScroll.width
          visible: stationState.configured && root.settingsOpen
          theme: widgetTheme
          station: stationState
          prefs: widgetPrefs
          onBackRequested: root.settingsOpen = false
        }

        SetupPage {
          id: setupPage
          width: pageScroll.width
          visible: !stationState.configured
          theme: widgetTheme
          station: stationState
          onCloseRequested: root.close()
        }
      }

      // Another page starts at its top.
      Connections {
        target: root
        function onSettingsOpenChanged() { pageScroll.contentY = 0 }
      }
    }
  }

  // The shutdown question, in the middle of the focused screen over a scrim,
  // as the shell asks for a password. The keys move over its buttons; Esc or
  // a click outside cancels.
  Theme {
    id: dialogTheme
    foreground: Commons.Color.popups.text
    fontFamily: Style.font.family
    strings: widgetStrings
  }

  OverlayWindow {
    id: powerDialog
    shown: root.powerAsk !== ""
    WlrLayershell.namespace: "michael-pecron-power"

    // The window is made hidden, so the keys item's `focus: true` comes
    // before the surface is mapped and keys would land nowhere. Take focus
    // again once it shows; the overlay may map a fresh surface more than once.
    onVisibleChanged: if (visible) Qt.callLater(function() {
      if (powerDialog.shown) dialogKeys.forceActiveFocus()
    })

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.polkit.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.powerAsk = ""
    }

    BorderSurface {
      id: dialogCard
      anchors.centerIn: parent
      width: Math.min(Style.space(440) + Style.spacing.panelPadding * 2, parent.width - Style.gapsOut * 2)
      height: guardPage.implicitHeight + Style.spacing.panelPadding * 2
      radius: Style.cornerRadius
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))

      // Clicks on the card stay on it.
      MouseArea { anchors.fill: parent }

      Item {
        id: dialogKeys
        anchors.fill: parent
        focus: powerDialog.shown
        Keys.onPressed: function(event) { event.accepted = guardPage.handleKey(event) }
      }

      PowerGuardPage {
        id: guardPage
        anchors.fill: parent
        anchors.margins: Style.spacing.panelPadding
        theme: dialogTheme
        station: stationState
        action: root.powerAsk || "shutdown"
        visible: powerDialog.shown
        onProceedRequested: root.runPower(root.powerAsk)
        onCancelRequested: root.powerAsk = ""
      }
    }
  }
}
