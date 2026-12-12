pragma ComponentBehavior: Bound
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "../Model.js" as Model

// The widget's text from the catalogs in i18n/, in the language its
// settings pick: "system" follows Setup > Language, as the shell's own
// Commons.Translations does, and a code picks that catalog whatever the
// system uses. Commons.Translations always follows the system, so the
// catalogs are read here.
//
// Every <code>.json in i18n/ is a language on offer, so a catalog dropped in
// shows up in the settings. Its name, decimal separator and date locale come
// from Omarchy's language registry, and its plural rules from the shell's
// Commons/Plural.js, so any of Omarchy's languages works without code. A
// string missing from a catalog, or a language with no catalog, falls back
// to English.
//
// Panel.qml owns one and hands it on through Theme and Station. Calls stay
// inside bindings, so switching the language redraws the text at once.
QtObject {
  id: strings

  // "system" or a catalog's code; see Model.languageSetting.
  property string setting: Model.DEFAULT_LANGUAGE

  readonly property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  readonly property string directory: String(Qt.resolvedUrl("../i18n")).replace(/^file:\/\//, "")

  // Codes with a catalog, English first; filled from catalogFolder.
  property var available: ["en"]
  // Omarchy's languages by code: name, decimal, formatLocale.
  readonly property var registry: parse(registryFile.text())

  readonly property string systemLanguage: Commons.I18n.language
  // The catalog shown, and the one "system" comes to, for the settings.
  readonly property string language: Model.shownLanguage(setting, systemLanguage, available)
  readonly property string systemShown: Model.shownLanguage("system", systemLanguage, available)

  // The catalogs on offer for the settings: { value, label }, each named in
  // itself.
  readonly property var languages: available.map(function(code) {
    return { value: code, label: strings.languageName(code) }
  })

  readonly property var englishStrings: parse(englishFile.text())
  readonly property var languageStrings: language === "en" ? ({}) : parse(languageFile.text())

  readonly property var localeInfo: registry[language] || ({})
  // For Qt.locale(), as day names need.
  readonly property string locale: localeInfo.formatLocale || "en-US"
  readonly property string decimal: localeInfo.decimal || "."

  // Plural rules from the shell's Commons/Plural.js. It is a script beside
  // the shell's QML, which a plugin cannot import, so it is read and run
  // here. Without it, counts take English rules.
  readonly property var plural: {
    var source = pluralFile.text()
    if (!source) return null
    try {
      // Plural.js is a plain script; running it is the point.
      return new Function(source + "\nreturn { pick: pick };")() // qmllint disable literal-constructor
    } catch (e) {
      return null
    }
  }

  function languageName(code) {
    var info = strings.registry[code]
    return info && info.name ? info.name : code
  }

  // The catalog value for key, or undefined: the language's, else English.
  function entry(key) {
    var value = strings.languageStrings[key]
    return value !== undefined && value !== "" ? value : strings.englishStrings[key]
  }

  // The string for key, with %1, %2… filled from the arguments after it.
  function t(key) {
    var value = strings.entry(key)
    if (value && typeof value === "object") value = value.other
    if (typeof value !== "string" || value === "") value = key
    for (let i = 1; i < arguments.length; i++) value = value.arg(arguments[i])
    return value
  }

  // A plural entry for count, by the rules of the catalog that has it: %1
  // is the count, %2… the arguments after it.
  function tn(key, count) {
    var own = strings.languageStrings[key]
    var forms = own && typeof own === "object" ? own : strings.englishStrings[key]
    var code = forms === own ? strings.language : "en"
    var value = strings.pick(forms, code, count)
    value = (typeof value === "string" ? value : key).arg(strings.num(count))
    for (let i = 2; i < arguments.length; i++) value = value.arg(arguments[i])
    return value
  }

  function pick(forms, code, count) {
    if (strings.plural) return strings.plural.pick(forms, code, count)
    if (!forms || typeof forms !== "object") return forms
    return (count === 1 ? forms.one : null) || forms.other
  }

  // A number with the language's decimal separator: 53,08 in Ukrainian.
  // Pass decimals to round.
  function num(value, decimals) {
    var number = Number(value)
    if (!isFinite(number)) return String(value)
    var written = decimals === undefined ? String(number) : number.toFixed(decimals)
    return strings.decimal === "." ? written : written.replace(".", strings.decimal)
  }

  function parse(raw) {
    try {
      let parsed = JSON.parse(raw || "{}")
      return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : ({})
    } catch (e) {
      return ({})
    }
  }

  // The catalogs in i18n/, as codes: English first, the rest by code.
  function scanCatalogs() {
    var codes = ["en"]
    for (let i = 0; i < catalogFolder.count; i++) {
      let code = String(catalogFolder.get(i, "fileBaseName"))
      if (code !== "en" && /^[a-z]{2,3}(-[A-Za-z]{2})?$/.test(code)) codes.push(code)
    }
    strings.available = codes
  }

  property FolderListModel catalogFolder: FolderListModel {
    folder: Qt.resolvedUrl("../i18n")
    nameFilters: ["*.json"]
    showDirs: false
    sortField: FolderListModel.Name
    onCountChanged: strings.scanCatalogs()
    onStatusChanged: if (status === FolderListModel.Ready) strings.scanCatalogs()
  }

  // Read at once, so the first binding already gets the text, and watched,
  // so an edited catalog shows without a restart.
  property FileView englishFile: FileView {
    path: strings.directory + "/en.json"
    blockLoading: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
  }

  property FileView languageFile: FileView {
    path: strings.directory + "/" + strings.language + ".json"
    blockLoading: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
  }

  property FileView registryFile: FileView {
    path: strings.omarchyPath + "/default/i18n/locales.json"
    blockLoading: true
    printErrors: false
  }

  property FileView pluralFile: FileView {
    path: strings.omarchyPath + "/shell/Commons/Plural.js"
    blockLoading: true
    printErrors: false
  }
}
