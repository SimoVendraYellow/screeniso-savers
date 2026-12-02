"""Rules of tools/pr_scope.py on throwaway git repositories in a temporary folder."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "tools"))

import pr_scope  # noqa: E402


def manifest(github: str = "alice", version: str = "1.0.0", name: str = "Onde") -> dict:
    return {
        "name": name,
        "summary": "Una prova.",
        "author": {"name": "Alice Rossi", "github": github},
        "version": version,
        "posterTime": 2,
    }


class Repo:
    def __init__(self, root: Path) -> None:
        self.root = root
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.name", "Test")
        self.git("config", "user.email", "test@example.invalid")
        self.write("README.md", "catalog\n")
        self.write("savers/.gitkeep", "")
        self.base = self.commit("base")

    def git(self, *arguments: str) -> str:
        return subprocess.run(
            ["git", "-C", str(self.root), *arguments], check=True, capture_output=True, text=True
        ).stdout

    def write(self, path: str, text: str) -> None:
        target = self.root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text, encoding="utf-8")

    def saver(self, slug: str, value: dict) -> None:
        self.write(f"savers/{slug}/saver.json", json.dumps(value))
        self.write(f"savers/{slug}/SIView.m", "// source\n")

    def commit(self, message: str) -> str:
        self.git("add", "-A")
        self.git("commit", "-q", "--allow-empty", "-m", message)
        return self.git("rev-parse", "HEAD").strip()

    def branch(self) -> None:
        self.git("checkout", "-q", "-b", f"pr-{self.git('rev-parse', '--short', 'HEAD').strip()}")


class PullRequestScopeTests(unittest.TestCase):
    def setUp(self) -> None:
        self.directory = tempfile.TemporaryDirectory()
        self.repo = Repo(Path(self.directory.name))

    def tearDown(self) -> None:
        self.directory.cleanup()

    def decide(self, head: str, author: str = "alice", association: str = "NONE", base: str | None = None) -> list:
        return pr_scope.decide(self.repo.root, base or self.repo.base, head, author, association)

    def on_main(self, slug: str, value: dict) -> None:
        self.repo.saver(slug, value)
        self.repo.base = self.repo.commit(f"add {slug}")

    def test_new_saver_by_its_author_is_built(self) -> None:
        self.repo.saver("onde", manifest())
        self.assertEqual(self.decide(self.repo.commit("pr")), ["onde"])

    def test_author_login_is_case_insensitive(self) -> None:
        self.repo.saver("onde", manifest(github="Alice"))
        self.assertEqual(self.decide(self.repo.commit("pr"), author="ALICE"), ["onde"])

    def test_new_saver_signed_by_someone_else_is_refused(self) -> None:
        self.repo.saver("onde", manifest(github="bob"))
        with self.assertRaisesRegex(pr_scope.ScopeError, "pull request comes from alice"):
            self.decide(self.repo.commit("pr"))

    def test_two_savers_in_one_pull_request_are_refused(self) -> None:
        self.repo.saver("onde", manifest())
        self.repo.saver("stelle", manifest())
        with self.assertRaisesRegex(pr_scope.ScopeError, "one saver per pull request"):
            self.decide(self.repo.commit("pr"))

    def test_contributor_cannot_touch_tools(self) -> None:
        self.repo.saver("onde", manifest())
        self.repo.write("tools/policy.txt", "[frameworks]\n")
        with self.assertRaisesRegex(pr_scope.ScopeError, "only files inside savers/<slug>/"):
            self.decide(self.repo.commit("pr"))

    def test_owner_can_touch_tools(self) -> None:
        self.repo.write("tools/policy.txt", "[frameworks]\n")
        self.assertEqual(self.decide(self.repo.commit("pr"), author="mbilo126", association="OWNER"), [])

    def test_update_with_a_higher_version_is_built(self) -> None:
        self.on_main("onde", manifest())
        self.repo.saver("onde", manifest(version="1.1.0"))
        self.assertEqual(self.decide(self.repo.commit("pr")), ["onde"])

    def test_update_without_a_higher_version_is_refused(self) -> None:
        self.on_main("onde", manifest(version="1.2.0"))
        self.repo.saver("onde", manifest(version="1.2.0", name="Onde nuove"))
        with self.assertRaisesRegex(pr_scope.ScopeError, "must be greater than 1.2.0"):
            self.decide(self.repo.commit("pr"))

    def test_update_by_someone_else_is_refused(self) -> None:
        self.on_main("onde", manifest())
        self.repo.saver("onde", manifest(version="1.0.1"))
        with self.assertRaisesRegex(pr_scope.ScopeError, "only its author alice can change it"):
            self.decide(self.repo.commit("pr"), author="bob")

    def test_owner_can_update_any_saver(self) -> None:
        self.on_main("onde", manifest())
        self.repo.saver("onde", manifest(version="1.0.1"))
        self.assertEqual(self.decide(self.repo.commit("pr"), author="mbilo126", association="OWNER"), ["onde"])

    def test_author_cannot_change(self) -> None:
        self.on_main("onde", manifest())
        self.repo.saver("onde", manifest(github="bob", version="2.0.0"))
        with self.assertRaisesRegex(pr_scope.ScopeError, "author.github cannot change"):
            self.decide(self.repo.commit("pr"))

    def test_slugs_with_the_same_class_prefix_are_refused(self) -> None:
        self.on_main("ab1c", manifest())
        self.repo.saver("ab-1c", manifest())
        with self.assertRaisesRegex(pr_scope.ScopeError, "same class prefix SIAb1c as ab1c"):
            self.decide(self.repo.commit("pr"))

    def test_invalid_manifest_is_refused(self) -> None:
        self.repo.saver("onde", manifest(version="1.0"))
        with self.assertRaisesRegex(pr_scope.ScopeError, "MAJOR.MINOR.PATCH"):
            self.decide(self.repo.commit("pr"))

    def test_invalid_slug_is_refused(self) -> None:
        self.repo.saver("Onde_Blu", manifest())
        with self.assertRaisesRegex(pr_scope.ScopeError, "folder name"):
            self.decide(self.repo.commit("pr"))

    def test_author_can_remove_their_saver(self) -> None:
        self.on_main("onde", manifest())
        self.repo.git("rm", "-q", "-r", "savers/onde")
        self.assertEqual(self.decide(self.repo.commit("pr")), [])

    def test_someone_else_cannot_remove_a_saver(self) -> None:
        self.on_main("onde", manifest())
        self.repo.git("rm", "-q", "-r", "savers/onde")
        with self.assertRaisesRegex(pr_scope.ScopeError, "only its author alice can remove it"):
            self.decide(self.repo.commit("pr"), author="bob")


if __name__ == "__main__":
    unittest.main()
