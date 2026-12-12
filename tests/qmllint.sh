#!/bin/bash
# qmllint over the plugin's QML, with the shell's own modules and Quickshell
# there to check against, as the shell checks itself: the shell's tree
# (OMARCHY_SHELL, by default the installed one) is exposed as the `qs`
# import URI, so `import qs.Commons` and `import qs.Ui` resolve. Quickshell
# comes from the Qt import path. .qmllint.ini says which checks are left
# out, and why. See Tests in the README.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
shell=${OMARCHY_SHELL:-/usr/share/omarchy/shell}
qmllint=${QMLLINT:-/usr/lib/qt6/bin/qmllint}

[[ -f $shell/Commons/qmldir ]] || { echo "No Omarchy shell at $shell; set OMARCHY_SHELL" >&2; exit 1; }
[[ -x $qmllint ]] || { echo "No qmllint at $qmllint; install qt6-declarative or set QMLLINT" >&2; exit 1; }

imports=$(mktemp -d)
trap 'rm -rf "$imports"' EXIT
ln -s "$(cd -- "$shell" && pwd)" "$imports/qs"

cd "$root"
mapfile -t files < <(find . -name '*.qml' -not -path './vendor/*' | sort)
"$qmllint" -I "$imports" "${files[@]}"
