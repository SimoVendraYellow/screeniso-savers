#!/usr/bin/env bash
# Static checks of one saver: saver.json, files and sources, then the compiled binary against tools/policy.txt.
# Runs no code of the saver. Usage: tools/check.sh <saver dir> <output dir>.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

[[ $# -eq 2 ]] || die "usage: tools/check.sh <saver dir> <output dir>"
SAVER_DIR="$(cd "$1" && pwd)"
OUTPUT_DIR="$2"
SLUG="$(saver_dir_slug "${SAVER_DIR}")"
require_slug "${SLUG}"

policy source "${SAVER_DIR}"
"${TOOLS_DIR}/build.sh" "${SAVER_DIR}" "${OUTPUT_DIR}"
policy binary "${OUTPUT_DIR}/$(bundle_name "${SLUG}").saver" --slug "${SLUG}"
echo "check passed: ${SLUG}"
