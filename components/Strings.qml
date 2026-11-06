import QtQuick
import qs.Commons as Commons

// The widget's text in the language picked under Setup > Language, from the
// catalogs in i18n/ (en.json, uk.json), and numbers written the way that
// language writes them. A string missing from a catalog falls back to
// English. Panel.qml owns one and hands it on through Theme and Station.
//
// Calls stay inside bindings, so a language switch redraws the text without
// a shell restart.
QtObject {
  id: strings

  property QtObject catalog: Commons.Translations { directory: Qt.resolvedUrl("../i18n") }

  readonly property string language: catalog.language
  // For Qt.locale(), as day names need.
  readonly property string locale: Commons.I18n.formatLocale

  // The string for key, with %1, %2… filled from the arguments after it.
  function t(key) {
    var text = strings.catalog.t(key)
    for (var i = 1; i < arguments.length; i++) text = text.arg(arguments[i])
    return text
  }

  // A plural entry for count: %1 is the count, %2… the arguments after it.
  function tn(key, count) {
    var text = strings.catalog.tn(key, count).arg(strings.num(count))
    for (var i = 2; i < arguments.length; i++) text = text.arg(arguments[i])
    return text
  }

  // A number with the language's decimal separator: 53,08 in Ukrainian.
  // Pass decimals to round.
  function num(value, decimals) {
    return Commons.I18n.formatNumber(value, decimals)
  }
}
