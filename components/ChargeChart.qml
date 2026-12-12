pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import "../Model.js" as Model

// The charge over the last hour, 6 hours or day, from the widget's own
// record (the bridge's history; the station keeps none), then a dashed
// forecast at the present rate for half as long again. Time on battery is
// shaded. Below it, power in above a middle line and out below it, on the
// same time axis. Folds to one line: the charge and when the pack will be
// empty or full.
Box {
  id: block
  required property var station
  // A span was picked, for the settings to keep; see Model.CHART_SPANS.
  signal spanPicked(string id)

  readonly property var telemetry: station.telemetry
  readonly property var history: telemetry.history
  // The history's chart is for the span asked; until a new span's comes,
  // none is drawn rather than the old one stretched.
  readonly property int span: Model.chartSpanSeconds(block.station.chartSpan)
  readonly property bool current: !!block.history && block.history.chart_span === block.span
  readonly property var geometry: Model.chartGeometry(
    block.current ? block.history.chart : [], block.telemetry, block.station.online,
    block.station.now, plot.width, plot.height,
    { span: block.span, gap: block.current ? block.history.chart_gap : 0, powerHeight: powerBand.height,
      acEvents: block.current ? block.history.ac_events : [] })
  readonly property string acLine: Model.acStatus(block.theme.strings, block.history, block.station.now)
  readonly property bool acBack: !!block.history && !!block.history.ac_last && block.history.ac_last[1] === 1
  // A line needs two readings in a row.
  readonly property bool drawn: block.geometry.segments.some(segment => segment.length > 1)
  readonly property var latest: {
    const segments = block.geometry.segments
    const last = segments.length ? segments[segments.length - 1] : []
    return last.length ? last[last.length - 1] : null
  }
  readonly property color line: Commons.Color.accent
  readonly property color shade: Qt.rgba(block.theme.warning.r, block.theme.warning.g, block.theme.warning.b, 0.2)
  readonly property color inColor: block.theme.positive
  readonly property color outColor: block.theme.warning

  foldable: true
  title: block.theme.strings.t("chart.title")
  summary: Model.chartSummary(block.theme.strings, block.telemetry, block.station.online, block.station.now)

  Row {
    id: spanRow
    visible: block.expanded
    width: block.innerWidth
    spacing: Style.space(6)
    bottomPadding: Style.space(4)

    Repeater {
      model: Model.chartSpans(block.theme.strings)

      Choice {
        required property var modelData
        theme: block.theme
        width: (spanRow.width - spanRow.spacing * (Model.CHART_SPANS.length - 1)) / Model.CHART_SPANS.length
        name: modelData.label
        centered: true
        selected: block.station.chartSpan === modelData.id
        onPicked: block.spanPicked(modelData.id)
      }
    }
  }

  Item {
    id: chartArea
    visible: block.expanded
    width: block.innerWidth
    height: timeLabels.y + timeLabels.height
    opacity: block.station.online ? 1 : 0.5

    // The charge axis: its top and bottom, in a gutter left of the plot.
    TextMetrics {
      id: gutterMetrics
      font.family: block.theme.fontFamily
      font.pixelSize: Style.font.caption
      text: Model.unit(block.theme.strings, 100, "%")
    }

    // As wide as a peak of four figures, not the peak itself: the plot's
    // width, which the geometry takes, would then hang on the geometry, and
    // the plot would jump as the peak changes.
    TextMetrics {
      id: powerMetrics
      font.family: block.theme.fontFamily
      font.pixelSize: Style.font.caption
      text: Model.watts(block.theme.strings, 8888)
    }

    readonly property real gutter: Math.max(gutterMetrics.advanceWidth, powerMetrics.advanceWidth)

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
      x: chartArea.gutter + Style.space(6)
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

      // AC input lost (▼) or back (▲).
      Repeater {
        model: block.geometry.acMarks

        Item {
          id: mark
          required property var modelData
          readonly property color markColor: modelData.back ? block.inColor : block.outColor
          x: Math.round(modelData.x)
          height: plot.height

          Rectangle {
            width: 1
            height: parent.height
            color: Qt.rgba(parent.markColor.r, parent.markColor.g, parent.markColor.b, 0.7)
          }

          Text {
            x: -width / 2 + 0.5
            y: plot.height - height + Style.space(2)
            textFormat: Text.PlainText
            text: mark.modelData.back ? "▲" : "▼"
            color: parent.markColor
            font.family: block.theme.fontFamily
            font.pixelSize: Style.font.caption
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

    // Power: in above the middle, out below, on one scale up to the higher
    // peak, marked once at the top: the bottom edge is the same watts out.
    // Each direction's own peak is in the legend.
    Text {
      anchors.right: powerBand.left
      anchors.rightMargin: Style.space(6)
      y: powerBand.y
      textFormat: Text.PlainText
      text: Model.watts(block.theme.strings, block.geometry.power.peak)
      color: block.fg
      opacity: 0.6
      font.family: block.theme.fontFamily
      font.pixelSize: Style.font.caption
    }

    Item {
      id: powerBand
      x: plot.x
      y: plot.y + plot.height + Style.space(6)
      width: plot.width
      height: Style.space(44)

      Rectangle { y: Math.round(powerBand.height / 2); width: powerBand.width; height: 1; color: block.theme.faint }

      Rectangle {
        x: Math.round(block.geometry.nowX)
        width: 1
        height: powerBand.height
        color: block.theme.border
      }

      Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
          strokeColor: "transparent"
          fillColor: Qt.rgba(block.inColor.r, block.inColor.g, block.inColor.b, 0.55)
          PathSvg { path: block.geometry.power.into }
        }

        ShapePath {
          strokeColor: "transparent"
          fillColor: Qt.rgba(block.outColor.r, block.outColor.g, block.outColor.b, 0.55)
          PathSvg { path: block.geometry.power.out }
        }
      }
    }

    // The time axis: the span's start, now, and the forecast's end.
    Item {
      id: timeLabels
      x: plot.x
      y: powerBand.y + powerBand.height + Style.space(4)
      width: plot.width
      height: nowLabel.implicitHeight

      Text {
        anchors.left: parent.left
        textFormat: Text.PlainText
        text: Model.clockAt(block.station.now - block.geometry.past * 1000)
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
        text: Model.clockAt(block.station.now + block.geometry.future * 1000)
        color: block.fg
        opacity: 0.6
        font.family: block.theme.fontFamily
        font.pixelSize: Style.font.caption
      }
    }
  }

  Text {
    visible: block.expanded && block.acLine !== ""
    width: block.innerWidth
    textFormat: Text.PlainText
    text: (block.acBack ? "▲ " : "▼ ") + block.acLine
    color: block.acBack ? block.inColor : block.outColor
    font.family: block.theme.fontFamily
    font.pixelSize: Style.font.bodySmall
    elide: Text.ElideRight
  }

  // The legend: power in and out, and the shading when there is any.
  Flow {
    visible: block.expanded
    width: block.innerWidth
    spacing: Style.space(12)

    Repeater {
      model: [
        { color: block.inColor, shown: true,
          text: block.theme.strings.t("chart.peak", block.theme.strings.t("chart.in"), Model.watts(block.theme.strings, block.geometry.power.peakIn)) },
        { color: block.outColor, shown: true,
          text: block.theme.strings.t("chart.peak", block.theme.strings.t("chart.out"), Model.watts(block.theme.strings, block.geometry.power.peakOut)) },
        { color: block.shade, text: block.theme.strings.t("chart.onBattery"), shown: block.geometry.spans.length > 0 }
      ]

      Row {
        id: legendItem
        required property var modelData
        visible: legendItem.modelData.shown
        spacing: Style.space(6)

        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(10)
          height: width
          color: legendItem.modelData.color
        }

        Text {
          textFormat: Text.PlainText
          text: legendItem.modelData.text
          color: block.fg
          opacity: 0.6
          font.family: block.theme.fontFamily
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
