pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import "../Model.js" as Model

// The week's days in the stats block, oldest first: energy in and out of
// each as two bars, to the week's biggest flow, and a line under them with
// the totals of the day pointed at, today's otherwise. Behind the out bar, a
// faint one as tall as the charge drawn from the pack, which outgrows it
// where loads too small for the station to count ran. A day with no
// reading has no bars, only a dot on the base line.
Column {
  id: bars
  required property Theme theme
  required property var history
  // The station's rated capacity, for the charge drawn from the pack in Wh.
  property var capacityWh: null

  readonly property var days: Model.dayBars(bars.theme.strings, bars.history, bars.capacityWh)
  // The day pointed at, -1 for none: then today's.
  property int pointed: -1
  readonly property var shown: bars.days.length
    ? bars.days[bars.pointed >= 0 && bars.pointed < bars.days.length ? bars.pointed : bars.days.length - 1]
    : null
  readonly property color inColor: bars.theme.positive
  readonly property color outColor: bars.theme.warning

  spacing: Style.space(4)

  Item {
    id: plot
    width: bars.width
    height: Style.space(56)

    readonly property real column: bars.days.length ? width / bars.days.length : width
    readonly property real bar: Math.max(2, Math.min(Style.space(10), column * 0.26))

    Repeater {
      model: bars.days

      Item {
        id: day
        required property var modelData
        required property int index
        readonly property bool active: bars.shown === day.modelData
        x: day.index * plot.column
        width: plot.column
        height: plot.height

        Rectangle {
          anchors.fill: parent
          anchors.leftMargin: 1
          anchors.rightMargin: 1
          radius: Style.space(3)
          color: bars.theme.foreground
          opacity: day.active && bars.pointed >= 0 ? 0.08 : 0
        }

        Rectangle {
          x: day.width / 2 - plot.bar - 1
          width: plot.bar
          height: day.modelData.in > 0 ? Math.max(1, Math.round(day.modelData.inShare * (plot.height - 2))) : 0
          anchors.bottom: parent.bottom
          color: bars.inColor
          opacity: day.active ? 1 : 0.7
        }

        // Drawn from the pack: faint, behind the counted out bar.
        Rectangle {
          x: day.width / 2 + 1
          width: plot.bar
          height: day.modelData.drain > 0 ? Math.max(1, Math.round(day.modelData.drainShare * (plot.height - 2))) : 0
          anchors.bottom: parent.bottom
          color: bars.outColor
          opacity: day.active ? 0.6 : 0.45
        }

        Rectangle {
          x: day.width / 2 + 1
          width: plot.bar
          height: day.modelData.out > 0 ? Math.max(1, Math.round(day.modelData.outShare * (plot.height - 2))) : 0
          anchors.bottom: parent.bottom
          color: bars.outColor
          opacity: day.active ? 1 : 0.7
        }

        Rectangle {
          visible: !day.modelData.recorded
          width: 3
          height: 3
          radius: 1.5
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          anchors.bottomMargin: 2
          color: bars.theme.foreground
          opacity: 0.4
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          onEntered: bars.pointed = day.index
          onExited: if (bars.pointed === day.index) bars.pointed = -1
        }
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      anchors.bottom: parent.bottom
      color: bars.theme.faint
    }
  }

  Row {
    width: bars.width

    Repeater {
      model: bars.days

      Text {
        required property var modelData
        width: plot.column
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: modelData.label
        color: bars.theme.foreground
        opacity: modelData.today || bars.shown === modelData ? 1 : 0.6
        font.family: bars.theme.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: modelData.today
        elide: Text.ElideRight
      }
    }
  }

  Text {
    width: bars.width
    bottomPadding: Style.space(4)
    textFormat: Text.PlainText
    text: Model.dayLine(bars.theme.strings, bars.shown)
    color: bars.theme.foreground
    font.family: bars.theme.fontFamily
    font.pixelSize: Style.font.bodySmall
    wrapMode: Text.Wrap
  }
}
