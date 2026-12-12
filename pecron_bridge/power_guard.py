"""Shutdown and Reboot in the Omarchy menu asking first while an output is on."""

import json
import os
import re

from .errors import BridgeError

# The Omarchy menu's user file. With the power guard on, its Shutdown and
# Reboot rows first ask the widget, which checks the station's outputs; if
# the widget is not running, `||` falls through to the plain command.
MENU_GUARD_BEGIN = "// pecron-power-guard begin: written by the Pecron widget's settings"
MENU_GUARD_END = "// pecron-power-guard end"
MENU_GUARD_ACTIONS = ("reboot", "shutdown")


def menu_extension_path():
    config = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    return os.path.join(config, "omarchy", "extensions", "omarchy-menu.jsonc")


def strip_jsonc(text):
    """JSONC as the menu reads it: whole-line comments and trailing commas
    out."""
    text = re.sub(r"^\s*//[^\n]*(\n|$)", "", text, flags=re.MULTILINE)
    return re.sub(r",(\s*[}\]])", r"\1", text)


def menu_rows(ids):
    """The default menu's rows for ids, in the system language. The menu
    replaces a row whole rather than merging its fields, so the guard's rows
    carry the default icon and label, translated as the menu would."""
    omarchy = os.environ.get("OMARCHY_PATH") or "/usr/share/omarchy"
    config = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    language_file = os.environ.get("OMARCHY_LANGUAGE_FILE") or os.path.join(config, "omarchy", "language")
    try:
        with open(os.path.join(omarchy, "default", "omarchy", "omarchy-menu.jsonc"), encoding="utf-8") as handle:
            defaults = json.loads(strip_jsonc(handle.read()))
    except (OSError, ValueError) as error:
        raise BridgeError(f"cannot read the Omarchy menu: {error}") from error
    defaults = defaults.get("items", defaults) if isinstance(defaults.get("items"), dict) else defaults
    try:
        with open(language_file, encoding="utf-8") as handle:
            language = handle.read().strip() or "en"
        with open(os.path.join(omarchy, "default", "i18n", language, "menu.json"), encoding="utf-8") as handle:
            catalog = json.load(handle)
    except (OSError, ValueError):
        catalog = {}
    rows = {}
    for row_id in ids:
        row = dict(defaults.get(row_id) or {})
        translated = catalog.get(row_id) if isinstance(catalog.get(row_id), dict) else {}
        if translated.get("label") and translated["label"] != row.get("label"):
            # English search keeps working, as the menu does for its own rows.
            terms = list(row.get("searchTerms") or [])
            if row.get("label") and row["label"] not in terms:
                terms.append(row["label"])
            row["searchTerms"] = terms
            row["label"] = translated["label"]
        for key in ("title", "description"):
            if translated.get(key):
                row[key] = translated[key]
        rows[row_id] = row
    return rows


def set_power_guard(on):
    """Add the guarded Shutdown and Reboot rows to the menu's user file, or
    take them out, leaving the rest of the file as it was. The rows sit at
    the top, so the user's own rows for the same ids still win."""
    path = menu_extension_path()
    try:
        with open(path, encoding="utf-8") as handle:
            text = handle.read()
    except FileNotFoundError:
        text = None
    lines, inside = [], False
    # The rows go in fresh every time, so a new label or language lands.
    for line in (text or "").splitlines(keepends=True):
        mark = line.strip()
        if mark.startswith(MENU_GUARD_BEGIN.split(":")[0]):
            inside = True
        elif inside:
            inside = not mark.startswith(MENU_GUARD_END)
        else:
            lines.append(line)
    if on:
        if not lines:
            lines = ["{\n", "}\n"]
        opening = next((i for i, line in enumerate(lines) if line.strip() == "{"), None)
        if opening is None:
            raise BridgeError(f"{path} does not start with a {{ on its own line")
        defaults = menu_rows([f"system.{action}" for action in MENU_GUARD_ACTIONS])
        rows = []
        for action in MENU_GUARD_ACTIONS:
            row = dict(defaults[f"system.{action}"])
            row["action"] = f"omarchy-shell michael.pecron.power ask {action} || omarchy-system {action}"
            rows.append(f"  {json.dumps(f'system.{action}')}: {json.dumps(row, ensure_ascii=False)},\n")
        lines[opening + 1:opening + 1] = [f"  {MENU_GUARD_BEGIN}\n", *rows, f"  {MENU_GUARD_END}\n"]
    updated = "".join(lines)
    if updated != (text or ""):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        # One widget per bar may sync at once, so each stages its own file.
        staging = f"{path}.{os.getpid()}.tmp"
        with open(staging, "w", encoding="utf-8") as handle:
            handle.write(updated)
        os.replace(staging, path)
    return {"ok": True, "power_guard": on}
