#!/usr/bin/env bash
# Installs a saver you built, for you to try it: runs the static checks, copies the bundle to
# ~/Library/Screen Savers and restarts legacyScreenSaver so it loads the new code. Choose it afterwards in
# System Settings (Wallpaper, "Screen Saver..." on macOS 26) or from the ScreenISO panel.
# Usage: tools/install.sh <saver dir> <output dir>. Never used by the self-test or by CI.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

[[ $# -eq 2 ]] || die "usage: tools/install.sh <saver dir> <output dir>"
SAVER_DIR="$(cd "$1" && pwd)"
OUTPUT_DIR="$2"
SLUG="$(saver_dir_slug "${SAVER_DIR}")"
require_slug "${SLUG}"

"${TOOLS_DIR}/check.sh" "${SAVER_DIR}" "${OUTPUT_DIR}"

NAME="$(bundle_name "${SLUG}").saver"
FOLDER="${HOME}/Library/Screen Savers"
TARGET="${FOLDER}/${NAME}"
# Not a .saver name, so System Settings never lists the half-copied bundle.
STAGED="${FOLDER}/.${NAME}.$$"

mkdir -p "${FOLDER}"
rm -rf "${STAGED}"
ditto "${OUTPUT_DIR}/${NAME}" "${STAGED}"
rm -rf "${TARGET}"
mv "${STAGED}" "${TARGET}"
# pkill exits with 1 when no process matched: there was nothing to reload.
pkill -U "$(id -u)" -x legacyScreenSaver || true
echo "installed ${TARGET}"
