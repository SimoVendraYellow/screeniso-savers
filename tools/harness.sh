#!/usr/bin/env bash
# Compiles the offscreen harness when its sources changed and prints its path.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

HARNESS_DIR="${TOOLS_DIR}/harness"
OUTPUT="${REPO_DIR}/build/harness/saver-harness"

if [[ -x "${OUTPUT}" ]] && [[ -z "$(find "${HARNESS_DIR}" -newer "${OUTPUT}" -type f)" ]]; then
    echo "${OUTPUT}"
    exit 0
fi

mkdir -p "$(dirname "${OUTPUT}")"
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
CLANG="$(xcrun --find clang)"
"${CLANG}" \
    -isysroot "${SDK_PATH}" -mmacosx-version-min="${MIN_MACOS}" \
    -fobjc-arc -O1 -Wall -Wextra -Werror \
    -framework AppKit -framework QuartzCore -framework ScreenSaver \
    -o "${OUTPUT}" "${HARNESS_DIR}/harness.m" "${HARNESS_DIR}/Support.m" >&2
echo "${OUTPUT}"
