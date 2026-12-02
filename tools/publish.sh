#!/usr/bin/env bash
# Run by .github/workflows/publish.yml after a merge on main. For every saver whose version has no release yet:
# static checks, harness, preview video, zip, entry.json and the GitHub release <slug>-v<version>. Then rebuilds
# catalog.json from the entry.json of every saver on main and pushes it to the `catalog` branch, which the app reads.
#
# Usage: tools/publish.sh [--dry-run]
# --dry-run makes no call to GitHub and pushes nothing: every saver counts as new and the catalog is left in
# build/publish/catalog.json. SAVERS_ROOT picks another folder of savers (default savers/).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

DRY_RUN=0
[[ "${1:-}" != "--dry-run" ]] || DRY_RUN=1
REPO="${GITHUB_REPOSITORY:-mbilo126/screeniso-savers}"
SAVERS_ROOT="${SAVERS_ROOT:-${REPO_DIR}/savers}"
WORK="${REPO_DIR}/build/publish"
ENTRIES="${WORK}/entries"
CATALOG_BRANCH="catalog"

rm -rf "${WORK}"
mkdir -p "${ENTRIES}"

command -v ffmpeg >/dev/null 2>&1 || [[ -x /opt/homebrew/bin/ffmpeg ]] || die "ffmpeg is needed for the preview video"
[[ "${DRY_RUN}" == 1 ]] || command -v gh >/dev/null 2>&1 || die "gh is needed to publish"

now="$("${PYTHON}" -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import saverpolicy; print(saverpolicy.utc_now())' "${TOOLS_DIR}")"

# Usage: first_published <slug>. The publishedAt of the first release of that saver, or now.
first_published() {
    local slug="$1"
    if [[ "${DRY_RUN}" == 1 ]]; then
        echo "${now}"
        return
    fi
    gh release list --repo "${REPO}" --limit 1000 --json tagName,publishedAt \
        | "${PYTHON}" -I -c '
import json, sys
slug, now = sys.argv[1], sys.argv[2]
dates = [r["publishedAt"] for r in json.load(sys.stdin) if r["tagName"].startswith(slug + "-v") and r["publishedAt"]]
print(min(dates) if dates else now)
' "${slug}" "${now}"
}

release_exists() {
    [[ "${DRY_RUN}" == 0 ]] && gh release view "$1" --repo "${REPO}" >/dev/null 2>&1
}

SLUGS=()
for saver in "${SAVERS_ROOT}"/*/; do
    [[ -d "${saver}" ]] || continue
    slug="$(basename "${saver}")"
    require_slug "${slug}"
    SLUGS+=("${slug}")
    version="$(policy field "${saver}" version)"
    tag="${slug}-v${version}"
    out="${WORK}/${slug}"

    if release_exists "${tag}"; then
        echo "== ${tag}: already released"
        continue
    fi

    echo "== ${tag}: building"
    "${TOOLS_DIR}/preview.sh" "${saver}" "${out}"
    [[ -f "${out}/${slug}.mp4" ]] || die "${tag}: no preview video"
    archive="${out}/$(bundle_name "${slug}").zip"
    # Without extended attributes: they would land in the zip as ._ files. The signature lives in the bundle.
    ditto -c -k --norsrc --noextattr --noqtn --noacl --keepParent "${out}/$(bundle_name "${slug}").saver" "${archive}"
    policy entry "${saver}" --archive "${archive}" --repo "${REPO}" \
        --published-at "$(first_published "${slug}")" --updated-at "${now}" --output "${out}/entry.json"

    if [[ "${DRY_RUN}" == 1 ]]; then
        cp "${out}/entry.json" "${ENTRIES}/${slug}.json"
        echo "dry run: would release ${tag}"
        continue
    fi
    name="$(policy field "${saver}" name)"
    author="$(policy field "${saver}" author.name)"
    gh release create "${tag}" --repo "${REPO}" --target "${GITHUB_SHA:-main}" \
        --title "${name} ${version}" --notes "Salvaschermo di ${author}, versione ${version}." \
        "${archive}" "${out}/${slug}.mp4" "${out}/entry.json"
    echo "released ${tag}"
done

if [[ "${DRY_RUN}" == 0 ]]; then
    for slug in ${SLUGS[@]+"${SLUGS[@]}"}; do
        version="$(policy field "${SAVERS_ROOT}/${slug}" version)"
        mkdir -p "${WORK}/download/${slug}"
        gh release download "${slug}-v${version}" --repo "${REPO}" --pattern entry.json \
            --dir "${WORK}/download/${slug}" --clobber
        mv "${WORK}/download/${slug}/entry.json" "${ENTRIES}/${slug}.json"
    done
fi

policy catalog "${ENTRIES}" --output "${WORK}/catalog.json"

if [[ "${DRY_RUN}" == 1 ]]; then
    echo "dry run: catalog left in ${WORK}/catalog.json, nothing pushed"
    exit 0
fi

BRANCH_DIR="${WORK}/catalog-branch"
cd "${REPO_DIR}"
if git ls-remote --exit-code --heads origin "${CATALOG_BRANCH}" >/dev/null; then
    git fetch --quiet origin "${CATALOG_BRANCH}"
    git worktree add --quiet -B "${CATALOG_BRANCH}" "${BRANCH_DIR}" FETCH_HEAD
else
    git worktree add --quiet --detach "${BRANCH_DIR}"
    git -C "${BRANCH_DIR}" checkout --quiet --orphan "${CATALOG_BRANCH}"
    git -C "${BRANCH_DIR}" rm -rf --quiet .
fi

# generatedAt changes on every run: commit only when the savers themselves changed.
if [[ -f "${BRANCH_DIR}/catalog.json" ]] && "${PYTHON}" -I -c '
import json, sys
old, new = (json.load(open(path, encoding="utf-8")) for path in sys.argv[1:])
sys.exit(0 if old.get("savers") == new.get("savers") else 1)
' "${BRANCH_DIR}/catalog.json" "${WORK}/catalog.json"; then
    echo "catalog unchanged"
else
    cp "${WORK}/catalog.json" "${BRANCH_DIR}/catalog.json"
    git -C "${BRANCH_DIR}" add catalog.json
    git -C "${BRANCH_DIR}" -c user.name="github-actions[bot]" \
        -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
        commit --quiet -m "chore(catalog): update catalog.json"
    git -C "${BRANCH_DIR}" push --quiet origin "HEAD:${CATALOG_BRANCH}"
    echo "catalog pushed to ${CATALOG_BRANCH}"
fi
git worktree remove --force "${BRANCH_DIR}"
