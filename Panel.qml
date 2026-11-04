import QtQuick
import qs.Commons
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
  // Index into stationState.outputs of the row under the keyboard cursor, or -1.
  property int cursorIndex: -1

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

  Station {
    id: stationState
    opened: root.opened
    pollSeconds: widgetPrefs.pollSeconds
  }

  Preferences {
    id: widgetPrefs
    host: root
  }

  Theme {
    id: widgetTheme
    foreground: root.bar.foreground
    fontFamily: root.bar.fontFamily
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
    text: !stationState.configured ? Model.SIGN_IN_LABEL
      : Model.barText(stationState.telemetry, widgetPrefs.barItems, widgetPrefs.powerUnit) || Model.icon(stationState.telemetry.state, true)
    tooltipText: ""
    onPressed: function(b) { root.onBarPressed(b) }

    // While no station is connected the label and the sign-in icon are drawn
    // apart, with half a character between them: the bar font has no narrow
    // space, and a full one leaves the icon adrift.
    labelVisible: stationState.configured
    fixedWidth: stationState.configured ? -1 : signInRow.implicitWidth + Style.spaceReal(textButton.horizontalMargin) * 2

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
    contentHeight: panel.fittedContentHeight(setupPage.visible ? setupPage.implicitHeight
      : root.settingsOpen ? settingsPage.implicitHeight : readings.implicitHeight)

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

      Readings {
        id: readings
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        visible: stationState.configured && !root.settingsOpen
        theme: widgetTheme
        station: stationState
        grid: widgetPrefs.grid
        cursorIndex: root.cursorIndex
        onSettingsRequested: root.settingsOpen = true
      }

      SettingsPage {
        id: settingsPage
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        visible: stationState.configured && root.settingsOpen
        theme: widgetTheme
        station: stationState
        prefs: widgetPrefs
        onBackRequested: root.settingsOpen = false
      }

      SetupPage {
        id: setupPage
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        visible: !stationState.configured
        theme: widgetTheme
        station: stationState
        onCloseRequested: root.close()
      }
    }
  }
}
