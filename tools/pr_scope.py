"""Decides which savers a pull request may change and lists the ones CI must build.

Run by .github/workflows/pr.yml from the base branch, never from the pull request, so a pull request cannot loosen
its own rules. Usage:

    python3 -I tools/pr_scope.py --repo-dir <checkout of the PR> --base <sha> --head <sha>
        --author <login> --association <OWNER|MEMBER|COLLABORATOR|...> [--output $GITHUB_OUTPUT]

Rules:
- a contributor changes one folder `savers/<slug>/` and nothing else; owners, members and collaborators of the
  repository may change anything;
- a new saver carries the GitHub login of whoever opens the pull request;
- an existing saver keeps its author, is changed by that author (or by the owner) and raises its version;
- two slugs that give the same class prefix (ab-1c and ab1c) cannot live together.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import saverpolicy  # noqa: E402

MAINTAINERS = {"OWNER", "MEMBER", "COLLABORATOR"}


class ScopeError(Exception):
    pass


def git(repo: Path, *arguments: str) -> str:
    result = subprocess.run(["git", "-C", str(repo), *arguments], capture_output=True, text=True)
    if result.returncode != 0:
        raise ScopeError(f"git {' '.join(arguments)}: {result.stderr.strip()}")
    return result.stdout


def manifest_at(repo: Path, revision: str, slug: str) -> dict | None:
    result = subprocess.run(
        ["git", "-C", str(repo), "show", f"{revision}:savers/{slug}/saver.json"], capture_output=True, text=True
    )
    if result.returncode != 0:
        return None
    try:
        value = json.loads(result.stdout)
    except json.JSONDecodeError as error:
        raise ScopeError(f"savers/{slug}/saver.json at {revision[:12]} is not valid JSON: {error}")
    if not isinstance(value, dict):
        raise ScopeError(f"savers/{slug}/saver.json at {revision[:12]} is not a JSON object")
    return value


def github_of(manifest: dict) -> str:
    author = manifest.get("author")
    login = author.get("github") if isinstance(author, dict) else None
    return login.lower() if isinstance(login, str) else ""


def slugs_at(repo: Path, revision: str) -> list[str]:
    result = subprocess.run(
        ["git", "-C", str(repo), "ls-tree", "-d", "--name-only", f"{revision}:savers"], capture_output=True, text=True
    )
    # No savers/ folder at that revision: there is nothing to clash with.
    return [line for line in result.stdout.splitlines() if line] if result.returncode == 0 else []


def changed_paths(repo: Path, base: str, head: str) -> list[str]:
    merge_base = git(repo, "merge-base", base, head).strip()
    output = git(repo, "diff", "--name-only", "--no-renames", "-z", merge_base, head)
    return [path for path in output.split("\0") if path]


def decide(repo: Path, base: str, head: str, author: str, association: str) -> list[str]:
    """Returns the slugs to build. Raises ScopeError with every reason the pull request is refused."""
    maintainer = association.upper() in MAINTAINERS
    owner = association.upper() == "OWNER"
    pr_author = author.lower()
    problems: list[str] = []

    touched: list[str] = []
    outside: list[str] = []
    for path in changed_paths(repo, base, head):
        parts = path.split("/")
        if len(parts) >= 3 and parts[0] == "savers":
            if parts[1] not in touched:
                touched.append(parts[1])
        else:
            outside.append(path)

    if not maintainer:
        if outside:
            problems.append(f"only files inside savers/<slug>/ can change, not {', '.join(sorted(outside))}")
        if len(touched) > 1:
            problems.append(f"one saver per pull request, this one changes {', '.join(sorted(touched))}")
        if not touched and not outside:
            problems.append("the pull request changes nothing")

    to_build: list[str] = []
    head_slugs = slugs_at(repo, head) if touched else []
    for slug in touched:
        if not saverpolicy.SLUG_RE.match(slug) or not 3 <= len(slug) <= 32:
            problems.append(f"savers/{slug}: the folder name must be 3 to 32 lowercase letters, digits and hyphens")
            continue
        before = manifest_at(repo, base, slug)
        after = manifest_at(repo, head, slug)

        if after is None:
            if before is None:
                continue
            if not maintainer and github_of(before) != pr_author:
                problems.append(f"{slug}: only its author {github_of(before)} can remove it")
            continue

        findings = saverpolicy.Findings()
        saverpolicy.check_manifest(after, findings)
        problems.extend(f"{slug}: {item}" for item in findings.items)
        if findings.items:
            continue

        if before is None:
            if github_of(after) != pr_author:
                problems.append(
                    f"{slug}: author.github is {github_of(after)}, but the pull request comes from {pr_author}"
                )
            prefix = saverpolicy.class_prefix(slug)
            clashes = [other for other in head_slugs if other != slug and saverpolicy.class_prefix(other) == prefix]
            if clashes:
                problems.append(f"{slug}: same class prefix {prefix} as {', '.join(clashes)}, pick another slug")
        else:
            if github_of(after) != github_of(before):
                problems.append(f"{slug}: author.github cannot change (it is {github_of(before)})")
            if github_of(before) != pr_author and not owner:
                problems.append(f"{slug}: only its author {github_of(before)} can change it")
            try:
                newer = saverpolicy.parse_version(after["version"]) > saverpolicy.parse_version(before["version"])
            except ValueError as error:
                problems.append(f"{slug}: {error}")
                newer = True
            if not newer:
                problems.append(f"{slug}: version {after['version']} must be greater than {before['version']} on main")
        to_build.append(slug)

    if problems:
        raise ScopeError("\n".join(problems))
    return to_build


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="pr_scope.py")
    parser.add_argument("--repo-dir", required=True)
    parser.add_argument("--base", required=True)
    parser.add_argument("--head", required=True)
    parser.add_argument("--author", required=True)
    parser.add_argument("--association", required=True)
    parser.add_argument("--output")
    arguments = parser.parse_args(argv)
    try:
        slugs = decide(
            Path(arguments.repo_dir), arguments.base, arguments.head, arguments.author, arguments.association
        )
    except ScopeError as error:
        for line in str(error).splitlines():
            print(f"FAIL {line}", file=sys.stderr)
        return 1
    print(f"ok   savers to build: {' '.join(slugs) or 'none'}")
    if arguments.output:
        with open(arguments.output, "a", encoding="utf-8") as handle:
            handle.write(f"slugs={' '.join(slugs)}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
