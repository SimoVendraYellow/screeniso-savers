#!/usr/bin/env bash
# Creates savers/<slug> from template/.
# Usage: tools/new.sh <slug> <name> [author name] [github login] [root, default savers]
# The author defaults to `git config user.name`, the login to the account `gh` is signed in with.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

[[ $# -ge 2 && $# -le 5 ]] || die "usage: tools/new.sh <slug> <name> [author name] [github login] [root]"
SLUG="$1"
NAME="$2"
AUTHOR="${3:-}"
GITHUB="${4:-}"
ROOT="${5:-${REPO_DIR}/savers}"
require_slug "${SLUG}"
[[ -n "${NAME}" ]] || die "NAME is empty: it is the name shown in the panel and in System Settings"

if [[ -z "${AUTHOR}" ]]; then
    AUTHOR="$(git config user.name || true)"
fi
if [[ -z "${GITHUB}" ]] && command -v gh >/dev/null 2>&1; then
    GITHUB="$(gh api user --jq .login 2>/dev/null || true)"
fi
[[ -n "${AUTHOR}" ]] || die "no author name: pass AUTHOR=\"Nome Cognome\""
[[ -n "${GITHUB}" ]] || die "no GitHub login: sign in with 'gh auth login' or pass GITHUB=<login>"

PASCAL="$(pascal_case "${SLUG}")"
TARGET="${ROOT}/${SLUG}"
[[ ! -e "${TARGET}" ]] || die "${TARGET} already exists"

# Two slugs can share a class prefix (ab-1c and ab1c are both SIAb1c): classes with the same name clash in
# legacyScreenSaver, which loads every saver into one process.
if [[ -d "${ROOT}" ]]; then
    for existing in "${ROOT}"/*/; do
        [[ -d "${existing}" ]] || continue
        other="$(basename "${existing}")"
        [[ "$(pascal_case "${other}")" != "${PASCAL}" ]] || die "slug '${SLUG}' gives the same classes as '${other}': pick another"
    done
fi

mkdir -p "${TARGET}"
for source in "${REPO_DIR}"/template/*.h "${REPO_DIR}"/template/*.m; do
    target_name="$(basename "${source}")"
    target_name="${target_name//__PASCAL__/${PASCAL}}"
    sed "s/__PASCAL__/${PASCAL}/g" "${source}" > "${TARGET}/${target_name}"
done

"${PYTHON}" -I - "${REPO_DIR}/template/saver.json" "${TARGET}/saver.json" "${NAME}" "${AUTHOR}" "${GITHUB}" <<'PY'
import json
import sys

template, target, name, author, github = sys.argv[1:]
with open(template, encoding="utf-8") as handle:
    manifest = json.load(handle)
manifest["name"] = name
manifest["author"] = {"name": author, "github": github}
with open(target, "w", encoding="utf-8") as handle:
    json.dump(manifest, handle, ensure_ascii=False, indent=2)
    handle.write("\n")
PY

policy manifest "${TARGET}"
echo "created ${TARGET} (class $(principal_class "${SLUG}"))"
