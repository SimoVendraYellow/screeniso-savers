#!/usr/bin/env bash
# Lints the tools: shellcheck on the scripts, Python syntax, JSON of the template and the fixtures, YAML of the
# workflows, the policy file. Needs shellcheck (brew install shellcheck).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

command -v shellcheck >/dev/null 2>&1 || die "shellcheck not found: brew install shellcheck"

shellcheck -x -P "${TOOLS_DIR}" "${TOOLS_DIR}"/*.sh
echo "ok   shellcheck"

"${PYTHON}" -I -c '
import ast, sys
for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as handle:
        ast.parse(handle.read(), path)
' "${TOOLS_DIR}"/*.py "${REPO_DIR}"/tests/*.py
echo "ok   python syntax"

"${PYTHON}" -I -c '
import json, sys
for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as handle:
        json.load(handle)
' "${REPO_DIR}/template/saver.json" "${REPO_DIR}"/tests/fixtures/*/saver.json
echo "ok   json"

policy_sections="$("${PYTHON}" -I -c '
import sys
sys.path.insert(0, sys.argv[1])
import saverpolicy
print(len(saverpolicy.load_policy()))
' "${TOOLS_DIR}")"
echo "ok   tools/policy.txt (${policy_sections} sections)"

if command -v ruby >/dev/null 2>&1; then
    ruby -ryaml -e 'ARGV.each { |path| YAML.load_file(path) }' "${REPO_DIR}"/.github/workflows/*.yml
    echo "ok   workflow YAML"
else
    echo "warning: ruby not found, workflow YAML not parsed" >&2
fi

# The writing rules of the repository: no em dash in docs and messages. Written as bytes for the bash 3.2 of macOS.
EM_DASH=$'\xe2\x80\x94'
DOCS=("${REPO_DIR}"/*.md "${REPO_DIR}/tools" "${REPO_DIR}/template" "${REPO_DIR}/.github")
if grep -rn "${EM_DASH}" "${DOCS[@]}" >/dev/null; then
    grep -rn "${EM_DASH}" "${DOCS[@]}" >&2
    die "em dash found"
fi
echo "ok   no em dash"
