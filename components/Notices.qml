pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import "../Model.js" as Model

// The banners over a readings page: a fault the station reports, the last
// failed command, a locked keyring and the cloud's daily limit. Each shows
// only while it applies; every layout puts the same ones at its top.
Column {
  id: notices
  required property Theme theme
  required property var station

  readonly property var faultNotice: Model.faultNotice(theme.strings, station.telemetry, station.temperatureUnit)
  readonly property var cloudUsage: Model.cloudUsage(station.telemetry)

  spacing: Style.space(14)
  // Takes no room, and no gap in the page, while nothing applies.
  visible: implicitHeight > 0

  // A fault the station reports, or its protection mode.
  Banner {
    visible: notices.faultNotice !== null
    width: notices.width
    theme: notices.theme
    level: "error"
    notice: notices.faultNotice
  }

  // The last poll, switch or setting failed. A locked keyring has its own
  // banner below, and a station out of reach none: the offline state says
  // so, and the connection's tooltip says why.
  Banner {
    visible: notices.station.errorText !== "" && notices.station.storeIssue !== "locked"
      && !Model.isUnreachable(notices.station.errorText)
    width: notices.width
    theme: notices.theme
    level: "error"
    notice: Model.errorNotice(notices.theme.strings, notices.station.errorText)
  }

  // The station sleeps: it answers over Bluetooth but sends no readings
  // until an output is turned on, which the outputs below can still do.
  Banner {
    visible: notices.station.asleep && !notices.station.online
    width: notices.width
    theme: notices.theme
    level: "warning"
    title: notices.theme.strings.t("notice.asleep")
    text: notices.theme.strings.t("notice.asleepText")
  }

  // The keyring holding the station's key is locked.
  Banner {
    visible: notices.station.storeIssue === "locked"
    width: notices.width
    theme: notices.theme
    icon: 0xF033E // lock
    title: notices.theme.strings.t("notice.keyringLocked")
    text: notices.station.unlockBusy ? notices.theme.strings.t("notice.keyringPrompt")
      : notices.station.unlockError !== "" ? notices.station.unlockError
      : notices.theme.strings.t("notice.keyringText")
    actionText: notices.theme.strings.t("notice.unlock")
    actionEnabled: !notices.station.unlockBusy
    onActionClicked: notices.station.unlock()
  }

  // The cloud's daily request limit is near.
  Banner {
    visible: notices.cloudUsage !== null && notices.cloudUsage.near
    width: notices.width
    theme: notices.theme
    level: "warning"
    title: notices.theme.strings.t("notice.cloudLow")
    text: Model.cloudWarning(notices.theme.strings, notices.cloudUsage)
  }
}
