#!/usr/bin/env python3
"""Unit tests for review_depth.py."""

import contextlib
import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "review_depth", os.path.join(_HERE, "review_depth.py")
)
depth = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(depth)

SUBMODULE = "packages/libdivecomputer_plugin/third_party/libdivecomputer"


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
            "lib/x.generated.dart",
            "packages/p/android/src/main/kotlin/Api.g.kt",
            "packages/p/ios/Classes/Api.g.swift",
            "packages/p/windows/api.g.cc",
            "linux/flutter/generated_plugin_registrant.cc",
            "macos/Flutter/GeneratedPluginRegistrant.swift",
            "pubspec.lock",
            "drift_schemas/drift_schema_v3.json",
            "lib/l10n/arb/app_localizations_de.dart",
        ):
            with self.subTest(path=path):
                self.assertEqual(depth.classify(path), "generated")

    def test_translations_tests_and_docs(self):
        self.assertEqual(depth.classify("lib/l10n/arb/app_de.arb"), "l10n")
        self.assertEqual(depth.classify("test/features/a_test.dart"), "test")
        self.assertEqual(depth.classify("integration_test/app_test.dart"), "test")
        self.assertEqual(depth.classify("packages/p/test/a_test.dart"), "test")
        self.assertEqual(depth.classify("scripts/review/post_review_test.py"), "test")
        for path in (
            "macos/RunnerTests/QuitWatchdogTests.swift",
            "ios/RunnerTests/Info.plist",
            "packages/p/android/src/androidTest/kotlin/ParseTest.kt",
            "packages/p/android/src/main/kotlin/ParseTest.kt",
            "packages/p/darwin/Tests/PacketReadBufferTests/main.swift",
            "scripts/release/fastlane_beta_changelog_test.rb",
        ):
            with self.subTest(path=path):
                self.assertEqual(depth.classify(path), "test")
        self.assertEqual(depth.classify("docs/README.md"), "docs")
        self.assertEqual(depth.classify("README.md"), "docs")

    def test_hand_written_code(self):
        for path in (
            "lib/features/dive_log/dive.dart",
            "lib/l10n/l10n_extension.dart",
            "android/app/src/main/kotlin/Main.kt",
            "android/app/src/main/AndroidManifest.xml",
            "ios/Runner/Info.plist",
            "ios/Podfile",
            "ios/fastlane/Fastfile",
            "linux/CMakeLists.txt",
            "ios/Runner.xcodeproj/project.pbxproj",
            "packages/libdivecomputer_plugin/patches/0001-fix.patch",
            "ios/Runner/Base.lproj/LaunchScreen.storyboard",
            "ios/Runner/PrivacyInfo.xcprivacy",
            "ios/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme",
            "android/gradle.properties",
            "windows/runner/Runner.rc",
            "windows/runner/runner.exe.manifest",
            "web/index.html",
            "scripts/review/review_depth.py",
            ".github/workflows/ci.yaml",
            "android/app/build.gradle",
            "hooks/pre-push",
            ".gitmodules",
            "web/manifest.json",
            "web_hosting/Caddyfile",
            "assets/data/emergency_numbers.json",
            "assets/data/tide/noaa_stations.json",
            "config/place-lookup.json",
            "scripts/release/linux_soname_map.json",
            "scripts/requirements.txt",
            "CLAUDE.md",
            ".github/copilot-instructions.md",
            "scripts/web/sqlite3_wasm.lock",
            ".claude/skills/submersion-review/workflow.md",
            ".github/flutter-version.txt",
            "web_hosting/_headers",
            "web_hosting/nginx.conf",
            "assets/materials/lake_terrain.fmat",
            "lib/features/gas_calculators/domain/tank_spec.dart",
            "packages/p/android/src/main/kotlin/Latest.kt",
            SUBMODULE,
        ):
            with self.subTest(path=path):
                self.assertEqual(depth.classify(path), "code")

    def test_everything_else(self):
        self.assertEqual(depth.classify("assets/icon.png"), "other")


class SubmodulePathsTest(unittest.TestCase):
    def test_reads_gitmodules(self):
        with tempfile.TemporaryDirectory() as root:
            with open(os.path.join(root, ".gitmodules"), "w", encoding="utf-8") as fh:
                fh.write('[submodule "a"]\n\tpath = third_party/a\n\turl = x\n')
            self.assertEqual(depth.submodule_paths(root), {"third_party/a"})

    def test_missing_file(self):
        with tempfile.TemporaryDirectory() as root:
            self.assertEqual(depth.submodule_paths(root), set())

    def test_this_repository(self):
        self.assertIn(SUBMODULE, depth.SUBMODULES)


class ChangedLinesTest(unittest.TestCase):
    def test_a_form_feed_or_line_separator_is_no_line_break(self):
        self.assertEqual(depth.changed_lines("@@ -0,0 +1 @@\n+a\u2028ALTER TABLE x\f b"), ["a\u2028ALTER TABLE x\f b"])

    def test_keeps_added_and_removed_lines_without_headers(self):
        patch = "--- a/x\n+++ b/x\n@@ -1,2 +1,2 @@\n-old\n+new\n context"
        self.assertEqual(depth.changed_lines(patch), ["old", "new"])

    def test_lines_that_look_like_headers_inside_a_hunk(self):
        patch = "@@ -1,2 +1,2 @@\n--- a removed rule\n+++ an added marker"
        self.assertEqual(depth.changed_lines(patch), ["-- a removed rule", "++ an added marker"])

    def test_headers_of_a_second_file(self):
        patch = "@@ -1 +1 @@\n+a\ndiff --git a/y b/y\n--- a/y\n+++ b/y\n@@ -1 +1 @@\n-b"
        self.assertEqual(depth.changed_lines(patch), ["a", "b"])

    def test_missing_patch(self):
        self.assertEqual(depth.changed_lines(None), [])


class ToIntTest(unittest.TestCase):
    def test_binary_and_missing_counts_are_zero(self):
        self.assertEqual(depth.to_int("-"), 0)
        self.assertEqual(depth.to_int(None), 0)
        self.assertEqual(depth.to_int("7"), 7)


class SummarizeTest(unittest.TestCase):
    def test_no_code_means_low(self):
        result = depth.summarize([entry("test/a_test.dart", 40), entry("docs/a.md", 10)])
        self.assertEqual(result["code_lines"], 0)
        self.assertEqual(result["depth"], "low")
        self.assertEqual(result["files_total"], 2)

    def test_code_means_high_and_counts_both_directions(self):
        result = depth.summarize([entry("lib/a.dart", 3, 2), entry("lib/b.dart", "4", "1")])
        self.assertEqual(result["code_lines"], 10)
        self.assertEqual(result["code_files"], 2)
        self.assertEqual(result["depth"], "high")

    def test_submodule_only_change_is_high(self):
        result = depth.summarize([entry(SUBMODULE, "-", "-", patch=None)])
        self.assertEqual(result["depth"], "high")
        self.assertEqual(result["risk_fixed"]["native"], [SUBMODULE])

    def test_manifest_only_change_is_high(self):
        result = depth.summarize([entry("android/app/src/main/AndroidManifest.xml")])
        self.assertEqual(result["depth"], "high")

    def test_native_by_path(self):
        result = depth.summarize(
            [
                entry("ios/Runner/Plugin.swift"),
                entry("packages/libdivecomputer_plugin/patches/0001-fix.patch"),
                entry("packages/libdivecomputer_plugin/pigeons/api.dart"),
                entry(SUBMODULE, patch=None),
            ]
        )
        self.assertEqual(len(result["risk_fixed"]["native"]), 4)

    def test_native_boundary_in_dart_only(self):
        cases = {
            "lib/channel.dart": "+const c = MethodChannel('x');",
            "lib/invoke.dart": "+  await _channel.invokeMethod('start');",
            "lib/ffi.dart": "+import 'dart:ffi';",
            "lib/plain.dart": "+final a = 1;",
            "scripts/x.py": "+# mentions MethodChannel in a script",
        }
        result = depth.summarize([entry(p, patch="@@ -1 +1 @@\n" + t) for p, t in cases.items()])
        self.assertEqual(
            sorted(result["risk_fixed"]["native"]),
            ["lib/channel.dart", "lib/ffi.dart", "lib/invoke.dart"],
        )

    def test_schema_by_pattern_in_dart_only(self):
        cases = {
            "lib/t.dart": "+class Dives extends Table {",
            "lib/m.dart": "+  await customStatement('ALTER TABLE dives ADD x');",
            "lib/i.dart": "+ CREATE UNIQUE INDEX idx ON t(a)",
            "lib/tr.dart": "+ CREATE TRIGGER log_insert AFTER INSERT ON dives",
            "lib/tmp.dart": "+ CREATE TEMP TABLE scratch (a)",
            "lib/core/database/database.dart": "+    if (from < 42) {",
            "lib/features/stats/range.dart": "+    if (from < 0) {",
            "lib/features/list.dart": "+    items.drop(2);",
            "lib/features/view.dart": "+  // users can drop() items from their views",
            "lib/s.dart": "+  int get schemaVersion => 43;",
            "lib/plain.dart": "+  final table = 'dives';",
            "scripts/x.py": "+# ALTER TABLE in a comment of a script",
        }
        result = depth.summarize([entry(p, patch="@@ -1 +1 @@\n" + t) for p, t in cases.items()])
        self.assertEqual(
            sorted(result["risk_fixed"]["schema"]),
            ["lib/core/database/database.dart", "lib/i.dart", "lib/m.dart", "lib/s.dart", "lib/t.dart", "lib/tmp.dart", "lib/tr.dart"],
        )

    def test_changed_columns_and_keys_count_as_schema(self):
        cases = {
            "lib/core/database/tables/site_tables.dart": "+  TextColumn get phone => text().nullable()();",
            "lib/core/database/tables/multi_line.dart": "+      .withDefault(const Constant(0))();",
            "lib/core/database/local_cache_site_tables.dart": "+  Set<Column> get primaryKey => {id};",
            "lib/core/database/database.dart": "-  Int64Column get size => int64()();",
            "lib/core/database/tables/comment.dart": "+  /// The phone number.\n+\n+  // note",
            "lib/core/database/view_only_open_tables.dart": "+  final open = <String>{};",
            "lib/features/plain.dart": "+  final column = TextColumn;",
        }
        files = [
            entry(p, patch="@@ -1 +1 @@\n" + t) for p, t in cases.items()
        ]
        self.assertEqual(
            depth.summarize(files)["risk_fixed"]["schema"], list(cases)[:4]
        )

    def test_any_change_under_migrations_counts(self):
        result = depth.summarize(
            [entry("lib/core/database/migrations/v44.dart", patch="@@ -1 +1 @@\n+// data fix")]
        )
        self.assertEqual(result["risk_fixed"]["schema"], ["lib/core/database/migrations/v44.dart"])

    def test_dart_file_without_patch_is_an_unknown_risk(self):
        result = depth.summarize(
            [entry("lib/huge.dart", 5000, 0, patch=None), entry("android/big.xml", 900, 0, patch=None)]
        )
        self.assertEqual(result["no_patch"], ["lib/huge.dart", "android/big.xml"])
        self.assertEqual(result["risk_unknown"], ["lib/huge.dart"])

    def test_pure_rename_is_not_an_unknown_risk(self):
        result = depth.summarize([entry("lib/new_name.dart", 0, 0, patch=None)])
        self.assertEqual(result["risk_unknown"], [])
        self.assertEqual(result["no_patch"], [])

    def test_data_steps_of_migrations_are_schema(self):
        # A tree of its own: the real imports change with every migration.
        folder = "lib/core/database"
        sources = {
            "migrations/ladder.dart": "import 'package:submersion/core/database/a_step.dart';\n"
            "import '../database.dart';\nimport 'dart:io';\n",
            "a_step.dart": "import 'inner_rows.dart';\n",
            "inner_rows.dart": "",
            "database.dart": "import 'cache_stamp.dart';\n",
            "cache_stamp.dart": "",
        }
        with tempfile.TemporaryDirectory() as root:
            for name, text in sources.items():
                path = os.path.join(root, *folder.split("/"), *name.split("/"))
                os.makedirs(os.path.dirname(path), exist_ok=True)
                with open(path, "w", encoding="utf-8") as fh:
                    fh.write(text)
            steps = depth.migration_steps(root)
            self.assertEqual(steps, {folder + "/a_step.dart", folder + "/inner_rows.dart"})
            with mock.patch.object(depth, "ROOT", root), mock.patch.object(depth, "MIGRATION_STEPS", steps):
                for name, schema in (
                    ("a_step", True),
                    ("inner_rows", True),  # only through another step
                    ("not_here_yet_repair", True),  # merged after this checkout
                    ("cache_stamp", False),  # here, and no migration uses it
                    ("database", False),
                ):
                    with self.subTest(name=name):
                        path = "%s/%s.dart" % (folder, name)
                        out = depth.summarize([entry(path, patch="@@ -1 +1 @@\n+  return a + b;")])
                        self.assertEqual(out["risk_fixed"]["schema"], [path] if schema else [])
        self.assertTrue(depth.MIGRATION_STEPS)

    def test_a_new_submodule_is_native(self):
        out = depth.summarize([entry("third_party/newlib", patch="@@ -0,0 +1 @@\n+Subproject commit abc")])
        self.assertEqual((out["depth"], out["risk_fixed"]["native"]), ("high", ["third_party/newlib"]))

    def test_more_signs_of_schema_and_native_changes(self):
        for path, line, risk in (
            ("lib/core/database/local_cache_database.dart", "      .withDefault(const Constant(0))();", "schema"),
            ("lib/core/database/local_cache_database.dart", "@TableIndex(name: 'a', columns: {#b})", "schema"),
            ("lib/core/database/database.dart", "await m.createAll();", "schema"),
            ("lib/core/database/database.dart", "  static const int currentSchemaVersion = 831;", "schema"),
            ("lib/core/x.dart", "await _channel.invokeMapMethod<String, dynamic>('a');", "native"),
            ("lib/core/x.dart", "_events.receiveBroadcastStream()", "native"),
            ("lib/core/network/x_io.dart", "final f = lib.lookupFunction<A, B>('f');", "native"),
            ("lib/core/network/x_io.dart", "final class A extends Struct {", "native"),
        ):
            with self.subTest(line=line):
                out = depth.summarize([entry(path, patch="@@ -1 +1 @@\n+" + line)])
                self.assertEqual(out["risk_fixed"][risk], [path])
        out = depth.summarize([entry("lib/features/a.dart", patch="@@ -1 +1 @@\n+  builder()();\n+  // bump schemaVersion")])
        self.assertEqual(out["risk_fixed"], {"schema": [], "native": []})

    def test_code_moved_out_of_or_into_the_code_counts(self):
        migration = "lib/core/database/migrations/x.dart"
        out = depth.summarize([dict(entry("test/x.dart", 0, 0, ""), previous_filename=migration)])
        self.assertEqual((out["code_lines"], out["depth"]), (1, "high"))
        self.assertEqual(out["risk_fixed"]["schema"], ["test/x.dart"])
        self.assertEqual(out["no_patch"], [])
        out = depth.summarize([dict(entry("docs/Main.kt", 0, 0, ""), previous_filename="android/Main.kt")])
        self.assertEqual(out["risk_fixed"]["native"], ["docs/Main.kt"])
        out = depth.summarize([dict(entry("lib/b.dart", 0, 0, ""), previous_filename="lib/a.dart")])
        self.assertEqual((out["code_lines"], out["depth"]), (0, "low"))

    def test_malformed_entries_are_skipped(self):
        result = depth.summarize(
            ["oops", {"additions": 3}, {"filename": 7}, entry("lib/a.dart", patch=["x"]), entry("lib/b.dart")]
        )
        self.assertEqual(result["code_files"], 2)

    def test_truncated_is_passed_on(self):
        self.assertTrue(depth.summarize([], truncated=True)["truncated"])


class FilesFromPrTest(unittest.TestCase):
    def test_pages_until_a_short_page(self):
        pages = [[entry("lib/a%d.dart" % i) for i in range(100)], [entry("lib/z.dart")]]
        calls = []

        def fake_run(args):
            calls.append(args)
            return json.dumps(pages[len(calls) - 1])

        files, truncated = depth.files_from_pr("12", "owner/name", run=fake_run)
        self.assertEqual(len(files), 101)
        self.assertFalse(truncated)
        self.assertEqual(calls[1], ["gh", "api", "repos/owner/name/pulls/12/files?per_page=100&page=2"])

    def test_marks_a_list_cut_off_at_the_limit(self):
        full = json.dumps([entry("lib/a.dart")] * 100)
        files, truncated = depth.files_from_pr("12", "o/n", run=lambda args: full)
        self.assertEqual(len(files), 3000)
        self.assertTrue(truncated)

    def test_unexpected_answer_raises(self):
        with self.assertRaises(ValueError):
            depth.files_from_pr("12", "o/n", run=lambda args: json.dumps({"message": "x"}))


class FilesFromGitTest(unittest.TestCase):
    def test_reads_numstat_and_patches(self):
        seen = []

        def fake_run(args):
            seen.append(args)
            if "--numstat" in args:
                return "3\t1\tlib/a.dart\0-\t-\tassets/b.png\0bad\x001\t0\t\0lib/old.dart\0lib/new.dart\x000\t0\t\0"
            return "+patch of %s" % args[-1]

        files = depth.files_from_git("main...HEAD", run=fake_run)
        self.assertEqual([f["filename"] for f in files], ["lib/a.dart", "assets/b.png", "lib/new.dart"])
        self.assertEqual(files[0]["patch"], "+patch of :(top)lib/a.dart")
        self.assertEqual(seen[3][-2:], [":(top)lib/old.dart", ":(top)lib/new.dart"])
        self.assertIn("--find-renames", seen[0])
        self.assertIn("-z", seen[0])

    def test_a_real_repository(self):
        with tempfile.TemporaryDirectory() as repo:
            def git(*args):
                subprocess.run(["git", "-C", repo, *args], check=True, capture_output=True)

            git("init", "-q")
            git("config", "user.email", "test@example.org")
            git("config", "user.name", "test")
            git("config", "commit.gpgsign", "false")
            os.makedirs(os.path.join(repo, "android"))
            with open(os.path.join(repo, "android", "Main.kt"), "w", encoding="utf-8") as fh:
                fh.write("fun a() = 1\n" * 20)
            git("add", ".")
            git("commit", "-q", "-m", "a")
            git("mv", "android/Main.kt", "android/Start.kt")
            with open(os.path.join(repo, "android", "Start.kt"), "a", encoding="utf-8") as fh:
                fh.write("fun b() = 2\n")
            git("add", ".")
            git("commit", "-q", "-m", "b")
            cwd = os.getcwd()
            os.chdir(os.path.join(repo, "android"))
            try:
                files = depth.files_from_git("HEAD~1...HEAD")
            finally:
                os.chdir(cwd)
        self.assertEqual([f["filename"] for f in files], ["android/Start.kt"])
        self.assertEqual(files[0]["previous_filename"], "android/Main.kt")
        summary = depth.summarize(files)
        self.assertEqual(summary["risk_fixed"]["native"], ["android/Start.kt"])
        self.assertEqual(summary["code_lines"], 1)  # as GitHub counts the rename
        self.assertEqual(depth.changed_lines(files[0]["patch"]), ["fun b() = 2"])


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
        with mock.patch.object(depth, "files_from_pr", return_value=([], False)) as fetch:
            with mock.patch("builtins.print"):
                depth.main(["--pr", "7", "--repo", "a/b"])
        fetch.assert_called_once_with("7", "a/b")

    def test_a_failing_command_names_its_error(self):
        error = subprocess.CalledProcessError(1, ["gh", "api", "x"], stderr="HTTP 502")
        with mock.patch.object(depth, "files_from_pr", side_effect=error):
            with self.assertRaises(SystemExit) as raised:
                depth.main(["--pr", "7"])
        self.assertIn("HTTP 502", str(raised.exception.code))

    def test_a_missing_tool_is_named(self):
        error = FileNotFoundError(2, "not found", "gh")
        with mock.patch.object(depth, "files_from_pr", side_effect=error):
            with self.assertRaises(SystemExit) as raised:
                depth.main(["--pr", "7"])
        self.assertIn("gh", str(raised.exception.code))

    def test_git_mode(self):
        with mock.patch.object(depth, "files_from_git", return_value=[entry("lib/a.dart")]) as fetch:
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                depth.main(["--git", "a...b"])
        fetch.assert_called_once_with("a...b")
        self.assertEqual(json.loads(out.getvalue())["depth"], "high")

    def test_unreadable_answer(self):
        with mock.patch.object(depth, "files_from_pr", side_effect=ValueError("bad page")):
            with self.assertRaises(SystemExit) as raised:
                depth.main(["--pr", "7"])
        self.assertIn("bad page", str(raised.exception.code))

    def test_stdin_that_is_not_a_list(self):
        script = os.path.join(_HERE, "review_depth.py")
        done = subprocess.run(
            [sys.executable, "-I", script], input="{}", capture_output=True, text=True, encoding="utf-8"
        )
        self.assertNotEqual(done.returncode, 0)
        self.assertIn("JSON list", done.stderr)

    def test_pr_and_git_together_are_refused(self):
        with mock.patch("sys.stderr"):
            with self.assertRaises(SystemExit):
                depth.main(["--pr", "7", "--git", "a...b"])

    def test_empty_value_is_refused(self):
        with mock.patch("sys.stderr"):
            with self.assertRaises(SystemExit):
                depth.main(["--pr", ""])


if __name__ == "__main__":
    unittest.main()
