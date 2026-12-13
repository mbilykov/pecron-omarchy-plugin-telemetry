pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import "../Model.js" as Model

// Energy in and out, and time on battery, for a period picked above them:
// today, the last 7 days, with a bar chart of its days, and all the widget
// has tracked, from its own record (the bridge's history), or the station's
// own counters, all time and this session side by side. Folds to one line of today's totals; the
// page keeps it open or folded across restarts.
Box {
  id: block
  required property var station

  readonly property var energy: station.telemetry.energy
  readonly property var history: station.telemetry.history
  readonly property var tr: block.theme.strings
  // The period shown; see Model.STATS_PERIODS.
  property string period: "today"
  readonly property var record: Model.statsPeriod(block.history, block.period)
  readonly property var counters: block.record ? block.record.energy : null

  foldable: true
  summary: Model.statsSummary(block.tr, block.energy, block.history)
  title: block.tr.t("stats.title")

  Row {
    id: periodRow
    visible: block.expanded
    width: block.innerWidth
    spacing: Style.space(6)

    Repeater {
      model: Model.statsPeriods(block.tr)

      Choice {
        required property var modelData
        theme: block.theme
        width: (periodRow.width - periodRow.spacing * (Model.STATS_PERIODS.length - 1)) / Model.STATS_PERIODS.length
        name: modelData.label
        centered: true
        selected: block.period === modelData.id
        onPicked: block.period = modelData.id
      }
    }
  }

  Text {
    visible: block.expanded
    width: block.innerWidth
    bottomPadding: Style.space(4)
    textFormat: Text.PlainText
    text: Model.statsPeriodNote(block.tr, block.period, block.history ? block.history.since : null)
    color: block.fg
    opacity: 0.6
    font.family: block.theme.fontFamily
    font.pixelSize: Style.font.caption
    wrapMode: Text.Wrap
  }

  // The week, day by day.
  DayBars {
    visible: block.expanded && block.period === "week"
    width: block.innerWidth
    theme: block.theme
    history: block.history
    capacityWh: block.station.telemetry.capacity_wh
    opacity: block.station.online ? 1 : 0.5
  }

  // A period of the widget's record.
  Column {
    visible: block.expanded && block.period !== "station"
    width: block.innerWidth
    spacing: Style.space(6)
    opacity: block.station.online ? 1 : 0.5

    Repeater {
      model: Model.energyFlows(block.tr)
      InfoPair {
        required property var modelData
        theme: block.theme
        label: modelData.label
        value: Model.energyAmount(block.tr, block.counters ? block.counters[modelData.id] : null)
      }
    }

    InfoPair { theme: block.theme; label: block.tr.t("stats.totalIn"); value: Model.energyAmount(block.tr, Model.energyIn(block.counters)) }
    InfoPair { theme: block.theme; label: block.tr.t("stats.totalOut"); value: Model.energyAmount(block.tr, Model.energyOut(block.counters)) }
    InfoPair { theme: block.theme; label: block.tr.t("stats.net"); value: Model.energySigned(block.tr, Model.energyNet(block.counters)) }
    InfoPair { theme: block.theme; label: block.tr.t("stats.onBattery"); value: Model.batteryTime(block.tr, block.record) }
    InfoPair { theme: block.theme; label: block.tr.t("stats.fullCharges"); value: Model.chargeCycles(block.tr, block.counters, block.station.telemetry.capacity_wh) }
  }

  Text {
    visible: block.expanded && block.period === "station" && !block.energy
    width: block.innerWidth
    textFormat: Text.PlainText
    text: block.tr.t("common.notReadYetLine")
    color: block.fg
    opacity: 0.6
    font.family: block.theme.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  // All time on the left, the session on the right, as in BATTERY.
  Row {
    visible: block.expanded && block.period === "station" && !!block.energy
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
      InfoPair { theme: block.theme; width: totalColumn.innerWidth; label: block.theme.strings.t("stats.losses"); value: Model.lossesShare(block.theme.strings, totalColumn.counters, block.station.telemetry.capacity_wh) }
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
