#!/usr/bin/env bash
# Builds one saver with clang only (no Xcode) and signs it ad-hoc.
# Usage: tools/build.sh <saver dir> <output dir>. Writes <output dir>/ScreenISO-<slug>.saver.
# Info.plist comes from saver.json: the author never writes it.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

[[ $# -eq 2 ]] || die "usage: tools/build.sh <saver dir> <output dir>"
SAVER_DIR="$(cd "$1" && pwd)"
OUTPUT_DIR="$2"
SLUG="$(saver_dir_slug "${SAVER_DIR}")"
require_slug "${SLUG}"

NAME="$(bundle_name "${SLUG}")"
BUNDLE="${OUTPUT_DIR}/${NAME}.saver"

SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
CLANG="$(xcrun --find clang)"

COMMON_FLAGS=(
    -isysroot "${SDK_PATH}"
    -mmacosx-version-min="${MIN_MACOS}"
    -fobjc-arc
    -fvisibility=hidden
    -O2
    -Wall -Wextra -Werror
)

probe_arch() {
    local arch="$1" probe_dir status=0
    probe_dir="$(mktemp -d)"
    printf '#import <ScreenSaver/ScreenSaver.h>\n@interface P : ScreenSaverView\n@end\n@implementation P\n@end\n' \
        > "${probe_dir}/probe.m"
    "${CLANG}" "${COMMON_FLAGS[@]}" -arch "${arch}" -bundle -framework ScreenSaver -framework AppKit \
        -o "${probe_dir}/probe" "${probe_dir}/probe.m" >/dev/null 2>&1 || status=$?
    rm -rf "${probe_dir}"
    return "${status}"
}

ARCH_FLAGS=(-arch arm64)
ARCHS="arm64"
if probe_arch x86_64; then
    ARCH_FLAGS+=(-arch x86_64)
    ARCHS="arm64 x86_64"
else
    echo "warning: x86_64 not supported by this toolchain, building arm64 only" >&2
fi

SOURCES=()
while IFS= read -r -d '' source; do
    SOURCES+=("${source}")
done < <(find "${SAVER_DIR}" -maxdepth 1 -type f -name '*.m' -print0 | sort -z)
[[ ${#SOURCES[@]} -gt 0 ]] || die "${SAVER_DIR} has no .m file"

rm -rf "${BUNDLE}"
mkdir -p "${BUNDLE}/Contents/MacOS" "${BUNDLE}/Contents/Resources"
policy infoplist "${SAVER_DIR}" "${BUNDLE}/Contents/Info.plist" >/dev/null
plutil -lint "${BUNDLE}/Contents/Info.plist" >/dev/null
printf 'BNDL????' > "${BUNDLE}/Contents/PkgInfo"

# The frameworks are fixed here: a saver cannot link anything else. -dead_strip_dylibs drops the unused ones.
"${CLANG}" "${COMMON_FLAGS[@]}" "${ARCH_FLAGS[@]}" \
    -bundle \
    -framework ScreenSaver -framework AppKit -framework QuartzCore -framework Foundation \
    -framework CoreGraphics -framework CoreText \
    -Wl,-dead_strip_dylibs \
    -o "${BUNDLE}/Contents/MacOS/${NAME}" \
    "${SOURCES[@]}"

if [[ -d "${SAVER_DIR}/Resources" ]]; then
    find "${SAVER_DIR}/Resources" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' \) \
        -exec cp {} "${BUNDLE}/Contents/Resources/" \;
fi

codesign --force --sign - --timestamp=none "${BUNDLE}"
codesign --verify --strict "${BUNDLE}"

echo "built ${BUNDLE} (${ARCHS})"
