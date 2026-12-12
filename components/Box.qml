pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons

// Bordered group with a title. Children stack in a column inside it.
//
// variant "frame" (layout A2) sets the title into the top border; "card"
// (layout B1) puts it inside as a dimmed caption, over a faint fill.
//
// A foldable box opens and closes on a click on its title's line, or on the
// summary line that is all it shows while folded. The chevron follows the
// title in a frame, and ends the title's line in a card. The keyboard cursor
// takes the whole box, marked by its own border in the accent.
Item {
  id: box
  required property Theme theme
  property string title: ""
  property string variant: "frame"
  property bool foldable: false
  property bool expanded: false
  property string summary: ""
  default property alias content: boxColumn.data

  readonly property bool card: variant === "card"
  readonly property color fg: theme.foreground
  // The width children have, inside the side margins.
  readonly property real innerWidth: width - boxColumn.anchors.leftMargin - boxColumn.anchors.rightMargin
  readonly property real margin: Style.space(card ? 16 : 12)
  readonly property bool showFoldLine: foldable && !expanded

  // A stop of the panel's keyboard cursor while foldable; see KeyCursor. It
  // goes up and down by the title's line, so the stops inside an open box
  // come after it, and marks itself rather than with the ring.
  readonly property bool keyStop: foldable
  readonly property Item keyAnchor: titleLine
  readonly property bool keyOwnRing: true
  property bool hasCursor: false
  function keyActivate() { box.expanded = !box.expanded }

  implicitHeight: boxColumn.y + boxColumn.implicitHeight + Style.space(card ? 14 : 10)

  Rectangle {
    anchors.fill: parent
    anchors.topMargin: box.card ? 0 : boxTitle.height / 2
    color: box.card ? Qt.rgba(box.fg.r, box.fg.g, box.fg.b, titleLine.containsMouse ? 0.07 : 0.04) : "transparent"
    border.width: box.hasCursor ? Math.max(2, Style.normalBorderWidth * 2) : 1
    border.color: box.hasCursor ? Commons.Color.accent : box.theme.border
  }

  Text {
    id: boxTitle
    x: box.card ? box.margin : Style.space(8)
    y: box.card ? Style.space(14) : 0
    leftPadding: box.card ? 0 : Style.space(5)
    rightPadding: Style.space(5)
    textFormat: Text.PlainText
    // A frame's chevron follows its title in the border.
    text: box.title + (box.foldable && !box.card
      ? "  " + String.fromCodePoint(box.expanded ? 0xF0143 : 0xF0140) : "") // chevron-up/down
    color: box.hasCursor || (titleLine.containsMouse && !box.card) ? Commons.Color.accent : box.fg
    opacity: box.card ? 0.6 : 1
    font.family: box.theme.fontFamily
    font.pixelSize: Style.font.caption
    font.letterSpacing: box.card ? 1.4 : 1.6

    // Cuts the border behind the title.
    Rectangle {
      anchors.fill: parent
      visible: !box.card
      z: -1
      color: Commons.Color.popups.background
    }
  }

  readonly property real titleBottom: box.card ? boxTitle.y + boxTitle.height + Style.space(8) : boxTitle.height + Style.space(6)

  // The title's line, taking the click across the box; a card's chevron
  // ends it.
  MouseArea {
    id: titleLine
    enabled: box.foldable
    width: box.width
    height: box.card ? boxTitle.y * 2 + boxTitle.height : boxTitle.height
    hoverEnabled: true
    cursorShape: box.foldable ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: box.expanded = !box.expanded

    Text {
      visible: box.foldable && box.card
      anchors.right: parent.right
      anchors.rightMargin: box.margin
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: String.fromCodePoint(box.expanded ? 0xF0143 : 0xF0140) // chevron-up/down
      color: box.fg
      opacity: 0.6
      font.family: box.theme.fontFamily
      font.pixelSize: Style.font.body
    }
  }

  // The fold line: the summary while folded.
  Item {
    id: foldLine
    visible: box.showFoldLine
    x: box.margin
    y: box.titleBottom
    width: box.innerWidth
    height: visible ? summaryText.implicitHeight + Style.space(4) : 0

    Text {
      id: summaryText
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: box.summary
      color: box.fg
      opacity: 0.6
      font.family: box.theme.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: box.expanded = !box.expanded
    }
  }

  Column {
    id: boxColumn
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: box.margin
    anchors.rightMargin: box.margin
    // Below the fold line when it shows, with the column's own gap.
    y: box.titleBottom + (foldLine.visible ? foldLine.height + (implicitHeight > 0 ? spacing : 0) : 0)
    spacing: Style.space(5)
  }
}
