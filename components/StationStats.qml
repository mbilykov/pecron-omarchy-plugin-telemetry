import QtQuick
import qs.Commons
import "../Model.js" as Model

// The station's own energy counters in a box like the others, folded to one
// line of all-time totals by default: a click on that line opens two
// columns, all time and the station's current session.
Box {
  id: block
  required property var station

  readonly property var energy: station.telemetry.energy

  foldable: true
  summary: Model.statsSummary(block.theme.strings, block.energy)
  title: block.theme.strings.t("stats.title")

  // Folded again whenever the panel closes, so it opens on the summary.
  Connections {
    target: block.station
    function onOpenedChanged() { if (!block.station.opened) block.expanded = false }
  }

  Text {
    visible: block.expanded && !block.energy
    width: block.innerWidth
    textFormat: Text.PlainText
    text: block.theme.strings.t("common.notReadYetLine")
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

      Caption { theme: block.theme; text: block.theme.strings.t("stats.allTime") }

      Repeater {
        model: Model.energyFlows(block.theme.strings)
        InfoPair {
          required property var modelData
          theme: block.theme
          width: totalColumn.innerWidth
          label: modelData.label
          value: Model.energyAmount(block.theme.strings, totalColumn.counters ? totalColumn.counters[modelData.id] : null)
        }
      }

      InfoPair { theme: block.theme; width: totalColumn.innerWidth; label: block.theme.strings.t("stats.totalIn"); value: Model.energyAmount(block.theme.strings, Model.energyIn(totalColumn.counters)) }
      InfoPair { theme: block.theme; width: totalColumn.innerWidth; label: block.theme.strings.t("stats.totalOut"); value: Model.energyAmount(block.theme.strings, Model.energyOut(totalColumn.counters)) }
      InfoPair { theme: block.theme; width: totalColumn.innerWidth; label: block.theme.strings.t("stats.fullCharges"); value: Model.chargeCycles(block.theme.strings, totalColumn.counters, block.station.telemetry.capacity_wh) }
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

      Caption { theme: block.theme; text: block.theme.strings.t("stats.session") }

      Repeater {
        model: Model.energyFlows(block.theme.strings)
        InfoPair {
          required property var modelData
          theme: block.theme
          width: sessionColumn.innerWidth
          label: modelData.label
          value: Model.energyAmount(block.theme.strings, sessionColumn.counters ? sessionColumn.counters[modelData.id] : null)
        }
      }

      InfoPair { theme: block.theme; width: sessionColumn.innerWidth; label: block.theme.strings.t("stats.totalIn"); value: Model.energyAmount(block.theme.strings, Model.energyIn(sessionColumn.counters)) }
      InfoPair { theme: block.theme; width: sessionColumn.innerWidth; label: block.theme.strings.t("stats.totalOut"); value: Model.energyAmount(block.theme.strings, Model.energyOut(sessionColumn.counters)) }
    }
  }
}
