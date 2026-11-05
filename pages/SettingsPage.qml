import QtQuick
import qs.Commons
import qs.Ui
import "../components"
import "../Model.js" as Model

// The widget's settings: layout, power units and what the bar shows. Every
// change is saved at once through prefs.
Column {
  id: page
  required property Theme theme
  required property var station
  required property var prefs
  signal backRequested()

  readonly property var telemetry: station.telemetry
  readonly property color fg: theme.foreground
  // Disconnecting takes a second click within confirmSeconds.
  property bool confirmForget: false
  readonly property int confirmSeconds: 5
  // The cloud sign-in form, open after ticking "Use the Pecron cloud".
  property bool cloudFormOpen: false
  readonly property bool hasCloud: telemetry.cloud === true
  // The field that takes the keys while the form is open; Panel.qml then
  // keeps its key catcher out of the way.
  readonly property Item focusItem: cloudFormOpen ? (cloudEmail.text === "" ? cloudEmail : cloudPassword) : null

  spacing: Style.space(18)

  Item {
    width: parent.width
    implicitHeight: Math.max(settingsLabels.implicitHeight, closeButton.implicitHeight)

    Text {
      id: settingsIcon
      textFormat: Text.PlainText
      text: String.fromCodePoint(0xF0493) // cog
      color: page.fg
      font.family: page.theme.fontFamily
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
        color: page.fg
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.title
        font.bold: true
      }

      Caption { theme: page.theme; text: (page.telemetry.name || "Pecron").toUpperCase() }
    }

    Button {
      id: closeButton
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      iconText: String.fromCodePoint(0xF0156) // close
      bordered: true
      foreground: page.fg
      fontFamily: page.theme.fontFamily
      tooltipText: "Back"
      onClicked: page.backRequested()
    }
  }

  Box {
    theme: page.theme
    title: "LAYOUT"
    width: parent.width

    Grid {
      id: layoutGrid
      width: parent.width
      columns: Model.LAYOUTS.length
      spacing: Style.space(6)

      Repeater {
        model: Model.LAYOUTS

        Choice {
          required property var modelData
          theme: page.theme
          width: (layoutGrid.width - layoutGrid.spacing * (layoutGrid.columns - 1)) / layoutGrid.columns
          name: modelData.name
          hint: modelData.hint
          selected: page.prefs.layout === modelData.id
          onPicked: page.prefs.save({ layout: modelData.id })
        }
      }
    }
  }

  Box {
    theme: page.theme
    title: "POWER UNITS"
    width: parent.width

    Item {
      width: parent.width
      implicitHeight: unitRow.implicitHeight

      Text {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "e.g. " + Model.power(page.telemetry.output_w, page.prefs.powerUnit)
          + " · " + Model.energy(Model.storedWh(page.telemetry), page.prefs.powerUnit)
        color: page.fg
        opacity: 0.6
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Row {
        id: unitRow
        anchors.right: parent.right

        Repeater {
          model: ["W", "kW"]

          Choice {
            required property string modelData
            theme: page.theme
            width: Style.space(64)
            name: modelData
            centered: true
            selected: page.prefs.powerUnit === modelData
            onPicked: page.prefs.save({ powerUnit: modelData })
          }
        }
      }
    }
  }

  Box {
    theme: page.theme
    title: "GRID"
    width: parent.width

    Item {
      width: parent.width
      implicitHeight: gridRow.implicitHeight

      Text {
        anchors.left: parent.left
        anchors.right: gridRow.left
        anchors.rightMargin: Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        readonly property var limits: Model.gridLimits(page.prefs.grid)
        text: "normal " + limits.low + "–" + limits.high + " V"
        color: page.fg
        opacity: 0.6
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }

      Row {
        id: gridRow
        anchors.right: parent.right

        Repeater {
          model: Model.GRIDS

          Choice {
            required property var modelData
            theme: page.theme
            width: Style.space(96)
            name: modelData.name
            centered: true
            selected: page.prefs.grid === modelData.id
            onPicked: page.prefs.save({ gridVoltage: modelData.id })
          }
        }
      }
    }
  }

  Box {
    theme: page.theme
    title: "STATUS BAR"
    width: parent.width

    Repeater {
      model: Model.BAR_ITEMS

      CheckRow {
        required property var modelData
        required property int index
        theme: page.theme
        width: parent.width
        label: modelData.label
        hint: modelData.hint
        sample: Model.barSample(modelData.id, page.telemetry, page.prefs.powerUnit)
        checked: page.prefs.barItems.indexOf(modelData.id) >= 0
        last: index === Model.BAR_ITEMS.length - 1
        onToggled: page.prefs.toggleBarItem(modelData.id)
      }
    }
  }

  Box {
    theme: page.theme
    title: "PANEL BLOCKS"
    width: parent.width

    Repeater {
      model: Model.PANEL_BLOCKS

      CheckRow {
        required property var modelData
        required property int index
        theme: page.theme
        width: parent.width
        label: modelData.label
        hint: modelData.hint
        checked: page.prefs.hiddenBlocks.indexOf(modelData.id) < 0
        last: index === Model.PANEL_BLOCKS.length - 1
        onToggled: page.prefs.toggleBlock(modelData.id)
      }
    }
  }

  Box {
    theme: page.theme
    title: "STATION"
    width: parent.width

    Column {
      width: parent.width
      spacing: Style.space(6)

      Row {
        id: transportRow
        readonly property int count: Model.transportModes(page.hasCloud).length
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: Model.transportModes(page.hasCloud)

          Choice {
            required property var modelData
            theme: page.theme
            // The choices share the row, so "Bluetooth" fits.
            width: (transportRow.width - transportRow.spacing * (transportRow.count - 1)) / transportRow.count
            name: modelData.name
            centered: true
            selected: (page.telemetry.transport_mode || "auto") === modelData.id
            onPicked: if (!page.station.transportBusy) page.station.setTransport(modelData.id)
          }
        }
      }

      Banner {
        visible: page.station.transportError !== "" && !page.station.transportBusy
        width: parent.width
        theme: page.theme
        level: "error"
        notice: Model.errorNotice(page.station.transportError)
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: page.station.transportBusy ? "Looking for it over Bluetooth…"
          : Model.transportModeHint(page.telemetry.transport_mode || "auto", page.telemetry.bluetooth === true, page.hasCloud)
        color: page.fg
        opacity: 0.6
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.Wrap
      }
    }

    CheckRow {
      theme: page.theme
      width: parent.width
      label: "Use the Pecron cloud"
      hint: page.station.cloudBusy && !page.cloudFormOpen ? "signing out…"
        : page.hasCloud ? "when nothing nearby answers; your account is kept encrypted on this computer"
        : "reach it from anywhere; needs your Pecron account"
      checked: page.hasCloud || page.cloudFormOpen
      onToggled: {
        if (page.station.cloudBusy) return
        if (page.cloudFormOpen) {
          page.closeCloudForm()
        } else if (page.hasCloud) {
          page.station.disableCloud()
        } else {
          page.station.cloudError = ""
          page.cloudFormOpen = true
        }
      }
    }

    Column {
      visible: page.cloudFormOpen
      width: parent.width
      spacing: Style.space(8)

      TextField {
        id: cloudEmail
        width: parent.width
        foreground: page.fg
        placeholderText: "Email"
        inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase
        enabled: !page.station.cloudBusy
        onAccepted: cloudPassword.forceActiveFocus()
      }

      TextField {
        id: cloudPassword
        width: parent.width
        foreground: page.fg
        password: true
        placeholderText: "Password"
        enabled: !page.station.cloudBusy
        onAccepted: page.signInCloud()
      }

      Item {
        width: parent.width
        implicitHeight: cloudButtons.implicitHeight

        Text {
          anchors.left: parent.left
          anchors.right: cloudButtons.left
          anchors.rightMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: page.station.cloudBusy ? "Signing in…"
            : "Region " + (page.telemetry.region || "").toUpperCase() + ", as when the station was connected"
          color: page.fg
          opacity: 0.6
          font.family: page.theme.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.Wrap
        }

        Row {
          id: cloudButtons
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Button {
            text: "Cancel"
            bordered: true
            foreground: page.fg
            fontFamily: page.theme.fontFamily
            enabled: !page.station.cloudBusy
            onClicked: page.closeCloudForm()
          }

          Button {
            text: "Sign in"
            bordered: true
            foreground: page.fg
            fontFamily: page.theme.fontFamily
            enabled: !page.station.cloudBusy
            onClicked: page.signInCloud()
          }
        }
      }
    }

    // Signing in or out failed; outside the form, so a sign-out shows too.
    Banner {
      visible: page.station.cloudError !== "" && !page.station.cloudBusy
      width: parent.width
      theme: page.theme
      level: "error"
      notice: Model.errorNotice(page.station.cloudError)
    }

    CheckRow {
      theme: page.theme
      width: parent.width
      label: "Find it when its IP changes"
      hint: "home network only, and seldom while the station is off"
      checked: page.telemetry.lan_ip_mode !== "fixed"
      onToggled: page.station.setIpMode(checked ? "fixed" : "auto")
    }

    Item {
      width: parent.width
      implicitHeight: forgetButton.implicitHeight

      Text {
        anchors.left: parent.left
        anchors.right: forgetButton.left
        anchors.rightMargin: Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: page.confirmForget
          ? "Removes its key and settings. Click again"
          : (page.telemetry.name || "Pecron") + (page.telemetry.lan_ip ? " at " + page.telemetry.lan_ip : " on the local network")
        color: page.confirmForget ? page.theme.warning : page.fg
        opacity: page.confirmForget ? 1 : 0.6
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }

      Button {
        id: forgetButton
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: page.confirmForget ? "Disconnect" : "Disconnect station"
        bordered: true
        foreground: page.confirmForget ? page.theme.warning : page.fg
        fontFamily: page.theme.fontFamily
        onClicked: {
          if (!page.confirmForget) {
            page.confirmForget = true
            forgetTimer.restart()
            return
          }
          forgetTimer.stop()
          page.confirmForget = false
          page.station.forget()
          page.backRequested()
        }
      }
    }
  }

  Timer {
    id: forgetTimer
    interval: page.confirmSeconds * 1000
    onTriggered: page.confirmForget = false
  }

  function signInCloud() {
    if (page.station.cloudBusy) return
    if (cloudEmail.text.trim() === "" || cloudPassword.text === "") {
      page.station.cloudError = "Enter the email and password of your Pecron account"
      return
    }
    page.station.enableCloud(cloudEmail.text.trim(), cloudPassword.text)
    // The bridge has it now; nothing keeps it here.
    cloudPassword.text = ""
  }

  function closeCloudForm() {
    page.cloudFormOpen = false
    cloudPassword.text = ""
    page.station.cloudError = ""
  }

  // The form closes once the sign-in went through.
  Connections {
    target: page.station
    function onCloudBusyChanged() {
      if (!page.station.cloudBusy && page.station.cloudError === "" && page.hasCloud) {
        page.cloudFormOpen = false
        cloudEmail.text = ""
      }
    }
  }

  onVisibleChanged: {
    if (visible) return
    page.confirmForget = false
    page.closeCloudForm()
  }
}
