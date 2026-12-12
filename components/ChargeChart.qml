import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import "../Model.js" as Model

// The charge over the last hour, from the widget's own record (the bridge's
// history; the station keeps none), then a dashed forecast at the present
// rate. Time on battery is shaded. Folds to one line: the charge and when
// the pack will be empty or full.
Box {
  id: block
  required property var station

  readonly property var telemetry: station.telemetry
  readonly property var history: telemetry.history
  readonly property var geometry: Model.chartGeometry(
    block.history ? block.history.chart : [], block.telemetry, block.station.online,
    block.station.now, plot.width, plot.height)
  // A line needs two readings in a row.
  readonly property bool drawn: block.geometry.segments.some(segment => segment.length > 1)
  readonly property var latest: {
    const segments = block.geometry.segments
    const last = segments.length ? segments[segments.length - 1] : []
    return last.length ? last[last.length - 1] : null
  }
  readonly property color line: Commons.Color.accent
  readonly property color shade: Qt.rgba(block.theme.warning.r, block.theme.warning.g, block.theme.warning.b, 0.2)

  foldable: true
  expanded: true
  title: block.theme.strings.t("chart.title")
  summary: Model.chartSummary(block.theme.strings, block.telemetry, block.station.online, block.station.now)

  Item {
    id: chartArea
    visible: block.expanded
    width: block.innerWidth
    height: plot.height + timeLabels.height + Style.space(4)
    opacity: block.station.online ? 1 : 0.5

    // The charge axis: its top and bottom, in a gutter left of the plot.
    TextMetrics {
      id: gutterMetrics
      font.family: block.theme.fontFamily
      font.pixelSize: Style.font.caption
      text: Model.unit(block.theme.strings, 100, "%")
    }

    Text {
      anchors.right: plot.left
      anchors.rightMargin: Style.space(6)
      y: -height / 2 + 1
      textFormat: Text.PlainText
      text: Model.unit(block.theme.strings, block.geometry.high, "%")
      color: block.fg
      opacity: 0.6
      font.family: block.theme.fontFamily
      font.pixelSize: Style.font.caption
    }

    Text {
      anchors.right: plot.left
      anchors.rightMargin: Style.space(6)
      y: plot.height - height / 2 - 1
      textFormat: Text.PlainText
      text: Model.unit(block.theme.strings, block.geometry.low, "%")
      color: block.fg
      opacity: 0.6
      font.family: block.theme.fontFamily
      font.pixelSize: Style.font.caption
    }

    Item {
      id: plot
      x: gutterMetrics.advanceWidth + Style.space(6)
      y: Style.space(4)
      width: parent.width - x
      height: Style.space(84)

      Repeater {
        model: block.geometry.spans

        Rectangle {
          required property var modelData
          x: modelData.x
          width: Math.max(1, modelData.width)
          height: plot.height
          color: block.shade
        }
      }

      // The axis' top and bottom.
      Rectangle { width: plot.width; height: 1; color: block.theme.faint }
      Rectangle { y: plot.height - 1; width: plot.width; height: 1; color: block.theme.faint }

      // Now: the record ends here and the forecast starts.
      Rectangle {
        x: Math.round(block.geometry.nowX)
        width: 1
        height: plot.height
        color: block.theme.border
      }

      Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
          strokeColor: block.line
          strokeWidth: 2
          fillColor: "transparent"
          joinStyle: ShapePath.RoundJoin
          capStyle: ShapePath.RoundCap
          PathMultiline {
            paths: block.geometry.segments.map(segment => segment.map(point => Qt.point(point.x, point.y)))
          }
        }

        ShapePath {
          readonly property var forecast: block.geometry.forecast
          strokeColor: forecast ? block.line : "transparent"
          strokeWidth: 1.5
          strokeStyle: ShapePath.DashLine
          dashPattern: [3, 3]
          fillColor: "transparent"
          startX: forecast ? forecast.x1 : 0
          startY: forecast ? forecast.y1 : 0
          PathLine {
            x: block.geometry.forecast ? block.geometry.forecast.x2 : 0
            y: block.geometry.forecast ? block.geometry.forecast.y2 : 0
          }
        }
      }

      // The latest reading.
      Rectangle {
        visible: block.latest !== null
        x: block.latest ? block.latest.x - width / 2 : 0
        y: block.latest ? block.latest.y - height / 2 : 0
        width: Style.space(6)
        height: width
        radius: width / 2
        color: block.line
      }

      Text {
        visible: !block.drawn
        anchors.centerIn: parent
        width: parent.width - Style.space(16)
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: block.theme.strings.t("chart.waiting")
        color: block.fg
        opacity: 0.6
        font.family: block.theme.fontFamily
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.Wrap
      }
    }

    // The time axis: an hour ago, now, and the forecast's end.
    Item {
      id: timeLabels
      x: plot.x
      y: plot.y + plot.height + Style.space(4)
      width: plot.width
      height: nowLabel.implicitHeight

      Text {
        anchors.left: parent.left
        textFormat: Text.PlainText
        text: Model.clockAt(block.station.now - Model.CHART_PAST * 1000)
        color: block.fg
        opacity: 0.6
        font.family: block.theme.fontFamily
        font.pixelSize: Style.font.caption
      }

      Text {
        id: nowLabel
        x: Math.min(parent.width - width, Math.max(0, block.geometry.nowX - width / 2))
        textFormat: Text.PlainText
        text: block.theme.strings.t("chart.now")
        color: block.fg
        opacity: 0.6
        font.family: block.theme.fontFamily
        font.pixelSize: Style.font.caption
      }

      Text {
        anchors.right: parent.right
        textFormat: Text.PlainText
        text: Model.clockAt(block.station.now + Model.CHART_FUTURE * 1000)
        color: block.fg
        opacity: 0.6
        font.family: block.theme.fontFamily
        font.pixelSize: Style.font.caption
      }
    }
  }

  Row {
    visible: block.expanded && block.geometry.spans.length > 0
    spacing: Style.space(6)

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(10)
      height: width
      color: block.shade
    }

    Text {
      textFormat: Text.PlainText
      text: block.theme.strings.t("chart.onBattery")
      color: block.fg
      opacity: 0.6
      font.family: block.theme.fontFamily
      font.pixelSize: Style.font.caption
    }
  }
}
