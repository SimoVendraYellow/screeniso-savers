#!/usr/bin/env bash
# Self-test of the tools: the template must pass every check, each saver in tests/fixtures must be rejected for the
# reason in its .expect file, and the binary filter must catch what the source rules cannot see.
# Writes only under build/selftest. Never installs a saver.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

WORK="${REPO_DIR}/build/selftest"
rm -rf "${WORK}"
mkdir -p "${WORK}"
FAILURES=0

pass() { echo "ok   $*"; }
fail() { echo "FAIL $*" >&2; FAILURES=$((FAILURES + 1)); }

# Usage: expect_rejection <label> <expected text> <command...>
expect_rejection() {
    local label="$1" expected="$2" log="${WORK}/$1.log"
    shift 2
    if "$@" >"${log}" 2>&1; then
        fail "${label}: accepted, expected a rejection with '${expected}'"
    elif grep -qF -- "${expected}" "${log}"; then
        pass "${label}: rejected ($(grep -F -- "${expected}" "${log}" | head -1 | sed 's/^FAIL //'))"
    else
        fail "${label}: rejected without '${expected}', see ${log}"
        tail -5 "${log}" >&2
    fi
}

echo "== python unit tests"
if "${PYTHON}" -I -m unittest discover -s "${REPO_DIR}/tests" -p 'test_*.py' >"${WORK}/unittest.log" 2>&1; then
    pass "python: $(tail -3 "${WORK}/unittest.log" | grep -E '^Ran' || true)"
else
    fail "python unit tests, see ${WORK}/unittest.log"
    tail -20 "${WORK}/unittest.log" >&2
fi

echo "== template"
"${TOOLS_DIR}/new.sh" selftest-template "Self test" "Self Test" self-test "${WORK}/savers" >"${WORK}/template-new.log"
if "${TOOLS_DIR}/preview.sh" "${WORK}/savers/selftest-template" "${WORK}/out/selftest-template" --no-video \
    >"${WORK}/template.log" 2>&1; then
    pass "template: static checks and harness"
else
    fail "template, see ${WORK}/template.log"
    tail -20 "${WORK}/template.log" >&2
fi

echo "== fixtures"
for fixture in "${REPO_DIR}"/tests/fixtures/*/; do
    slug="$(basename "${fixture}")"
    expected="$(head -1 "${REPO_DIR}/tests/fixtures/${slug}.expect")"
    # The harness fixtures pass the static checks: only running them shows the problem.
    script="check.sh"
    [[ "${slug}" != bad-ignores-* ]] || script="preview.sh"
    args=("${TOOLS_DIR}/${script}" "${fixture}" "${WORK}/out/${slug}")
    [[ "${script}" != preview.sh ]] || args+=(--no-video)
    expect_rejection "${slug}" "${expected}" "${args[@]}"
done

echo "== binary filter beyond the source rules"
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
CLANG="$(xcrun --find clang)"

# Usage: build_raw <slug> <source text> <extra clang flags...>. Skips tools/build.sh to plant what it would refuse.
build_raw() {
    local slug="$1" source_text="$2"
    shift 2
    local bundle
    bundle="${WORK}/raw/$(bundle_name "${slug}").saver"
    mkdir -p "${bundle}/Contents/MacOS" "${WORK}/raw/src"
    printf '%s\n' "${source_text}" > "${WORK}/raw/src/${slug}.m"
    "${CLANG}" -isysroot "${SDK_PATH}" -mmacosx-version-min="${MIN_MACOS}" -fobjc-arc -bundle -arch arm64 \
        -framework ScreenSaver -framework AppKit "$@" \
        -o "${bundle}/Contents/MacOS/$(bundle_name "${slug}")" "${WORK}/raw/src/${slug}.m"
    printf '%s' "${bundle}"
}

LINK_BUNDLE="$(build_raw bad-link '#import <ScreenSaver/ScreenSaver.h>
@interface SIBadLinkView : ScreenSaverView
@end
@implementation SIBadLinkView
@end' -framework AVFoundation)"
expect_rejection bad-link "links /System/Library/Frameworks/AVFoundation" policy binary "${LINK_BUNDLE}" --slug bad-link

SYSCALL_BUNDLE="$(build_raw bad-syscall '#import <ScreenSaver/ScreenSaver.h>
@interface SIBadSyscallView : ScreenSaverView
@end
@implementation SIBadSyscallView
- (void)startAnimation {
    [super startAnimation];
    __asm__ volatile("mov x16, #1\n svc #0x80");
}
@end')"
expect_rejection bad-syscall "system call without libSystem" policy binary "${SYSCALL_BUNDLE}" --slug bad-syscall

if [[ "${FAILURES}" -gt 0 ]]; then
    echo "self-test failed: ${FAILURES} problems" >&2
    exit 1
fi
echo "self-test passed"
