#!/usr/bin/env bash
# Runs the static checks, then the saver itself in the offscreen harness: PNGs in <output dir>/renders and, when
# ffmpeg is available, the preview video <output dir>/<slug>.mp4 that the app shows (756 px wide, 12 s).
# Usage: tools/preview.sh <saver dir> <output dir> [--no-video] [--soak <seconds>] [--max-cpu <percent>]
# The static checks come first on purpose: the harness runs the saver's code outside any sandbox.
# --soak opens a window on screen for that many seconds to measure CPU.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

PREVIEW_SECONDS=12
PREVIEW_FPS=30
PREVIEW_WIDTH=756
COLOR_TAGS="setparams=colorspace=bt709:color_primaries=bt709:color_trc=iec61966-2-1"

[[ $# -ge 2 ]] || die "usage: tools/preview.sh <saver dir> <output dir> [--no-video] [--soak <seconds>] [--max-cpu <percent>]"
SAVER_DIR="$(cd "$1" && pwd)"
OUTPUT_DIR="$2"
shift 2
VIDEO=1
SOAK_SECONDS=0
MAX_CPU=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --no-video) VIDEO=0 ;;
        --soak) SOAK_SECONDS="${2:?--soak needs seconds}"; shift ;;
        --max-cpu) MAX_CPU="${2:?--max-cpu needs a percentage}"; shift ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done

SLUG="$(saver_dir_slug "${SAVER_DIR}")"
require_slug "${SLUG}"
"${TOOLS_DIR}/check.sh" "${SAVER_DIR}" "${OUTPUT_DIR}"

BUNDLE="${OUTPUT_DIR}/$(bundle_name "${SLUG}").saver"
IDENTIFIER="$(bundle_identifier "${SLUG}")"
CLASS="$(principal_class "${SLUG}")"
HARNESS="$("${TOOLS_DIR}/harness.sh")"
RENDER_DIR="${OUTPUT_DIR}/renders"

rm -rf "${RENDER_DIR}"
mkdir -p "${RENDER_DIR}"
"${HARNESS}" check "${BUNDLE}" "${IDENTIFIER}" "${CLASS}" "${RENDER_DIR}"
echo "renders: ${RENDER_DIR}"

if [[ "${VIDEO}" == 1 ]]; then
    FFMPEG="$(command -v ffmpeg || true)"
    [[ -z "${FFMPEG}" && -x /opt/homebrew/bin/ffmpeg ]] && FFMPEG=/opt/homebrew/bin/ffmpeg
    if [[ -n "${FFMPEG}" ]]; then
        VIDEO_FILE="${OUTPUT_DIR}/${SLUG}.mp4"
        rm -f "${VIDEO_FILE}"
        # Same encoding as the previews bundled with ScreenISO (scripts/previews.sh), straight from the sRGB pixels.
        "${HARNESS}" video "${BUNDLE}" "${IDENTIFIER}" "${CLASS}" "${PREVIEW_SECONDS}" "${PREVIEW_FPS}" \
            | "${FFMPEG}" -v error -y -f rawvideo -pix_fmt rgba -s 1512x982 -r "${PREVIEW_FPS}" -i - -an \
                -vf "scale=${PREVIEW_WIDTH}:-2:flags=lanczos:out_color_matrix=bt709,${COLOR_TAGS}" \
                -c:v libx264 -profile:v high -pix_fmt yuv420p -crf 26 -preset slow -movflags +faststart \
                -map_metadata -1 "${VIDEO_FILE}"
        echo "preview video: ${VIDEO_FILE} ($(stat -f %z "${VIDEO_FILE}") bytes)"
    else
        echo "warning: ffmpeg not found, no preview video (brew install ffmpeg)" >&2
    fi
fi

if [[ "${SOAK_SECONDS}" != 0 ]]; then
    "${HARNESS}" soak "${BUNDLE}" "${IDENTIFIER}" "${CLASS}" "${SOAK_SECONDS}" "${MAX_CPU}"
fi
