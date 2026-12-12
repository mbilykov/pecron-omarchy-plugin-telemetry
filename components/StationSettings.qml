import QtQuick
import qs.Commons
import "../Model.js" as Model

// The station's own settings in a box like the others, folded to one line by
// default: a click on that line opens every option. Each change is written
// to the station and confirmed by a reading, like the AC/DC switches.
Box {
  id: block
  required property var station

  // Clicks queue up even while a change is out to the station.
  readonly property bool usable: station.online
  readonly property bool known: station.telemetry.settings !== undefined

  foldable: true
  summary: block.station.settingPending ? block.theme.strings.t("common.changing")
    : Model.settingsSummary(block.theme.strings, function(code) { return block.station.settingValue(code) },
      block.station.telemetry.setting_specs)
  title: block.theme.strings.t("setting.title")

  // Folded again whenever the panel closes, so it opens on the summary.
  Connections {
    target: block.station
    function onOpenedChanged() { if (!block.station.opened) block.expanded = false }
  }

  Text {
    visible: block.expanded && !block.known
    width: block.innerWidth
    textFormat: Text.PlainText
    text: block.theme.strings.t("common.notReadYetLine")
    color: block.fg
    opacity: 0.6
    font.family: block.theme.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  Repeater {
    model: block.expanded && block.known
      ? Model.stationSettings(block.theme.strings, block.station.telemetry.setting_specs) : []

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
        hint: setting.pending ? block.theme.strings.t("common.changing") : setting.modelData.hint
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
            text: setting.pending ? block.theme.strings.t("common.changing") : (setting.modelData.hint || "")
            color: block.fg
            opacity: 0.6
            font.family: block.theme.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        // Up to six options on a line; more go on two.
        Flow {
          id: options
          width: parent.width
          spacing: Style.space(6)
          readonly property int count: setting.modelData.options ? setting.modelData.options.length : 1
          readonly property int perLine: count > 6 ? Math.ceil(count / 2) : count

          Repeater {
            model: setting.modelData.options || []

            Choice {
              required property string modelData
              required property int index
              theme: block.theme
              readonly property var optionValue: setting.modelData.values[index]
              width: Math.floor((options.width - options.spacing * (options.perLine - 1)) / options.perLine)
              name: modelData
              centered: true
              selected: setting.value === optionValue
              onPicked: if (block.usable && setting.value !== optionValue)
                block.station.setSetting(setting.modelData.code, optionValue)
            }
          }
        }
      }
    }
  }
}
