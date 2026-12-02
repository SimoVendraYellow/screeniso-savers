"""Names, manifest, catalog entries and the catalog of tools/saverpolicy.py."""

from __future__ import annotations

import hashlib
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "tools"))

import saverpolicy  # noqa: E402


def manifest(**changes: object) -> dict:
    value = {
        "name": "Onde marine",
        "summary": "Una prova.",
        "author": {"name": "Alice Rossi", "github": "alice"},
        "version": "1.2.3",
        "posterTime": 2,
    }
    value.update(changes)
    return value


class NameTests(unittest.TestCase):
    def test_names_follow_the_contract_with_the_app(self) -> None:
        self.assertEqual(saverpolicy.principal_class("onde-marine"), "SIOndeMarineView")
        self.assertEqual(saverpolicy.bundle_name("onde-marine"), "ScreenISO-onde-marine")
        self.assertEqual(
            saverpolicy.bundle_identifier("onde-marine"), "it.yellowtech.screeniso.community.onde-marine"
        )

    def test_slug_rule(self) -> None:
        for slug in ("onde", "onde-marine", "a1-b2", "abc"):
            self.assertTrue(saverpolicy.SLUG_RE.match(slug), slug)
        for slug in ("Onde", "onde_marine", "onde--marine", "-onde", "onde-", "1onde"):
            self.assertFalse(saverpolicy.SLUG_RE.match(slug), slug)


class ManifestTests(unittest.TestCase):
    def findings(self, value: dict) -> list[str]:
        findings = saverpolicy.Findings()
        saverpolicy.check_manifest(value, findings)
        return findings.items

    def test_valid_manifest(self) -> None:
        self.assertEqual(self.findings(manifest()), [])

    def test_each_rule(self) -> None:
        cases = {
            "keys": manifest(extra=True),
            "name must be": manifest(name=""),
            "the limit is 140": manifest(summary="x" * 141),
            "control characters": manifest(name="Onde\nmarine"),
            "not a GitHub login": manifest(author={"name": "Alice", "github": "-alice"}),
            "MAJOR.MINOR.PATCH": manifest(version="01.0.0"),
            "posterTime must be between": manifest(posterTime=12),
            "posterTime must be a number": manifest(posterTime=True),
        }
        for expected, value in cases.items():
            with self.subTest(expected):
                self.assertTrue(any(expected in item for item in self.findings(value)), self.findings(value))


class CatalogTests(unittest.TestCase):
    def setUp(self) -> None:
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)

    def tearDown(self) -> None:
        self.directory.cleanup()

    def entry(self, slug: str) -> dict:
        saver_dir = self.root / slug
        saver_dir.mkdir()
        (saver_dir / "saver.json").write_text(json.dumps(manifest()), encoding="utf-8")
        archive = self.root / f"{slug}.zip"
        archive.write_bytes(b"zip")
        return saverpolicy.make_entry(
            saver_dir, archive, "mbilo126/screeniso-savers", "2026-12-01T09:00:00Z", "2026-12-02T10:30:00.5Z"
        )

    def test_entry_matches_the_contract(self) -> None:
        entry = self.entry("onde-marine")
        self.assertEqual(list(entry), saverpolicy.ENTRY_KEYS)
        self.assertEqual(saverpolicy.check_entry(entry), [])
        self.assertEqual(
            entry["archiveURL"],
            "https://github.com/mbilo126/screeniso-savers/releases/download/"
            "onde-marine-v1.2.3/ScreenISO-onde-marine.zip",
        )
        self.assertEqual(
            entry["previewURL"],
            "https://github.com/mbilo126/screeniso-savers/releases/download/onde-marine-v1.2.3/onde-marine.mp4",
        )
        self.assertEqual(entry["archiveSHA256"], hashlib.sha256(b"zip").hexdigest())
        self.assertEqual(entry["publishedAt"], "2026-12-01T09:00:00.000Z")
        self.assertEqual(entry["updatedAt"], "2026-12-02T10:30:00.500Z")

    def test_catalog_is_sorted_by_id(self) -> None:
        catalog = saverpolicy.make_catalog([self.entry("stelle"), self.entry("onde")])
        self.assertEqual(catalog["schemaVersion"], 1)
        self.assertEqual([entry["id"] for entry in catalog["savers"]], ["onde", "stelle"])
        self.assertRegex(catalog["generatedAt"], r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$")

    def test_catalog_refuses_duplicates(self) -> None:
        entry = self.entry("onde")
        with self.assertRaises(SystemExit):
            saverpolicy.make_catalog([entry, dict(entry)])


class PolicyFileTests(unittest.TestCase):
    def test_every_section_is_present(self) -> None:
        sections = saverpolicy.load_policy()
        for name in (
            "frameworks",
            "symbols-allow",
            "symbols-deny",
            "classes-deny",
            "selectors-deny",
            "strings-deny",
            "instructions-deny",
        ):
            self.assertTrue(sections.get(name), name)


if __name__ == "__main__":
    unittest.main()
