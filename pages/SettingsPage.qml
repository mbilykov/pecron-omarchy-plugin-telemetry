pragma ComponentBehavior: Bound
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
  // Up, Down, Tab or Shift+Tab in a text field: the panel's keyboard cursor
  // moves on, as the key catcher stands aside while a field has the keys.
  signal moveRequested(int dx, int dy)
  // The cursor goes to this stop: a field just opened or clicked.
  signal cursorRequested(Item item)

  readonly property var telemetry: station.telemetry
  readonly property color fg: theme.foreground
  // The widget's Strings: tr.t(key) is text in the user's language.
  readonly property var tr: theme.strings
  // Disconnecting takes a second click within confirmSeconds.
  property bool confirmForget: false
  readonly property int confirmSeconds: 5
  // The cloud sign-in form, open after ticking "Use the Pecron cloud".
  property bool cloudFormOpen: false
  readonly property bool hasCloud: telemetry.cloud === true
  // A field has the keys, or the language list is open: Panel.qml then
  // keeps its key catcher out of the way.
  readonly property bool typing: cloudEmail.activeFocus || cloudPassword.activeFocus
  readonly property bool popupOpen: languageList.popupOpen

  // The keys a text field gives to the cursor; Esc closes the form.
  function fieldKey(event) {
    if (event.key === Qt.Key_Escape) {
      page.closeCloudForm()
      page.cursorRequested(cloudCheck)
    }
    else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) page.moveRequested(0, 1)
    else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) page.moveRequested(0, -1)
    else return false
    return true
  }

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
        text: page.tr.t("common.settings")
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
      tooltipText: page.tr.t("common.back")
      readonly property bool keyStop: true
      onClicked: page.backRequested()
    }
  }

  // System, which names the language it comes to, then each catalog in
  // i18n/, named in itself. First on the page: the list opens downwards and
  // cannot leave the panel, so it needs the page's height below it.
  Box {
    theme: page.theme
    title: page.tr.t("prefs.language")
    width: parent.width

    Dropdown {
      id: languageList
      width: parent.width
      showLabel: false
      readonly property bool keyStop: true
      function keyActivate() { open() }
      value: page.prefs.language
      options: [{ value: "system", label: page.tr.t("language.system", page.tr.languageName(page.tr.systemShown)) }]
        .concat(page.tr.languages)
      foreground: page.fg
      fontFamily: page.theme.fontFamily
      onChanged: function(value) { page.prefs.save({ language: value }) }
    }
  }

  Box {
    theme: page.theme
    title: page.tr.t("prefs.layout")
    width: parent.width

    Grid {
      id: layoutGrid
      width: parent.width
      columns: Model.LAYOUTS.length
      spacing: Style.space(6)

      Repeater {
        model: Model.layouts(page.tr)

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
    title: page.tr.t("prefs.powerUnits")
    width: parent.width

    Item {
      width: parent.width
      implicitHeight: unitRow.implicitHeight

      Text {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: page.tr.t("prefs.example", Model.power(page.tr, page.telemetry.output_w, page.prefs.powerUnit),
          Model.energy(page.tr, Model.storedWh(page.telemetry), page.prefs.powerUnit))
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
            name: Model.unitLabel(page.tr, modelData)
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
    title: page.tr.t("prefs.temperature")
    width: parent.width

    Item {
      width: parent.width
      implicitHeight: temperatureRow.implicitHeight

      Text {
        anchors.left: parent.left
        anchors.right: temperatureRow.left
        anchors.rightMargin: Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: page.tr.t("prefs.temperatureNow", Model.temperature(page.tr, page.telemetry.temperature, page.prefs.temperatureUnit))
        color: page.fg
        opacity: 0.6
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }

      Row {
        id: temperatureRow
        anchors.right: parent.right

        Repeater {
          model: Model.TEMPERATURE_UNITS

          Choice {
            required property string modelData
            theme: page.theme
            width: Style.space(64)
            name: Model.temperatureLabel(modelData)
            centered: true
            selected: page.prefs.temperatureUnit === modelData
            onPicked: page.prefs.save({ temperatureUnit: modelData })
          }
        }
      }
    }
  }

  Box {
    theme: page.theme
    title: page.tr.t("prefs.grid")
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
        text: page.tr.t("prefs.gridNormal", limits.low, limits.high)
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
            name: Model.gridName(page.tr, modelData)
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
    title: page.tr.t("prefs.statusBar")
    width: parent.width

    Repeater {
      model: Model.barItems(page.tr)

      CheckRow {
        required property var modelData
        required property int index
        theme: page.theme
        width: parent.width
        label: modelData.label
        hint: modelData.hint
        sample: Model.barSample(page.tr, modelData.id, page.telemetry, page.prefs.powerUnit)
        checked: page.prefs.barItems.indexOf(modelData.id) >= 0
        last: index === Model.BAR_ITEMS.length - 1
        onToggled: page.prefs.toggleBarItem(modelData.id)
      }
    }
  }

  // The bar's colours: green while charging, and as the charge runs low
  // yellow, then red, each with its switch and the level it starts at.
  Box {
    theme: page.theme
    title: page.tr.t("prefs.barColours")
    width: parent.width

    ChargeColorRow {
      theme: page.theme
      width: parent.width
      label: page.tr.t("prefs.chargeGreen")
      hint: page.tr.t("prefs.chargeGreenHint")
      swatch: page.theme.positive
      stepped: false
      checked: page.prefs.chargingColor
      onToggled: page.prefs.save({ chargingColor: !page.prefs.chargingColor })
    }

    ChargeColorRow {
      theme: page.theme
      width: parent.width
      label: page.tr.t("prefs.chargeYellow")
      hint: page.tr.t("prefs.chargeYellowHint")
      swatch: page.theme.caution
      checked: page.prefs.lowChargeColor
      level: page.prefs.lowCharge
      onToggled: page.prefs.save({ lowChargeColor: !page.prefs.lowChargeColor })
      onLevelPicked: function(level) { page.prefs.save({ lowCharge: level }) }
    }

    ChargeColorRow {
      theme: page.theme
      width: parent.width
      label: page.tr.t("prefs.chargeRed")
      hint: page.tr.t("prefs.chargeRedHint")
      swatch: page.theme.urgent
      checked: page.prefs.criticalChargeColor
      level: page.prefs.criticalCharge
      last: true
      onToggled: page.prefs.save({ criticalChargeColor: !page.prefs.criticalChargeColor })
      onLevelPicked: function(level) { page.prefs.save({ criticalCharge: level }) }
    }
  }

  // Shutdown and Reboot in the Omarchy menu ask first while an output is on.
  Box {
    theme: page.theme
    title: page.tr.t("prefs.computer")
    width: parent.width

    CheckRow {
      theme: page.theme
      width: parent.width
      label: page.tr.t("prefs.powerGuard")
      hint: page.tr.t("prefs.powerGuardHint")
      wrapHint: true
      checked: page.prefs.powerGuard
      last: page.station.powerGuardError === ""
      onToggled: page.prefs.save({ powerGuard: !page.prefs.powerGuard })
    }

    Text {
      width: parent.width
      visible: page.station.powerGuardError !== ""
      textFormat: Text.PlainText
      text: String.fromCodePoint(0xF0026) + "  " + page.station.powerGuardError // alert
      color: page.theme.warning
      font.family: page.theme.fontFamily
      font.pixelSize: Style.font.bodySmall
      wrapMode: Text.Wrap
    }
  }

  Box {
    theme: page.theme
    title: page.tr.t("prefs.panelBlocks")
    width: parent.width

    Repeater {
      model: Model.panelBlocks(page.tr)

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
    title: page.tr.t("prefs.station")
    width: parent.width

    Column {
      width: parent.width
      spacing: Style.space(6)

      Row {
        id: transportRow
        readonly property int count: Model.transportModes(page.tr, page.hasCloud).length
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: Model.transportModes(page.tr, page.hasCloud)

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
        notice: Model.errorNotice(page.tr, page.station.transportError)
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: page.station.transportBusy ? page.tr.t("prefs.lookingBluetooth")
          : Model.transportModeHint(page.tr, page.telemetry.transport_mode || "auto", page.telemetry.bluetooth === true, page.hasCloud)
        color: page.fg
        opacity: 0.6
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.Wrap
      }
    }

    CheckRow {
      id: cloudCheck
      theme: page.theme
      width: parent.width
      label: page.tr.t("prefs.useCloud")
      hint: page.station.cloudBusy && !page.cloudFormOpen ? page.tr.t("prefs.signingOut")
        : page.hasCloud ? page.tr.t("prefs.cloudOn")
        : page.tr.t("prefs.cloudOff")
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
          // The cursor and the keys go to the first field once it shows.
          Qt.callLater(function() { if (page.cloudFormOpen) page.cursorRequested(cloudEmail) })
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
        placeholderText: page.tr.t("common.email")
        inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase
        enabled: !page.station.cloudBusy
        readonly property bool keyStop: true
        readonly property bool keyTyping: true
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) { if (page.fieldKey(event)) event.accepted = true }
        onActiveFocusChanged: if (activeFocus) page.cursorRequested(cloudEmail)
        onAccepted: page.cursorRequested(cloudPassword)
      }

      TextField {
        id: cloudPassword
        width: parent.width
        foreground: page.fg
        password: true
        placeholderText: page.tr.t("common.password")
        enabled: !page.station.cloudBusy
        readonly property bool keyStop: true
        readonly property bool keyTyping: true
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) { if (page.fieldKey(event)) event.accepted = true }
        onActiveFocusChanged: if (activeFocus) page.cursorRequested(cloudPassword)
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
          text: page.station.cloudBusy ? page.tr.t("common.signingIn")
            : page.tr.t("prefs.region", (page.telemetry.region || "").toUpperCase())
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
            text: page.tr.t("common.cancel")
            bordered: true
            foreground: page.fg
            fontFamily: page.theme.fontFamily
            enabled: !page.station.cloudBusy
            readonly property bool keyStop: true
            onClicked: page.closeCloudForm()
          }

          Button {
            text: page.tr.t("common.signIn")
            bordered: true
            foreground: page.fg
            fontFamily: page.theme.fontFamily
            enabled: !page.station.cloudBusy
            readonly property bool keyStop: true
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
      notice: Model.errorNotice(page.tr, page.station.cloudError)
    }

    CheckRow {
      theme: page.theme
      width: parent.width
      label: page.tr.t("prefs.findIp")
      hint: page.tr.t("prefs.findIpHint")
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
          ? page.tr.t("prefs.forgetConfirm")
          : page.telemetry.lan_ip ? page.tr.t("prefs.stationAt", page.telemetry.name || "Pecron", page.telemetry.lan_ip)
          : page.tr.t("prefs.stationLocal", page.telemetry.name || "Pecron")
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
        text: page.confirmForget ? page.tr.t("prefs.disconnect") : page.tr.t("prefs.disconnectStation")
        bordered: true
        foreground: page.confirmForget ? page.theme.warning : page.fg
        fontFamily: page.theme.fontFamily
        readonly property bool keyStop: true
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
      page.station.cloudError = page.tr.t("prefs.cloudMissing")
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
