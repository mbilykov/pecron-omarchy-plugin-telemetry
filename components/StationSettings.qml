import QtQuick
import qs.Commons
import "../Model.js" as Model

// The station's own settings in a box like the others, folded to one line by
// default: a click on that line opens every option. Each change is written
// to the station and confirmed by a reading, like the AC/DC switches.
Box {
  id: block
  required property var station
  property bool expanded: false

  readonly property color fg: theme.foreground
  // Clicks queue up even while a change is out to the station.
  readonly property bool usable: station.online
  readonly property bool known: station.telemetry.settings !== undefined
  readonly property real innerWidth: width - Style.space(24)

  title: "STATION SETTINGS"

  // Folded again whenever the panel closes, so it opens on the summary.
  Connections {
    target: block.station
    function onOpenedChanged() { if (!block.station.opened) block.expanded = false }
  }

  // The fold line: a summary while folded, and the chevron either way.
  Item {
    width: block.innerWidth
    implicitHeight: Math.max(summary.implicitHeight, chevron.implicitHeight) + Style.space(4)

    Text {
      id: summary
      anchors.left: parent.left
      anchors.right: chevron.left
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      visible: !block.expanded
      textFormat: Text.PlainText
      text: block.station.settingPending ? "Changing…"
        : Model.settingsSummary(function(code) { return block.station.settingValue(code) })
      color: block.fg
      opacity: 0.6
      font.family: block.theme.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }

    Text {
      id: chevron
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: String.fromCodePoint(block.expanded ? 0xF0143 : 0xF0140) // chevron-up/down
      color: block.fg
      opacity: 0.6
      font.family: block.theme.fontFamily
      font.pixelSize: Style.font.body
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: block.expanded = !block.expanded
    }
  }

  Text {
    visible: block.expanded && !block.known
    width: block.innerWidth
    textFormat: Text.PlainText
    text: "Shown once the station has been read."
    color: block.fg
    opacity: 0.6
    font.family: block.theme.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  Repeater {
    model: block.expanded && block.known ? Model.STATION_SETTINGS : []

    Item {
      id: setting
      required property var modelData
      required property int index
      readonly property var value: block.station.settingValue(modelData.code)
      readonly property bool pending: block.station.isSettingPending(modelData.code)

      width: block.innerWidth
      implicitHeight: modelData.options ? optionColumn.implicitHeight : switchRow.implicitHeight
      opacity: block.station.online ? (pending ? 0.6 : 1) : 0.5

      CheckRow {
        id: switchRow
        visible: !setting.modelData.options
        width: parent.width
        theme: block.theme
        label: setting.modelData.label
        hint: setting.pending ? "Changing…" : setting.modelData.hint
        wrapHint: true
        checked: setting.value === true
        onToggled: if (block.usable && typeof setting.value === "boolean")
          block.station.setSetting(setting.modelData.code, !setting.value)
      }

      Column {
        id: optionColumn
        visible: !!setting.modelData.options
        width: parent.width
        spacing: Style.space(6)
        topPadding: Style.space(4)

        Row {
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: setting.modelData.label
            color: block.fg
            font.family: block.theme.fontFamily
            font.pixelSize: Style.font.body
          }

          Text {
            anchors.baseline: parent.children[0].baseline
            textFormat: Text.PlainText
            text: setting.pending ? "Changing…" : (setting.modelData.hint || "")
            color: block.fg
            opacity: 0.6
            font.family: block.theme.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Row {
          id: options
          width: parent.width
          spacing: Style.space(6)
          readonly property int count: setting.modelData.options ? setting.modelData.options.length : 1

          Repeater {
            model: setting.modelData.options || []

            Choice {
              required property string modelData
              required property int index
              theme: block.theme
              width: (options.width - options.spacing * (options.count - 1)) / options.count
              name: modelData
              centered: true
              selected: setting.value === index
              onPicked: if (block.usable && setting.value !== index)
                block.station.setSetting(setting.modelData.code, index)
            }
          }
        }
      }
    }
  }
}
