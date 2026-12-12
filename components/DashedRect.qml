pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes

// A rectangle's outline, dashed or solid: Rectangle's border has no dashes.
// Sized by its parent, like a border.
Shape {
  id: frame
  property color color: "white"
  property bool dashed: true
  property real lineWidth: 1

  readonly property real inset: lineWidth / 2

  preferredRendererType: Shape.CurveRenderer

  ShapePath {
    strokeColor: frame.color
    strokeWidth: frame.lineWidth
    fillColor: "transparent"
    strokeStyle: frame.dashed ? ShapePath.DashLine : ShapePath.SolidLine
    dashPattern: [4, 3]
    joinStyle: ShapePath.MiterJoin
    capStyle: ShapePath.FlatCap
    startX: frame.inset
    startY: frame.inset
    PathLine { x: frame.width - frame.inset; y: frame.inset }
    PathLine { x: frame.width - frame.inset; y: frame.height - frame.inset }
    PathLine { x: frame.inset; y: frame.height - frame.inset }
    PathLine { x: frame.inset; y: frame.inset }
  }
}
