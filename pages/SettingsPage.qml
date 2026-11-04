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
      columns: 3
      spacing: Style.space(6)

      Repeater {
        model: Model.LAYOUTS

        Choice {
          required property var modelData
          theme: page.theme
          width: (layoutGrid.width - layoutGrid.spacing * 2) / 3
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
        checked: page.prefs.barItems[modelData.id] === true
        last: index === Model.BAR_ITEMS.length - 1
        onToggled: page.prefs.toggleBarItem(modelData.id)
      }
    }
  }

  Box {
    theme: page.theme
    title: "STATION"
    width: parent.width

    Item {
      width: parent.width
      implicitHeight: transportRow.implicitHeight

      Text {
        anchors.left: parent.left
        anchors.right: transportRow.left
        anchors.rightMargin: Style.space(10)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: page.station.transportBusy ? "Looking for it over Bluetooth…"
          : page.station.transportError !== "" ? page.station.transportError
          : Model.transportModeHint(page.telemetry.transport_mode || "auto", page.telemetry.bluetooth === true)
        color: page.station.transportError !== "" && !page.station.transportBusy ? page.theme.warning : page.fg
        opacity: page.station.transportError !== "" && !page.station.transportBusy ? 1 : 0.6
        font.family: page.theme.fontFamily
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.Wrap
      }

      Row {
        id: transportRow
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter

        Repeater {
          model: Model.TRANSPORT_MODES

          Choice {
            required property var modelData
            theme: page.theme
            width: Style.space(84)
            name: modelData.name
            centered: true
            selected: (page.telemetry.transport_mode || "auto") === modelData.id
            onPicked: if (!page.station.transportBusy) page.station.setTransport(modelData.id)
          }
        }
      }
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

  onVisibleChanged: if (!visible) page.confirmForget = false
}
