pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons

// A link in the flow diagram of layout B1, left to right. Active, power flows
// along it: a solid accent line ending in an arrowhead. Idle, a faint dashed
// line.
Item {
  id: link
  required property Theme theme
  property bool active: false

  readonly property color lineColor: active ? Commons.Color.accent
    : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.22)
  readonly property real head: Style.space(8)

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeColor: link.lineColor
      strokeWidth: 2
      fillColor: "transparent"
      strokeStyle: link.active ? ShapePath.SolidLine : ShapePath.DashLine
      dashPattern: [2, 2]
      capStyle: ShapePath.FlatCap
      startX: 0
      startY: link.height / 2
      PathLine { x: link.active ? link.width - link.head : link.width; y: link.height / 2 }
    }

    ShapePath {
      strokeWidth: -1
      fillColor: link.active ? link.lineColor : "transparent"
      startX: link.width - link.head
      startY: link.height / 2 - link.head * 0.75
      PathLine { x: link.width; y: link.height / 2 }
      PathLine { x: link.width - link.head; y: link.height / 2 + link.head * 0.75 }
      PathLine { x: link.width - link.head; y: link.height / 2 - link.head * 0.75 }
    }
  }
}
