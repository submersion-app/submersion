#!/usr/bin/env python3
"""Unit tests for review_depth.py."""

import importlib.util
import json
import os
import subprocess
import sys
import unittest
from unittest import mock

_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "review_depth", os.path.join(_HERE, "review_depth.py")
)
depth = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(depth)


def entry(path, additions=1, deletions=0, patch="@@ -1 +1 @@\n+x"):
    return {
        "filename": path,
        "additions": additions,
        "deletions": deletions,
        "patch": patch,
    }


class ClassifyTest(unittest.TestCase):
    def test_generated_files_are_not_code(self):
        for path in (
            "lib/core/database/database.g.dart",
            "lib/x.freezed.dart",
            "test/x.mocks.dart",
            "linux/flutter/generated_plugin_registrant.cc",
            "macos/Flutter/GeneratedPluginRegistrant.swift",
            "pubspec.lock",
            "drift_schemas/drift_schema_v3.json",
            "lib/l10n/app_localizations_de.dart",
        ):
            with self.subTest(path=path):
                self.assertEqual(depth.classify(path), "generated")

    def test_translations_tests_and_docs(self):
        self.assertEqual(depth.classify("lib/l10n/arb/app_de.arb"), "l10n")
        self.assertEqual(depth.classify("test/features/a_test.dart"), "test")
        self.assertEqual(depth.classify("integration_test/app_test.dart"), "test")
        self.assertEqual(depth.classify("packages/p/test/a_test.dart"), "test")
        self.assertEqual(depth.classify("docs/user/guide.md"), "docs")
        self.assertEqual(depth.classify("README.md"), "docs")

    def test_hand_written_code(self):
        for path in (
            "lib/features/dive_log/dive.dart",
            "android/app/src/main/kotlin/Main.kt",
            "ios/Runner/AppDelegate.swift",
            "scripts/review/review_depth.py",
            ".github/workflows/ci.yaml",
            "android/app/build.gradle",
        ):
            with self.subTest(path=path):
                self.assertEqual(depth.classify(path), "code")

    def test_everything_else(self):
        self.assertEqual(depth.classify("assets/icon.png"), "other")


class ChangedLinesTest(unittest.TestCase):
    def test_keeps_added_and_removed_lines_without_headers(self):
        patch = "--- a/x\n+++ b/x\n@@ -1,2 +1,2 @@\n-old\n+new\n context"
        self.assertEqual(depth.changed_lines(patch), ["old", "new"])

    def test_missing_patch(self):
        self.assertEqual(depth.changed_lines(None), [])


class ToIntTest(unittest.TestCase):
    def test_binary_and_missing_counts_are_zero(self):
        self.assertEqual(depth.to_int("-"), 0)
        self.assertEqual(depth.to_int(None), 0)
        self.assertEqual(depth.to_int("7"), 7)


class SummarizeTest(unittest.TestCase):
    def test_no_code_means_low(self):
        result = depth.summarize(
            [entry("test/a_test.dart", 40), entry("docs/a.md", 10)]
        )
        self.assertEqual(result["code_lines"], 0)
        self.assertEqual(result["depth"], "low")
        self.assertEqual(result["files_total"], 2)

    def test_code_means_high_and_counts_both_directions(self):
        result = depth.summarize([entry("lib/a.dart", 3, 2), entry("lib/b.dart", "4", "1")])
        self.assertEqual(result["code_lines"], 10)
        self.assertEqual(result["code_files"], 2)
        self.assertEqual(result["depth"], "high")

    def test_native_by_extension_and_by_channel(self):
        result = depth.summarize(
            [
                entry("ios/Runner/Plugin.swift"),
                entry("lib/bridge.dart", patch="+const c = MethodChannel('x');"),
                entry("lib/plain.dart", patch="+final a = 1;"),
            ]
        )
        self.assertEqual(
            result["risk_fixed"]["native"],
            ["ios/Runner/Plugin.swift", "lib/bridge.dart"],
        )

    def test_schema_by_pattern_in_dart_only(self):
        cases = {
            "lib/t.dart": "+class Dives extends Table {",
            "lib/m.dart": "+  await customStatement('ALTER TABLE dives ADD x');",
            "lib/i.dart": "+ CREATE UNIQUE INDEX idx ON t(a)",
            "lib/v.dart": "+    if (from < 42) {",
            "lib/s.dart": "+  int get schemaVersion => 43;",
            "scripts/x.py": "+# ALTER TABLE in a comment of a script",
        }
        result = depth.summarize([entry(p, patch=t) for p, t in cases.items()])
        self.assertEqual(
            sorted(result["risk_fixed"]["schema"]),
            ["lib/i.dart", "lib/m.dart", "lib/s.dart", "lib/t.dart", "lib/v.dart"],
        )

    def test_any_change_under_migrations_counts(self):
        result = depth.summarize(
            [entry("lib/core/database/migrations/v44.dart", patch="+// data fix")]
        )
        self.assertEqual(
            result["risk_fixed"]["schema"], ["lib/core/database/migrations/v44.dart"]
        )

    def test_file_without_patch_is_reported(self):
        result = depth.summarize([entry("lib/huge.dart", 5000, 0, patch=None)])
        self.assertEqual(result["no_patch"], ["lib/huge.dart"])

    def test_malformed_entries_are_skipped(self):
        result = depth.summarize(["oops", {"additions": 3}, entry("lib/a.dart")])
        self.assertEqual(result["code_files"], 1)


class FilesFromPrTest(unittest.TestCase):
    def test_pages_until_a_short_page(self):
        pages = [[entry("lib/a%d.dart" % i) for i in range(100)], [entry("lib/z.dart")]]
        calls = []

        def fake_run(args):
            calls.append(args)
            return json.dumps(pages[len(calls) - 1])

        files = depth.files_from_pr("12", "owner/name", run=fake_run)
        self.assertEqual(len(files), 101)
        self.assertEqual(
            calls[1], ["gh", "api", "repos/owner/name/pulls/12/files?per_page=100&page=2"]
        )

    def test_unexpected_answer_raises(self):
        with self.assertRaises(ValueError):
            depth.files_from_pr("12", "o/n", run=lambda args: json.dumps({"message": "x"}))


class FilesFromGitTest(unittest.TestCase):
    def test_reads_numstat_and_patches(self):
        def fake_run(args):
            if args[:2] == ["diff", "--numstat"]:
                return "3\t1\tlib/a.dart\n-\t-\tassets/b.png\nbad line\n"
            return "+patch of %s" % args[-1]

        files = depth.files_from_git("main...HEAD", run=fake_run)
        self.assertEqual([f["filename"] for f in files], ["lib/a.dart", "assets/b.png"])
        self.assertEqual(files[0]["patch"], "+patch of lib/a.dart")


class MainTest(unittest.TestCase):
    def test_reads_stdin_and_prints_json(self):
        script = os.path.join(_HERE, "review_depth.py")
        out = subprocess.run(
            [sys.executable, "-I", script],
            input=json.dumps([entry("lib/a.dart", 2, 2)]),
            capture_output=True,
            text=True,
            encoding="utf-8",
            check=True,
        ).stdout
        self.assertEqual(json.loads(out)["code_lines"], 4)

    def test_pr_mode_uses_the_given_repo(self):
        with mock.patch.object(depth, "files_from_pr", return_value=[]) as fetch:
            with mock.patch("builtins.print"):
                depth.main(["--pr", "7", "--repo", "a/b"])
        fetch.assert_called_once_with("7", "a/b")


if __name__ == "__main__":
    unittest.main()
