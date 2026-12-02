# Shared by the scripts in tools/. Sourced, never executed.
# shellcheck shell=bash

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC2034 # used by the scripts that source this file
REPO_DIR="$(cd "${TOOLS_DIR}/.." && pwd)"
PYTHON="${PYTHON:-python3}"
# shellcheck disable=SC2034 # used by the scripts that source this file
MIN_MACOS="14.0"

die() {
    echo "error: $*" >&2
    exit 1
}

# Runs a tool written in Python, isolated from the current directory and the user's site packages.
policy() {
    "${PYTHON}" -I "${TOOLS_DIR}/saverpolicy.py" "$@"
}

# Usage: require_slug <slug>. Same rule as saverpolicy.py and the app.
require_slug() {
    local slug="$1"
    [[ "${slug}" =~ ^[a-z][a-z0-9]*(-[a-z0-9]+)*$ ]] || die "slug '${slug}': only lowercase letters, digits and single hyphens, starting with a letter"
    (( ${#slug} >= 3 && ${#slug} <= 32 )) || die "slug '${slug}': from 3 to 32 characters"
}

# Usage: pascal_case <slug>. onde-marine -> OndeMarine.
pascal_case() {
    local slug="$1" part result=""
    local IFS='-'
    for part in ${slug}; do
        result+="$(printf '%s' "${part:0:1}" | tr '[:lower:]' '[:upper:]')${part:1}"
    done
    printf '%s' "${result}"
}

bundle_name() {
    printf 'ScreenISO-%s' "$1"
}

bundle_identifier() {
    printf 'it.yellowtech.screeniso.community.%s' "$1"
}

principal_class() {
    printf 'SI%sView' "$(pascal_case "$1")"
}

# Usage: saver_dir_slug <saver dir>. The slug is the folder name.
saver_dir_slug() {
    local dir="$1"
    [[ -d "${dir}" ]] || die "no saver folder at ${dir}"
    basename "$(cd "${dir}" && pwd)"
}
