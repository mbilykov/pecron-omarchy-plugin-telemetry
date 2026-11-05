import QtQuick
import qs.Commons

// Large figure built from number and unit pairs, such as 1h 22m or 83%.
Row {
  id: figure
  required property Theme theme
  property var parts: []
  // Sizes of the numbers and of the units after them.
  property int numberSize: theme.bigFigureSize
  property int unitSize: Style.font.iconLarge

  spacing: Style.space(2)

  Text {
    visible: figure.parts.length === 0
    textFormat: Text.PlainText
    text: "—"
    color: figure.theme.foreground
    font.family: figure.theme.fontFamily
    font.pixelSize: figure.numberSize
    font.bold: true
  }

  Repeater {
    model: figure.parts

    Row {
      required property var modelData
      required property int index
      rightPadding: index < figure.parts.length - 1 ? Style.space(8) : 0

      Text {
        id: number
        textFormat: Text.PlainText
        text: String(modelData.value)
        color: figure.theme.foreground
        font.family: figure.theme.fontFamily
        font.pixelSize: figure.numberSize
        font.bold: true
      }

      Text {
        anchors.baseline: number.baseline
        textFormat: Text.PlainText
        text: modelData.unit
        color: figure.theme.foreground
        font.family: figure.theme.fontFamily
        font.pixelSize: figure.unitSize
      }
    }
  }
}
