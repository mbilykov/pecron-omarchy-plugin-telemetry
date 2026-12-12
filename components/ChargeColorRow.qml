pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Ui
import "../Model.js" as Model

// One of the bar's colours in the settings: its switch, a swatch of the
// colour, and for the low-charge ones the charge at or below which it shows,
// stepped with − and +. The stepper takes clicks before the row's own check
// area.
Item {
  id: row
  required property Theme theme
  property string label: ""
  property string hint: ""
  property color swatch: theme.foreground
  property bool checked: false
  property int level: 0
  property bool last: false
  // Without a level, the row shows only the swatch, kept in line with the
  // swatches of the rows that have one.
  property bool stepped: true
  signal toggled()
  signal levelPicked(int level)

  // One stop for the keyboard cursor: Enter switches the colour, Left and
  // Right step its level as − and + do.
  readonly property bool keyStop: true
  readonly property real keyRingX: Style.space(6)
  function keyActivate() { toggled() }
  function keyAdjust(dx) {
    if (!stepped) return false
    if (dx < 0 ? level > Model.CHARGE_STEP : level < 100 - Model.CHARGE_STEP)
      levelPicked(Model.steppedCharge(level, dx < 0 ? -1 : 1))
    return true
  }

  readonly property color fg: theme.foreground

  implicitHeight: check.implicitHeight

  CheckRow {
    id: check
    anchors.fill: parent
    theme: row.theme
    label: row.label
    hint: row.hint
    wrapHint: true
    checked: row.checked
    last: row.last
    keyStop: false
    trailing: stepper.width + Style.space(10)
    onToggled: row.toggled()
  }

  Row {
    id: stepper
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(6)
    opacity: row.checked ? 1 : 0.6

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(10)
      height: width
      radius: width / 2
      color: row.swatch
    }

    Button {
      anchors.verticalCenter: parent.verticalCenter
      iconText: String.fromCodePoint(0xF0374) // minus
      bordered: true
      enabled: row.stepped && row.level > Model.CHARGE_STEP
      opacity: !row.stepped ? 0 : enabled ? 1 : 0.4
      foreground: row.fg
      fontFamily: row.theme.fontFamily
      onClicked: row.levelPicked(Model.steppedCharge(row.level, -1))
    }

    Text {
      opacity: row.stepped ? 1 : 0
      anchors.verticalCenter: parent.verticalCenter
      // Wide enough for "95%", so the buttons stay put.
      width: widest.implicitWidth
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: row.level + "%"
      color: row.fg
      font.family: row.theme.fontFamily
      font.pixelSize: Style.font.body

      Text {
        id: widest
        visible: false
        text: "95%"
        font: parent.font
      }
    }

    Button {
      anchors.verticalCenter: parent.verticalCenter
      iconText: String.fromCodePoint(0xF0415) // plus
      bordered: true
      enabled: row.stepped && row.level < 100 - Model.CHARGE_STEP
      opacity: !row.stepped ? 0 : enabled ? 1 : 0.4
      foreground: row.fg
      fontFamily: row.theme.fontFamily
      onClicked: row.levelPicked(Model.steppedCharge(row.level, 1))
    }
  }
}
