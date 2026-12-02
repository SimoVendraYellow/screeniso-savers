"""Rules for community savers: manifest, source, binary, Info.plist and catalog entries.

Run with `python3 -I tools/saverpolicy.py <command> ...`. Every check prints all its findings, then exits with 1 when
there is at least one. Written for the python3 of the Command Line Tools (3.9).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import plistlib
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent
POLICY_FILE = TOOLS_DIR / "policy.txt"

SLUG_RE = re.compile(r"^[a-z][a-z0-9]*(-[a-z0-9]+)*$")
GITHUB_RE = re.compile(r"^[A-Za-z0-9](?:[A-Za-z0-9]|-(?=[A-Za-z0-9])){0,38}$")
VERSION_RE = re.compile(r"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$")
CONTROL_RE = re.compile(r"[\x00-\x1f\x7f]")

PREVIEW_SECONDS = 12
MAX_NAME = 40
MAX_SUMMARY = 140
MAX_AUTHOR = 60
MAX_FOLDER_BYTES = 5 * 1024 * 1024
MAX_IMAGE_BYTES = 2 * 1024 * 1024
MAX_SOURCE_BYTES = 256 * 1024
MAX_EXECUTABLE_BYTES = 8 * 1024 * 1024

IMAGE_SUFFIXES = {".png", ".jpg", ".jpeg"}
IGNORED_NAMES = {".DS_Store"}
ALLOWED_FRAMEWORK_HEADERS = {
    "ScreenSaver",
    "AppKit",
    "Cocoa",
    "Foundation",
    "QuartzCore",
    "CoreGraphics",
    "CoreText",
    "CoreFoundation",
}
ALLOWED_SYSTEM_HEADERS = {
    "math.h",
    "tgmath.h",
    "stdint.h",
    "stdbool.h",
    "stddef.h",
    "stdlib.h",
    "string.h",
    "float.h",
    "limits.h",
    "os/log.h",
    "os/signpost.h",
    "dispatch/dispatch.h",
    "simd/simd.h",
}

DEFAULT_REPO = "mbilo126/screeniso-savers"
MANIFEST_KEYS = {"name", "summary", "author", "version", "posterTime"}
AUTHOR_KEYS = {"name", "github"}
ENTRY_KEYS = [
    "id",
    "name",
    "summary",
    "author",
    "version",
    "bundleName",
    "bundleIdentifier",
    "archiveURL",
    "archiveSHA256",
    "previewURL",
    "posterTime",
    "publishedAt",
    "updatedAt",
]


class Findings:
    def __init__(self) -> None:
        self.items: list[str] = []

    def add(self, message: str) -> None:
        self.items.append(message)

    def report(self, subject: str) -> int:
        if not self.items:
            print(f"ok   {subject}")
            return 0
        for item in self.items:
            print(f"FAIL {subject}: {item}", file=sys.stderr)
        return 1


# MARK: - Names


def require_slug(slug: str) -> None:
    if not SLUG_RE.match(slug) or not 3 <= len(slug) <= 32:
        raise SystemExit(f"error: slug '{slug}': 3 to 32 lowercase letters, digits and single hyphens")


def pascal_case(slug: str) -> str:
    return "".join(part[:1].upper() + part[1:] for part in slug.split("-"))


def class_prefix(slug: str) -> str:
    return f"SI{pascal_case(slug)}"


def principal_class(slug: str) -> str:
    return f"{class_prefix(slug)}View"


def bundle_name(slug: str) -> str:
    return f"ScreenISO-{slug}"


def bundle_identifier(slug: str) -> str:
    return f"it.yellowtech.screeniso.community.{slug}"


def parse_version(text: str) -> tuple[int, int, int]:
    match = VERSION_RE.match(text)
    if match is None:
        raise ValueError(f"'{text}' is not MAJOR.MINOR.PATCH")
    return (int(match.group(1)), int(match.group(2)), int(match.group(3)))


def utc_now() -> str:
    return iso_ms(datetime.now(timezone.utc))


def iso_ms(moment: datetime) -> str:
    moment = moment.astimezone(timezone.utc)
    return moment.strftime("%Y-%m-%dT%H:%M:%S.") + f"{moment.microsecond // 1000:03d}Z"


TIMESTAMP_RE = re.compile(r"^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)(?:\.(\d+))?(Z|[+-]\d\d:\d\d)$")


def normalize_timestamp(text: str) -> str:
    """GitHub writes `2026-12-02T10:00:00Z`; the catalog always carries milliseconds. Python 3.9 parses only
    fractions of 3 or 6 digits, so the fraction is padded first."""
    match = TIMESTAMP_RE.match(text)
    if match is None:
        raise SystemExit(f"error: '{text}' is not an ISO 8601 timestamp")
    fraction = (match.group(2) or "").ljust(6, "0")[:6]
    zone = "+00:00" if match.group(3) == "Z" else match.group(3)
    return iso_ms(datetime.fromisoformat(f"{match.group(1)}.{fraction}{zone}"))


# MARK: - Manifest


def load_manifest(saver_dir: Path) -> dict:
    path = saver_dir / "saver.json"
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        raise SystemExit(f"error: {path} is missing")
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        raise SystemExit(f"error: {path} is not valid JSON: {error}")
    if not isinstance(value, dict):
        raise SystemExit(f"error: {path} must be a JSON object")
    return value


def check_text(findings: Findings, label: str, value: object, limit: int) -> None:
    if not isinstance(value, str) or not value.strip():
        findings.add(f"{label} must be a non-empty string")
        return
    if value != value.strip():
        findings.add(f"{label} has leading or trailing spaces")
    if CONTROL_RE.search(value):
        findings.add(f"{label} has control characters or line breaks")
    if len(value) > limit:
        findings.add(f"{label} is {len(value)} characters, the limit is {limit}")


def check_manifest(manifest: dict, findings: Findings) -> None:
    keys = set(manifest)
    if keys != MANIFEST_KEYS:
        missing = sorted(MANIFEST_KEYS - keys)
        extra = sorted(keys - MANIFEST_KEYS)
        findings.add(f"saver.json keys: missing {missing or 'none'}, not allowed {extra or 'none'}")
    check_text(findings, "name", manifest.get("name"), MAX_NAME)
    check_text(findings, "summary", manifest.get("summary"), MAX_SUMMARY)

    author = manifest.get("author")
    if not isinstance(author, dict) or set(author) != AUTHOR_KEYS:
        findings.add('author must be {"name": "...", "github": "..."}')
    else:
        check_text(findings, "author.name", author.get("name"), MAX_AUTHOR)
        github = author.get("github")
        if not isinstance(github, str) or not GITHUB_RE.match(github):
            findings.add(f"author.github '{github}' is not a GitHub login")

    version = manifest.get("version")
    if not isinstance(version, str) or not VERSION_RE.match(version):
        findings.add(f"version '{version}' must be MAJOR.MINOR.PATCH, such as 1.0.0")

    poster = manifest.get("posterTime")
    if isinstance(poster, bool) or not isinstance(poster, (int, float)):
        findings.add("posterTime must be a number of seconds")
    elif not 0 <= poster <= PREVIEW_SECONDS - 1:
        findings.add(f"posterTime must be between 0 and {PREVIEW_SECONDS - 1} seconds of the preview")


# MARK: - Source


INCLUDE_RE = re.compile(r'^\s*#\s*(?:include|import)\s*([<"])([^>"]+)[>"]', re.MULTILINE)
FORBIDDEN_SOURCE = [
    (re.compile(r"\b(asm|__asm|__asm__)\b"), "inline assembly"),
    (re.compile(r"@import\b"), "@import links frameworks outside the build"),
    (re.compile(r"__attribute__\s*\(\(\s*(constructor|destructor)"), "code that runs when the bundle loads"),
    (re.compile(r"#\s*pragma\s+comment"), "linker directives"),
]


def check_layout(saver_dir: Path, findings: Findings) -> list[Path]:
    sources: list[Path] = []
    total = 0
    for path in sorted(saver_dir.rglob("*")):
        relative = path.relative_to(saver_dir)
        if path.name in IGNORED_NAMES:
            continue
        if path.is_symlink():
            findings.add(f"{relative}: symbolic links are not allowed")
            continue
        if path.is_dir():
            if relative.as_posix() != "Resources":
                findings.add(f"{relative}/: only a Resources/ folder is allowed")
            continue
        size = path.stat().st_size
        total += size
        parts = relative.parts
        if len(parts) == 1:
            if path.name == "saver.json":
                continue
            if path.suffix in {".m", ".h"}:
                if size > MAX_SOURCE_BYTES:
                    findings.add(f"{relative}: {size} bytes, the limit for a source file is {MAX_SOURCE_BYTES}")
                sources.append(path)
                continue
        elif len(parts) == 2 and parts[0] == "Resources" and path.suffix.lower() in IMAGE_SUFFIXES:
            if size > MAX_IMAGE_BYTES:
                findings.add(f"{relative}: {size} bytes, the limit for an image is {MAX_IMAGE_BYTES}")
            continue
        findings.add(f"{relative}: only saver.json, .m and .h files and Resources/*.png|jpg are allowed")
    if total > MAX_FOLDER_BYTES:
        findings.add(f"the folder holds {total} bytes, the limit is {MAX_FOLDER_BYTES}")
    if not any(path.suffix == ".m" for path in sources):
        findings.add("no .m file")
    return sources


def check_sources(saver_dir: Path, slug: str, sources: list[Path], findings: Findings) -> None:
    headers = {path.name for path in sources if path.suffix == ".h"}
    implementation = re.compile(rf"@implementation\s+{re.escape(principal_class(slug))}\b")
    found_principal = False
    for path in sources:
        relative = path.relative_to(saver_dir)
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            findings.add(f"{relative}: not UTF-8 text")
            continue
        for pattern, reason in FORBIDDEN_SOURCE:
            for match in pattern.finditer(text):
                line = text.count("\n", 0, match.start()) + 1
                findings.add(f"{relative}:{line}: {reason} is not allowed")
        for match in INCLUDE_RE.finditer(text):
            line = text.count("\n", 0, match.start()) + 1
            delimiter, name = match.group(1), match.group(2)
            if delimiter == '"':
                if name not in headers:
                    findings.add(f'{relative}:{line}: "{name}" must be a header in this folder')
            elif name.split("/")[0] not in ALLOWED_FRAMEWORK_HEADERS and name not in ALLOWED_SYSTEM_HEADERS:
                findings.add(f"{relative}:{line}: <{name}> is not an allowed header")
        if path.suffix == ".m" and implementation.search(text):
            found_principal = True
    if not found_principal:
        findings.add(f"no @implementation {principal_class(slug)}: it is the class macOS starts")


# MARK: - Binary


def load_policy(path: Path = POLICY_FILE) -> dict[str, list[tuple[re.Pattern, str]]]:
    sections: dict[str, list[tuple[re.Pattern, str]]] = {}
    current: str | None = None
    for number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("[") and line.endswith("]"):
            current = line[1:-1]
            sections.setdefault(current, [])
            continue
        if current is None or " | " not in line:
            raise SystemExit(f"error: {path}:{number}: expected '<regex> | <reason>' inside a section")
        pattern, reason = line.rsplit(" | ", 1)
        try:
            sections[current].append((re.compile(pattern), reason))
        except re.error as error:
            raise SystemExit(f"error: {path}:{number}: {error}")
    return sections


def full_match(rules: list[tuple[re.Pattern, str]], value: str) -> str | None:
    for pattern, reason in rules:
        if pattern.fullmatch(value):
            return reason
    return None


def search(rules: list[tuple[re.Pattern, str]], value: str) -> str | None:
    for pattern, reason in rules:
        if pattern.search(value):
            return reason
    return None


def run(arguments: list[str]) -> str:
    result = subprocess.run(arguments, capture_output=True, text=True, errors="replace")
    if result.returncode != 0:
        raise SystemExit(f"error: {' '.join(arguments)} failed: {result.stderr.strip()}")
    return result.stdout


def section_strings(executable: Path, arch: str, segment: str, section: str) -> list[str]:
    output = run(["otool", "-arch", arch, "-v", "-s", segment, section, str(executable)])
    strings = []
    for line in output.splitlines()[1:]:
        if line.startswith("Contents of"):
            continue
        parts = line.split(None, 1)
        if len(parts) == 2 and re.fullmatch(r"[0-9a-f]+", parts[0]):
            strings.append(parts[1])
    return strings


def section_sizes(executable: Path, arch: str) -> dict[str, int]:
    sizes: dict[str, int] = {}
    name = None
    for line in run(["otool", "-arch", arch, "-l", str(executable)]).splitlines():
        line = line.strip()
        if line.startswith("sectname "):
            name = line.split()[1]
        elif line.startswith("size ") and name is not None:
            sizes[name] = sizes.get(name, 0) + int(line.split()[1], 16)
            name = None
    return sizes


def check_binary(bundle: Path, slug: str, findings: Findings) -> None:
    policy = load_policy()
    executable = bundle / "Contents" / "MacOS" / bundle_name(slug)
    if not executable.is_file():
        findings.add(f"no executable at {executable}")
        return
    size = executable.stat().st_size
    if size > MAX_EXECUTABLE_BYTES:
        findings.add(f"executable is {size} bytes, the limit is {MAX_EXECUTABLE_BYTES}")

    prefix = class_prefix(slug)
    for arch in run(["lipo", "-archs", str(executable)]).split():
        label = f"[{arch}]"

        for line in run(["otool", "-arch", arch, "-L", str(executable)]).splitlines()[1:]:
            install_name = line.strip().split(" (", 1)[0]
            if install_name and full_match(policy["frameworks"], install_name) is None:
                findings.add(f"{label} links {install_name}: only the frameworks in tools/policy.txt are allowed")

        undefined = run(["nm", "-arch", arch, "-u", "-j", str(executable)]).split()
        for symbol in undefined:
            class_match = re.fullmatch(r"_OBJC_(?:CLASS|METACLASS)_\$_(.+)", symbol)
            if class_match:
                reason = full_match(policy["classes-deny"], class_match.group(1))
                if reason:
                    findings.add(f"{label} uses class {class_match.group(1)}: {reason}")
                continue
            reason = full_match(policy["symbols-deny"], symbol)
            if reason:
                findings.add(f"{label} imports {symbol}: {reason}")
            elif full_match(policy["symbols-allow"], symbol) is None:
                findings.add(f"{label} imports {symbol}: not in the symbols a saver may use (tools/policy.txt)")

        defined = run(["nm", "-arch", arch, "-U", "-j", str(executable)]).split()
        classes = sorted(
            {match.group(1) for symbol in defined if (match := re.fullmatch(r"_OBJC_CLASS_\$_(.+)", symbol))}
        )
        for name in classes:
            if not name.startswith(prefix):
                findings.add(f"{label} defines class {name}: every class must start with {prefix}")
        if principal_class(slug) not in classes:
            findings.add(f"{label} does not define {principal_class(slug)}")

        sizes = section_sizes(executable, arch)
        for section in ("__objc_catlist", "__objc_catlist2", "__objc_nlcatlist"):
            if sizes.get(section, 0) > 0:
                findings.add(f"{label} defines categories: they would clash with other savers in the same process")
                break

        if sizes.get("__objc_methname", 0) > 0:
            for selector in section_strings(executable, arch, "__TEXT", "__objc_methname"):
                reason = search(policy["selectors-deny"], selector)
                if reason:
                    findings.add(f"{label} uses selector {selector}: {reason}")

        if sizes.get("__cstring", 0) > 0:
            for text in section_strings(executable, arch, "__TEXT", "__cstring"):
                reason = search(policy["strings-deny"], text)
                if reason:
                    findings.add(f"{label} contains the string '{text}': {reason}")

        for line in run(["otool", "-arch", arch, "-tv", str(executable)]).splitlines():
            reason = search(policy["instructions-deny"], line)
            if reason:
                findings.add(f"{label} instruction '{line.strip()}': {reason}")


# MARK: - Info.plist, entries, catalog


def info_plist(saver_dir: Path, slug: str, manifest: dict) -> dict:
    return {
        "CFBundleDevelopmentRegion": "it",
        "CFBundleDisplayName": manifest["name"],
        "CFBundleExecutable": bundle_name(slug),
        "CFBundleIdentifier": bundle_identifier(slug),
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": manifest["name"],
        "CFBundlePackageType": "BNDL",
        "CFBundleShortVersionString": manifest["version"],
        "CFBundleSupportedPlatforms": ["MacOSX"],
        "CFBundleVersion": manifest["version"],
        "LSMinimumSystemVersion": "14.0",
        "NSPrincipalClass": principal_class(slug),
        "ScreenISOAuthorName": manifest["author"]["name"],
        "ScreenISOAuthorGitHub": manifest["author"]["github"],
    }


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def make_entry(
    saver_dir: Path, archive: Path, repo: str, published_at: str, updated_at: str
) -> dict:
    slug = saver_dir.resolve().name
    manifest = load_manifest(saver_dir)
    tag = f"{slug}-v{manifest['version']}"
    base = f"https://github.com/{repo}/releases/download/{tag}"
    return {
        "id": slug,
        "name": manifest["name"],
        "summary": manifest["summary"],
        "author": {"name": manifest["author"]["name"], "github": manifest["author"]["github"]},
        "version": manifest["version"],
        "bundleName": bundle_name(slug),
        "bundleIdentifier": bundle_identifier(slug),
        "archiveURL": f"{base}/{bundle_name(slug)}.zip",
        "archiveSHA256": sha256(archive),
        "previewURL": f"{base}/{slug}.mp4",
        "posterTime": manifest["posterTime"],
        "publishedAt": normalize_timestamp(published_at),
        "updatedAt": normalize_timestamp(updated_at),
    }


def check_entry(entry: object) -> list[str]:
    if not isinstance(entry, dict):
        return ["entry is not an object"]
    problems = []
    if list(entry) != ENTRY_KEYS:
        problems.append(f"keys {list(entry)} differ from {ENTRY_KEYS}")
    slug = entry.get("id", "")
    if not isinstance(slug, str) or not SLUG_RE.match(slug):
        problems.append(f"id '{slug}' is not a slug")
    if not re.fullmatch(r"[0-9a-f]{64}", str(entry.get("archiveSHA256", ""))):
        problems.append("archiveSHA256 is not a hex SHA-256")
    for key in ("archiveURL", "previewURL"):
        if not str(entry.get(key, "")).startswith("https://"):
            problems.append(f"{key} is not an https URL")
    return problems


def make_catalog(entries: list[dict]) -> dict:
    ids = [entry["id"] for entry in entries]
    duplicates = sorted({slug for slug in ids if ids.count(slug) > 1})
    if duplicates:
        raise SystemExit(f"error: duplicate ids in the catalog: {duplicates}")
    for entry in entries:
        problems = check_entry(entry)
        if problems:
            raise SystemExit(f"error: entry {entry.get('id')}: {'; '.join(problems)}")
    return {
        "schemaVersion": 1,
        "generatedAt": utc_now(),
        "savers": sorted(entries, key=lambda entry: entry["id"]),
    }


def write_json(value: object, path: Path) -> None:
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


# MARK: - Commands


def saver_dir_and_slug(text: str) -> tuple[Path, str]:
    saver_dir = Path(text)
    if not saver_dir.is_dir():
        raise SystemExit(f"error: no saver folder at {saver_dir}")
    slug = saver_dir.resolve().name
    require_slug(slug)
    return saver_dir, slug


def command_manifest(arguments: argparse.Namespace) -> int:
    saver_dir, slug = saver_dir_and_slug(arguments.saver_dir)
    findings = Findings()
    check_manifest(load_manifest(saver_dir), findings)
    return findings.report(f"{slug}: saver.json")


def command_source(arguments: argparse.Namespace) -> int:
    saver_dir, slug = saver_dir_and_slug(arguments.saver_dir)
    findings = Findings()
    check_manifest(load_manifest(saver_dir), findings)
    sources = check_layout(saver_dir, findings)
    check_sources(saver_dir, slug, sources, findings)
    return findings.report(f"{slug}: manifest, files and sources")


def command_binary(arguments: argparse.Namespace) -> int:
    require_slug(arguments.slug)
    findings = Findings()
    check_binary(Path(arguments.bundle), arguments.slug, findings)
    return findings.report(f"{arguments.slug}: binary")


def command_infoplist(arguments: argparse.Namespace) -> int:
    saver_dir, slug = saver_dir_and_slug(arguments.saver_dir)
    manifest = load_manifest(saver_dir)
    findings = Findings()
    check_manifest(manifest, findings)
    if findings.report(f"{slug}: saver.json"):
        return 1
    with open(arguments.output, "wb") as handle:
        plistlib.dump(info_plist(saver_dir, slug, manifest), handle)
    return 0


def command_field(arguments: argparse.Namespace) -> int:
    saver_dir, _ = saver_dir_and_slug(arguments.saver_dir)
    value: object = load_manifest(saver_dir)
    for key in arguments.key.split("."):
        if not isinstance(value, dict) or key not in value:
            raise SystemExit(f"error: saver.json has no {arguments.key}")
        value = value[key]
    print(value)
    return 0


def command_entry(arguments: argparse.Namespace) -> int:
    saver_dir, _ = saver_dir_and_slug(arguments.saver_dir)
    entry = make_entry(
        saver_dir, Path(arguments.archive), arguments.repo, arguments.published_at, arguments.updated_at
    )
    problems = check_entry(entry)
    if problems:
        raise SystemExit(f"error: {'; '.join(problems)}")
    write_json(entry, Path(arguments.output))
    return 0


def command_catalog(arguments: argparse.Namespace) -> int:
    entries = []
    for path in sorted(Path(arguments.entries_dir).glob("*.json")):
        entries.append(json.loads(path.read_text(encoding="utf-8")))
    write_json(make_catalog(entries), Path(arguments.output))
    print(f"catalog: {len(entries)} savers in {arguments.output}")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="saverpolicy.py")
    commands = parser.add_subparsers(dest="command", required=True)

    manifest = commands.add_parser("manifest", help="validate saver.json")
    manifest.add_argument("saver_dir")
    manifest.set_defaults(handler=command_manifest)

    source = commands.add_parser("source", help="validate saver.json, the files and the sources")
    source.add_argument("saver_dir")
    source.set_defaults(handler=command_source)

    binary = commands.add_parser("binary", help="check a built .saver against tools/policy.txt")
    binary.add_argument("bundle")
    binary.add_argument("--slug", required=True)
    binary.set_defaults(handler=command_binary)

    infoplist = commands.add_parser("infoplist", help="write the Info.plist of a saver")
    infoplist.add_argument("saver_dir")
    infoplist.add_argument("output")
    infoplist.set_defaults(handler=command_infoplist)

    field = commands.add_parser("field", help="print a value of saver.json, such as version or author.github")
    field.add_argument("saver_dir")
    field.add_argument("key")
    field.set_defaults(handler=command_field)

    entry = commands.add_parser("entry", help="write the catalog entry of a release")
    entry.add_argument("saver_dir")
    entry.add_argument("--archive", required=True)
    entry.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", DEFAULT_REPO))
    entry.add_argument("--published-at", required=True)
    entry.add_argument("--updated-at", required=True)
    entry.add_argument("--output", required=True)
    entry.set_defaults(handler=command_entry)

    catalog = commands.add_parser("catalog", help="assemble catalog.json from entry files")
    catalog.add_argument("entries_dir")
    catalog.add_argument("--output", required=True)
    catalog.set_defaults(handler=command_catalog)

    arguments = parser.parse_args(argv)
    return arguments.handler(arguments)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
