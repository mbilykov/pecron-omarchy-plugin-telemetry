import QtQuick
import qs.Commons
import "../Model.js" as Model

// The station's own energy counters in a box like the others, folded to one
// line of all-time totals by default: a click on that line opens two
// columns, all time and the station's current session.
Box {
  id: block
  required property var station
  property bool expanded: false

  readonly property color fg: theme.foreground
  readonly property var energy: station.telemetry.energy
  readonly property real innerWidth: width - Style.space(24)

  title: "STATS"

  // Folded again whenever the panel closes, so it opens on the summary.
  Connections {
    target: block.station
    function onOpenedChanged() { if (!block.station.opened) block.expanded = false }
  }

  // The fold line: totals while folded, and the chevron either way.
  Item {
    width: block.innerWidth
    implicitHeight: Math.max(summary.implicitHeight, chevron.implicitHeight) + Style.space(4)

    Text {
      id: summary
      anchors.left: parent.left
      anchors.right: chevron.left
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      visible: !block.expanded
      textFormat: Text.PlainText
      text: Model.statsSummary(block.energy)
      color: block.fg
      opacity: 0.6
      font.family: block.theme.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    Text {
      id: chevron
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: String.fromCodePoint(block.expanded ? 0xF0143 : 0xF0140) // chevron-up/down
      color: block.fg
      opacity: 0.6
      font.family: block.theme.fontFamily
      font.pixelSize: Style.font.body
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: block.expanded = !block.expanded
    }
  }

  Text {
    visible: block.expanded && !block.energy
    width: block.innerWidth
    textFormat: Text.PlainText
    text: "Shown once the station has been read."
    color: block.fg
    opacity: 0.6
    font.family: block.theme.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  // All time on the left, the session on the right, as in BATTERY.
  Row {
    visible: block.expanded && !!block.energy
    width: block.innerWidth
    opacity: block.station.online ? 1 : 0.5

    Column {
      id: totalColumn
      width: parent.width / 2
      rightPadding: Style.space(12)
      spacing: Style.space(6)
      readonly property var counters: block.energy ? block.energy.total : null
      readonly property real innerWidth: width - rightPadding

      Caption { theme: block.theme; text: "ALL TIME" }

      Repeater {
        model: Model.ENERGY_FLOWS
        InfoPair {
          required property var modelData
          theme: block.theme
          width: totalColumn.innerWidth
          label: modelData.label
          value: Model.energyAmount(totalColumn.counters ? totalColumn.counters[modelData.id] : null)
        }
      }

      InfoPair { theme: block.theme; width: totalColumn.innerWidth; label: "Total in"; value: Model.energyAmount(Model.energyIn(totalColumn.counters)) }
      InfoPair { theme: block.theme; width: totalColumn.innerWidth; label: "Total out"; value: Model.energyAmount(Model.energyOut(totalColumn.counters)) }
      InfoPair { theme: block.theme; width: totalColumn.innerWidth; label: "Full charges"; value: Model.chargeCycles(totalColumn.counters, block.station.telemetry.capacity_wh) }
    }

    Rectangle {
      width: 1
      height: totalColumn.height
      color: block.theme.faint
    }

    Column {
      id: sessionColumn
      width: parent.width / 2 - 1
      leftPadding: Style.space(12)
      spacing: Style.space(6)
      readonly property var counters: block.energy ? block.energy.session : null
      readonly property real innerWidth: width - leftPadding

      Caption { theme: block.theme; text: "SESSION" }

      Repeater {
        model: Model.ENERGY_FLOWS
        InfoPair {
          required property var modelData
          theme: block.theme
          width: sessionColumn.innerWidth
          label: modelData.label
          value: Model.energyAmount(sessionColumn.counters ? sessionColumn.counters[modelData.id] : null)
        }
      }

      InfoPair { theme: block.theme; width: sessionColumn.innerWidth; label: "Total in"; value: Model.energyAmount(Model.energyIn(sessionColumn.counters)) }
      InfoPair { theme: block.theme; width: sessionColumn.innerWidth; label: "Total out"; value: Model.energyAmount(Model.energyOut(sessionColumn.counters)) }
    }
  }
}
