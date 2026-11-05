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

  readonly property var faultNotice: Model.faultNotice(station.telemetry)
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
  // banner below.
  Banner {
    visible: notices.station.errorText !== "" && notices.station.storeIssue !== "locked"
    width: notices.width
    theme: notices.theme
    level: "error"
    notice: Model.errorNotice(notices.station.errorText)
  }

  // The keyring holding the station's key is locked.
  Banner {
    visible: notices.station.storeIssue === "locked"
    width: notices.width
    theme: notices.theme
    icon: 0xF033E // lock
    title: "Keyring locked"
    text: notices.station.unlockBusy ? "Enter the keyring password in the prompt…"
      : notices.station.unlockError !== "" ? notices.station.unlockError
      : "The station's key is in your keyring. Unlock it to reach the station."
    actionText: "Unlock"
    actionEnabled: !notices.station.unlockBusy
    onActionClicked: notices.station.unlock()
  }

  // The cloud's daily request limit is near.
  Banner {
    visible: notices.cloudUsage !== null && notices.cloudUsage.near
    width: notices.width
    theme: notices.theme
    level: "warning"
    title: "Cloud quota running low"
    text: Model.cloudWarning(notices.cloudUsage)
  }
}
