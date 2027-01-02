#!/usr/bin/env python3
"""Unit tests for post_review.py."""

import contextlib
import importlib.util
import io
import json
import os
import subprocess
import tempfile
import unittest
from unittest import mock

_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "post_review", os.path.join(_HERE, "post_review.py")
)
post = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(post)


def finding(weight="Medium", **extra):
    base = {
        "path": "lib/a.dart",
        "line": 10,
        "severity": "important",
        "weight": weight,
        "raised": None,
        "in_diff": True,
        "already_reported": False,
        "comment": "The list can be empty here.",
        "example": "A diver with no dives opens the screen.",
    }
    base.update(extra)
    return base


def result(findings, **extra):
    base = {
        "pr": 12,
        "head": "abc1234" + "0" * 33,
        "depth": "high",
        "depth_user_selected": False,
        "model": "vendor-opus-x-y",
        "model_user_selected": False,
        "files_changed": 3,
        "xhigh_files": [],
        "xhigh_run": False,
        "status": "ok",
        "findings": findings,
    }
    base.update(extra)
    return base


class CommentBodyTest(unittest.TestCase):
    def test_plain(self):
        self.assertEqual(
            post.comment_body(finding()),
            "**Medium**: The list can be empty here.\n\n"
            "Example: A diver with no dives opens the screen.",
        )

    def test_without_an_example(self):
        for empty in (None, ""):
            self.assertEqual(
                post.comment_body(finding(example=empty)), "**Medium**: The list can be empty here."
            )

    def test_a_code_block_starts_on_its_own_line(self):
        block = "```dart\n@override\nvoid a() {}\n```"
        body = post.comment_body(finding(example=block))
        self.assertTrue(body.endswith("here.\n\nExample:\n\n" + block))
        self.assertTrue(post.comment_body(finding(comment=block)).startswith("**Medium**:\n\n```dart\n@override"))

    def test_raised(self):
        body = post.comment_body(finding(severity="nit", raised="changes a count"))
        self.assertTrue(body.startswith("**Medium** (raised from nit: changes a count): "))


class BuildTest(unittest.TestCase):
    def test_skips_pre_existing_and_already_reported(self):
        built = post.build(
            result(
                [
                    finding("Critical"),
                    finding("Pre-existing"),
                    finding("Low", already_reported=True),
                ]
            )
        )
        self.assertEqual(len(built["selected"]), 1)
        self.assertEqual(built["inline"][0]["side"], "RIGHT")
        note = "Already reported in an earlier comment and still in the code: `lib/a.dart:10` (Low)"
        self.assertTrue(built["body"].endswith("\n\n" + note))
        self.assertTrue(post.as_text(built).endswith(note))
        self.assertIn("1 comment (1 Critical, 0 Medium, 0 Low)", built["header"])

    def test_other_spellings_of_pre_existing(self):
        for severity in ("pre-existing", "Pre existing"):
            self.assertEqual(post.build(result([finding("Medium", severity=severity)]))["selected"], [])
        self.assertEqual(len(post.missing_keys(result([finding(severity="old")]))), 1)

    def test_a_wrong_path_of_a_repeated_point_is_left_out(self):
        built = post.build(result([finding(), finding(path="/srv/x/a.dart", already_reported=True)]))
        self.assertNotIn("/srv", built["body"])
        self.assertIn("without a valid path", built["body"])

    def test_a_raised_pre_existing_bug_is_not_posted(self):
        self.assertEqual(post.build(result([finding("Critical", severity="pre_existing")]))["selected"], [])

    def test_outside_the_diff_goes_to_the_body(self):
        built = post.build(result([finding(in_diff=False), finding(line="12")]))
        self.assertEqual(built["inline"], [])
        self.assertEqual(len(built["outside"]), 2)
        self.assertIn("Findings outside the changed lines", built["body"])
        self.assertIn("here.\n  \n  Example:", built["body"])

    def test_a_finding_without_a_line(self):
        built = post.build(result([finding(line=None)]))
        self.assertIn("- `lib/a.dart`: ", built["body"])
        self.assertIn("`lib/a.dart`\n", post.as_text(built))

    def test_header_marks_an_incomplete_review(self):
        for status in ("partial", "failed", None):
            with self.subTest(status=status):
                built = post.build(result([finding()], status=status))
                self.assertTrue(built["header"].endswith(" · incomplete review"))
        self.assertNotIn("incomplete", post.build(result([finding()]))["header"])

    def test_only_selects_by_number(self):
        built = post.build(
            result([finding("Critical"), finding("Medium"), finding("Low")]), only={1, 3}
        )
        self.assertEqual([f["weight"] for f in built["selected"]], ["Critical", "Low"])

    def test_header_plural_and_model(self):
        built = post.build(result([finding("Critical"), finding("Low")]), with_model=True)
        self.assertEqual(
            built["header"],
            "Automated review · 3 changed files · 2 comments (1 Critical, 0 Medium, 1 Low)"
            " · model: opus-x-y · depth: high",
        )

    def test_header_singular_user_selected_and_xhigh(self):
        built = post.build(
            result(
                [finding()],
                files_changed=1,
                model_user_selected=True,
                depth_user_selected=True,
                xhigh_files=["lib/a.dart", "lib/b.dart"],
                xhigh_run=True,
            ),
            with_model=True,
        )
        self.assertEqual(
            built["header"],
            "Automated review · 1 changed file · 1 comment (0 Critical, 1 Medium, 0 Low)"
            " · model: opus-x-y (user-selected) · depth: high (user-selected),"
            " plus an xhigh run on the whole change (2 risk-flagged files)",
        )

    def test_header_one_risk_flagged_file(self):
        built = post.build(result([finding()], xhigh_files=["lib/a.dart"], xhigh_run=True))
        self.assertTrue(built["header"].endswith("plus an xhigh run on the whole change (1 risk-flagged file)"))

    def test_header_names_no_extra_run_that_did_not_happen(self):
        for extra in ({"xhigh_run": False}, {"xhigh_run": None}):
            with self.subTest(extra=extra):
                built = post.build(result([finding()], depth="xhigh", xhigh_files=["lib/a.dart"], **extra))
                self.assertTrue(built["header"].endswith("depth: xhigh"))

    def test_the_real_diff_decides_what_is_inline(self):
        lines = {"lib/a.dart": {10, 11}}
        built = post.build(
            result([finding(), finding(line=90), finding(path="lib/b.dart"), finding(line=11, in_diff=False)]),
            diff_lines=lines,
        )
        self.assertEqual([c["line"] for c in built["inline"]], [10, 11])
        self.assertEqual(len(built["outside"]), 2)
        self.assertEqual(len(built["selected"]), 4)

    def test_header_leaves_the_model_out_by_default(self):
        built = post.build(result([finding()]))
        self.assertNotIn("model", built["header"])
        self.assertIn(") · depth: high", built["header"])

    def test_header_says_when_the_model_is_not_the_default(self):
        built = post.build(result([finding()], model_user_selected=True))
        self.assertIn(") · non-default model · depth: high", built["header"])
        self.assertNotIn("opus", built["header"])

    def test_nothing_to_post(self):
        self.assertEqual(post.build(result([finding("Pre-existing")]))["selected"], [])

    def test_findings_must_be_a_list(self):
        with self.assertRaises(ValueError):
            post.build(result(None))


class DiffLinesTest(unittest.TestCase):
    def test_added_and_context_lines_of_every_hunk(self):
        patch = (
            "@@ -1,3 +1,3 @@ class A\n one\n-old\n+new\n three\n"
            "@@ -20 +20,2 @@\n-x\n+y\n+z\n\\ No newline at end of file"
        )
        self.assertEqual(post.right_lines(patch), {1, 2, 3, 20, 21})

    def test_a_form_feed_or_line_separator_is_no_line_break(self):
        patch = "@@ -1,0 +1,3 @@\n+\f\n+a\u2028 b\n+c\n"
        self.assertEqual(post.right_lines(patch), {1, 2, 3})

    def test_removed_file_and_missing_patch(self):
        self.assertEqual(post.right_lines("@@ -1,2 +0,0 @@\n-a\n-b"), set())
        self.assertEqual(post.right_lines(None), set())

    def test_lines_by_path_skip_odd_entries(self):
        files = [{"filename": "a", "patch": "@@ -0,0 +1 @@\n+x"}, {"filename": "b"}, "odd"]
        self.assertEqual(post.diff_lines_of(files), {"a": {1}, "b": set()})


class HelpersTest(unittest.TestCase):
    def test_model_name_drops_the_vendor_prefix(self):
        self.assertEqual(post.model_name("vendor-sonnet-x-y"), "sonnet-x-y")
        self.assertEqual(post.model_name("opus"), "opus")
        self.assertEqual(post.model_name("my-model"), "my-model")

    def test_weight_spelling(self):
        self.assertEqual(post.weight_of({"weight": " medium"}), "Medium")
        self.assertEqual(post.weight_of({"weight": "PRE-EXISTING"}), "Pre-existing")
        self.assertIsNone(post.weight_of({"weight": "urgent"}))
        self.assertIsNone(post.weight_of({}))

    def test_lower_case_weight_is_posted(self):
        built = post.build(result([finding("critical")]))
        self.assertEqual(len(built["selected"]), 1)
        self.assertTrue(built["inline"][0]["body"].startswith("**Critical**"))


class ProblemsTest(unittest.TestCase):
    def test_tool_names_joined_to_other_words(self):
        tool, vendor = "Cla" + "ude", "Anth" + "ropic"  # the repository never names them
        for text in (tool, tool + "Code", tool + "_Code", "My" + tool, tool + "'s", "x_" + vendor + "_y", vendor + "AI"):
            with self.subTest(text=text):
                self.assertTrue(post.problems(["found by " + text]))
        self.assertEqual(post.problems(["a philanthropic dive club"]), [])

    def test_home_folders_without_a_drive_and_network_paths(self):
        for text in (
            "see \\\\wsl$\\Ubuntu\\home\\someone\\repo",
            "see \\\\nas\\share\\repo",
            "see \\Users\\someone\\repo",
            "**/home/someone/x**",
            "cmd >/Users/someone/out.txt",
            "cmd >/c/Users/someone/out.txt",
            "**/c/Users/someone/x**",
            "{root}/mnt/c/Users/someone",
            "cmd >/tmp/work-someone/x",
            "(a)/tmp/work-someone/x",
            "<b>x</b>/srv/checkouts/repo",
            "see <code>/tmp/work-someone/x</code>",
            "file:///tmp/work-someone/x",
            "PATH=/usr/bin:/tmp/work-someone/bin",
            "see /cygdrive/c/Users/someone/repo",
            "file:///c%3A/Users/someone/x",
            "see %2Fhome%2Fsomeone",
            "see /export/home/someone/repo and /usr/home/someone",
            "see %2Ftmp%2Fwork%2Fx",
            "see C:\\w\\someone and no more",
            "see D:\\b/someone",
            "see D:\\b\\x\\client-checkout",
            post.defuse_mentions("ask jane.doe-@example.org"),
            "see D:\\dev\\x and C:\\d-drive\\x",
            "<b>/home/someone/x</b>",
            "{root}/home/someone/x",
            "file://<host>/home/someone/x",
            "see \\\\home\\\\someone",
        ):
            with self.subTest(text=text):
                self.assertTrue(post.problems([text]))
        for text in ("lib\\features\\home\\home_page.dart", "the pattern `\\\\d+\\\\s`"):
            with self.subTest(text=text):
                self.assertEqual(post.problems([text]), [])

    def test_flags_tool_names_paths_mails_and_mentions(self):
        for text in (
            "co-authored-by: x",
            "see C:\\Users\\someone\\x",
            "see /Users/someone/x",
            "see /home/someone/x",
            "mail a.b@example.org",
            "mail a.b@Example.ORG",
            "see c:/users/someone/x",
            "see C:/work/project-x/lib/a.dart",
            "see D:\\dev\\project\\repo",
            "see /srv/checkouts/repo/lib",
            "the default is /Users/someone",
            "the default is /home/someone.",
            "set HOME=/home/someone",
            "open file:///home/someone/x/y",
            "PATH=/usr/bin:/Users/someone",
            "log in /home/runner-up/x",
            "see /c/work/repo/lib",
            "see /mnt/c/Users/someone",
            "see /Volumes/Disk/repo",
            "see /media/someone/disk/repo/lib",
            "see /run/media/someone/disk",
            "see /var/folders/ab/cd",
            "see /tmp/work-someone/x.diff",
            "see /data/checkouts/repo",
            "see https://docs." + "cla" + "ude.com/x",
            "see https://code." + "cla" + "ude.com/docs",
            "see www." + "cla" + "ude.ai",
        ):
            with self.subTest(text=text):
                self.assertTrue(post.problems([text]))

    def test_code_span_mentions_are_fine(self):
        self.assertEqual(post.problems(["use `@override` here"]), [])

    def test_mentions_are_defused(self):
        self.assertEqual(
            post.defuse_mentions("add @override, ask @someone; keep `@x` and a.b@example.org"),
            "add `@override`, ask `@someone`; keep `@x` and a.b@example.org",
        )

    def test_a_login_that_starts_with_a_digit_is_defused(self):
        self.assertEqual(post.defuse_mentions("ask @3rdparty about @2x and @1.5x"), "ask `@3rdparty` about @2x and @1.5x")

    def test_a_mention_after_a_diff_sign_is_defused(self):
        self.assertEqual(post.defuse_mentions("+@override -@someone .@x"), "+`@override` -`@someone` .`@x`")

    def test_a_mention_in_italics_is_defused(self):
        self.assertEqual(post.defuse_mentions("_@octocat_ and a_@x.org"), "_`@octocat_` and a_@x.org")

    def test_a_stray_backtick_protects_no_later_paragraph(self):
        self.assertEqual(
            post.defuse_mentions("a stray ` here\n\nask @someone, then `code`"),
            "a stray ` here\n\nask `@someone`, then `code`",
        )
        self.assertEqual(post.defuse_mentions("one ` and ``two`` @someone"), "one ` and ``two`` `@someone`")

    def test_a_stray_backtick_ends_with_its_block(self):
        for start in ("- ", "* ", "2. ", "> ", "## "):
            with self.subTest(start=start):
                text = "- stray ` one\n" + start + "ask %s about ` two"
                self.assertEqual(post.defuse_mentions(text % "@someone"), text % "`@someone`")
        self.assertEqual(post.defuse_mentions("`a\n@b` c"), "`a\n@b` c")

    def test_a_fenced_block_stays_as_it_is(self):
        text = "see\n\n```dart\n@override\n\n@JsonKey()\n```\n\n"
        self.assertEqual(post.defuse_mentions(text + "@someone"), text + "`@someone`")

    def test_mentions_before_a_dot_and_inside_code_spans(self):
        self.assertEqual(
            post.defuse_mentions("add @override.Fix it, uses @JsonKey.name"),
            "add `@override`.Fix it, uses `@JsonKey`.name",
        )
        self.assertEqual(
            post.defuse_mentions("see `use @override here` and ``a @b``"),
            "see `use @override here` and ``a @b``",
        )

    def test_comment_body_defuses_annotations(self):
        body = post.comment_body(finding(comment="The @JsonKey name differs."))
        self.assertIn("`@JsonKey`", body)
        self.assertEqual(post.problems([body]), [])

    def test_raised_without_severity(self):
        body = post.comment_body(finding(severity=None, raised="changes a count"))
        self.assertIn("raised from unknown", body)

    def test_the_instruction_file_and_build_output_are_fine(self):
        self.assertEqual(post.problems(["as CLAUDE.md asks, see /home/ dirs", "generated by build_runner"]), [])

    def test_repository_names_and_api_paths_are_fine(self):
        for text in (
            "`.claude/skills/submersion-review/SKILL.md:12`",
            "reads $CLAUDE_CONFIG_DIR first",
            "calls repos/o/n/users/x via the API",
            "CI writes to /home/runner/work",
            "CI's home is /home/runner.",
            "HOME=/home/runner",
            "lib/features/home/presentation/home_page.dart",
            "see https://example.org/home/page",
            "`/settings/diver-profile/new` opens without a diver",
            "/dives/123/edit/photos loses the draft",
            "a literal /tmp fails on Windows",
            "`lib/features/<feature>/data/models` has no test",
            "`${dir}/tmp/x` and `packages/*/data/y` and `lib/{a,b}/data/z`",
            "every `**/data/repositories` folder and `<feature>/data/models`",
            "the folder (<feature>/data/models) has no test",
            "see https://example.org/data/x and http://localhost:8080/data/x",
            "writes to /home/<user>/.config and /Users/${USER}/Documents",
            "the remote git@github.com:owner/repo.git",
            "the pattern `x:\\d+` or `[a-z]:\\s*`",
            "the pattern `^\\d?\\d:\\d\\d$` or `\\w:\\s\\w+`",
            "icon@2x.png and icon@3x.png and icon@1.5x.png are missing",
            "the `.claude` folder and ~/.claude/settings.json",
        ):
            with self.subTest(text=text):
                self.assertEqual(post.problems([text]), [])


class MainTest(unittest.TestCase):
    def _write(self, folder, data):
        path = os.path.join(folder, "12-abc1234.json")
        with open(path, "w", encoding="utf-8") as fh:
            json.dump(data, fh)
        return path

    def test_writes_the_payload(self):
        with tempfile.TemporaryDirectory() as folder:
            path = self._write(folder, result([finding()]))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = post.main([path])
            self.assertEqual(code, 0)
            with open(os.path.join(folder, "12-abc1234.payload.json"), encoding="utf-8") as fh:
                payload = json.load(fh)
            self.assertEqual(payload["commit_id"], "abc1234" + "0" * 33)
            self.assertEqual(payload["event"], "COMMENT")
            self.assertEqual(len(payload["comments"]), 1)

    def test_problem_fails_but_still_writes(self):
        with tempfile.TemporaryDirectory() as folder:
            path = self._write(folder, result([finding(comment="see /Users/someone/x")]))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = post.main([path])
            self.assertEqual(code, 1)
            self.assertIn("PROBLEM", out.getvalue())

    def test_header_is_checked_too(self):
        with tempfile.TemporaryDirectory() as folder:
            vendor = "anth" + "ropic"  # built at runtime, the repository never names it
            path = self._write(folder, result([finding()], model=vendor + "-x"))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = post.main([path, "--with-model"])
            self.assertEqual(code, 1)

    def test_incomplete_result_file_is_a_problem(self):
        with tempfile.TemporaryDirectory() as folder:
            broken = result([finding()])
            del broken["findings"][0]["example"]
            path = self._write(folder, broken)
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = post.main([path])
            self.assertEqual(code, 1)
            self.assertIn("finding 1: example", out.getvalue())

    def test_an_empty_comment_is_a_problem(self):
        for comment in (None, "", " ", ["x"]):
            with self.subTest(comment=comment):
                self.assertEqual(post.missing_keys(result([finding(comment=comment)])), ["finding 1: no comment"])

    def test_a_line_must_be_a_whole_number(self):
        for value in ("10", 10.0, True):
            with self.subTest(value=value):
                self.assertEqual(len(post.missing_keys(result([finding(line=value)]))), 1)
        self.assertEqual(post.missing_keys(result([finding(line=None)])), [])

    def test_a_path_problem_names_the_number_in_the_file(self):
        self.assertIn("finding 3:", post.relative_path_problems([finding(path="/a.dart", number=3)])[0])

    def test_tilde_blocks_and_links_stay(self):
        for text in ("~~~dart\n@override\n~~~", "see https://medium.com/@someone/x now"):
            with self.subTest(text=text):
                self.assertEqual(post.defuse_mentions(text), text)

    def test_already_reported_must_be_true_or_false(self):
        for value in ("false", "true", "no", []):
            with self.subTest(value=value):
                self.assertEqual(len(post.missing_keys(result([finding(already_reported=value)]))), 1)
        self.assertEqual(post.missing_keys(result([finding(already_reported=None)])), [])

    def test_a_byte_order_mark_is_fine(self):
        with tempfile.TemporaryDirectory() as folder:
            path = self._write(folder, result([finding()]))
            with open(path, encoding="utf-8") as fh:
                text = fh.read()
            with open(path, "w", encoding="utf-8-sig") as fh:
                fh.write(text)
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(post.main([path]), 0)

    def test_an_unknown_weight_is_a_problem(self):
        for weight in ("Kritisch", "P1", "", None):
            with self.subTest(weight=weight):
                with tempfile.TemporaryDirectory() as folder:
                    path = self._write(folder, result([finding("Low"), finding(weight)]))
                    out = io.StringIO()
                    with contextlib.redirect_stdout(out):
                        code = post.main([path])
                    self.assertEqual(code, 1)
                    self.assertIn("finding 2: unknown weight", out.getvalue())

    def _main_with_repo(self, files, reads=1):
        with tempfile.TemporaryDirectory() as folder:
            path = self._write(folder, result([finding(), finding(line=90)]))
            out = io.StringIO()
            with mock.patch.object(post, "files_from_pr", side_effect=files) as read:
                with mock.patch.object(post.time, "sleep"), contextlib.redirect_stdout(out):
                    code = post.main([path, "--repo", "o/n"])
            self.assertEqual(read.call_args_list, [mock.call(12, "o/n")] * reads)
            payload = os.path.join(folder, "12-abc1234.payload.json")
            if not os.path.exists(payload):
                return code, None, out.getvalue()
            with open(payload, encoding="utf-8") as fh:
                return code, json.load(fh), out.getvalue()

    def test_repo_checks_the_lines_against_the_pr(self):
        files = [{"filename": "lib/a.dart", "patch": "@@ -9,0 +10 @@\n+x"}]
        code, payload, _ = self._main_with_repo([(files, False)])
        self.assertEqual(code, 0)
        self.assertEqual([c["line"] for c in payload["comments"]], [10])
        self.assertIn("`lib/a.dart:90`", payload["body"])

    def test_other_spellings_of_a_path_keep_their_inline_comment(self):
        files = [{"filename": "lib/a.dart", "patch": "@@ -9,0 +10 @@\n+x"}]
        for spelling in ("lib\\a.dart", "./lib/a.dart", ".\\lib\\a.dart"):
            with self.subTest(path=spelling):
                with mock.patch.object(post, "files_from_pr", return_value=(files, False)):
                    with tempfile.TemporaryDirectory() as folder:
                        path = self._write(folder, result([finding(path=spelling), finding(path="lib/c.dart")]))
                        out = io.StringIO()
                        with contextlib.redirect_stdout(out):
                            self.assertEqual(post.main([path, "--repo", "o/n"]), 0)
                        with open(os.path.join(folder, "12-abc1234.payload.json"), encoding="utf-8") as fh:
                            comments = json.load(fh)["comments"]
                self.assertEqual([c["path"] for c in comments], ["lib/a.dart"])
                self.assertIn("not a file of this PR: lib/c.dart", out.getvalue())
                self.assertNotIn("not a file of this PR: lib/a.dart", out.getvalue())

    def test_paths_of_mixed_types_are_named_as_a_problem(self):
        with mock.patch.object(post, "files_from_pr", return_value=([], False)):
            with tempfile.TemporaryDirectory() as folder:
                path = self._write(folder, result([finding(path=None), finding(path="lib/c.dart")]))
                out = io.StringIO()
                with contextlib.redirect_stdout(out):
                    self.assertEqual(post.main([path, "--repo", "o/n"]), 1)
        self.assertIn("finding 1: path is not repository-relative", out.getvalue())

    def test_a_result_without_a_pr_number(self):
        with tempfile.TemporaryDirectory() as folder:
            path = self._write(folder, result([finding()], pr=None))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(post.main([path, "--repo", "o/n"]), 1)
            self.assertIn("incomplete: pr", out.getvalue())

    def test_a_short_github_error_is_retried(self):
        files = [{"filename": "lib/a.dart", "patch": "@@ -9,0 +10 @@\n+x"}]
        error = subprocess.CalledProcessError(1, ["gh"], stderr="HTTP 502")
        code, payload, _ = self._main_with_repo([error, (files, False)], reads=2)
        self.assertEqual(code, 0)
        self.assertEqual(len(payload["comments"]), 1)

    def test_a_repeated_point_stays_named_in_a_group(self):
        built = post.build(result([finding(), finding(already_reported=True)]), only={1})
        self.assertIn("Already reported", built["body"])

    def test_a_text_too_long_for_github_is_a_problem(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "r.json")
            with open(path, "w", encoding="utf-8") as fh:
                json.dump(result([finding(comment="x" * 40000), finding(comment="y" * 40000)]), fh)
            for extra, code in ((["--as-text"], 1), (["--as-text", "--only", "1"], 0)):
                with self.subTest(extra=extra), contextlib.redirect_stdout(io.StringIO()) as out:
                    self.assertEqual(post.main([path] + extra), code)
                self.assertEqual("split the findings" in out.getvalue(), code == 1)

    def test_an_incomplete_file_list_builds_no_payload(self):
        code, payload, out = self._main_with_repo([([{"filename": "lib/a.dart"}], True)])
        self.assertEqual((code, payload), (3, None))
        self.assertIn("incomplete", out)

    def test_an_unreadable_pr_diff_builds_no_payload(self):
        error = subprocess.CalledProcessError(1, ["gh"], stderr="HTTP 502: bad gateway")
        for errors in ([error, error], [FileNotFoundError("gh")] * 2):
            with self.subTest(errors=errors):
                code, payload, out = self._main_with_repo(errors, reads=2)
                self.assertEqual(code, 3)
                self.assertIsNone(payload)
                self.assertIn("PR diff not readable", out)
        self.assertIn("gh", out)

    def test_a_finding_that_is_not_an_object(self):
        self.assertEqual(post.missing_keys(result(["text"])), ["finding 1 is not an object"])

    def test_findings_null_is_a_problem(self):
        with tempfile.TemporaryDirectory() as folder:
            path = self._write(folder, result(None))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = post.main([path])
            self.assertEqual(code, 1)
            self.assertIn("findings is not a list", out.getvalue())

    def test_absolute_paths_are_refused(self):
        for bad in (
            "/srv/checkout-1/lib/a.dart",
            "C:/checkout/lib/a.dart",
            "../other/lib/a.dart",
            "lib\\..\\secret.dart",
            "\\srv\\a.dart",
            "lib//a.dart",
            "",
            " ",
            ".",
            None,
            7,
        ):
            with self.subTest(path=bad):
                with tempfile.TemporaryDirectory() as folder:
                    path = self._write(folder, result([finding(path=bad)]))
                    out = io.StringIO()
                    with contextlib.redirect_stdout(out):
                        code = post.main([path])
                    self.assertEqual(code, 1)
                    self.assertIn("not repository-relative", out.getvalue())

    def test_unreadable_result_file_is_a_problem(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "x.json")
            with open(path, "w", encoding="utf-8") as fh:
                fh.write("{")
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(post.main([path]), 1)

    def test_short_head_is_refused(self):
        with tempfile.TemporaryDirectory() as folder:
            out = io.StringIO()
            for head in ("abc1234", "a" * 40 + "\n"):
                path = self._write(folder, result([finding()], head=head))
                with contextlib.redirect_stdout(out):
                    self.assertEqual(post.main([path]), 1)
            self.assertFalse(os.path.exists(os.path.join(folder, "12-abc1234.payload.json")))

    def test_bad_only_value_is_a_usage_error(self):
        with tempfile.TemporaryDirectory() as folder:
            path = self._write(folder, result([finding()]))
            with contextlib.redirect_stderr(io.StringIO()):
                for only in ("1,,3", "", "1,33", "0"):
                    with self.subTest(only=only), self.assertRaises(SystemExit) as raised:
                        post.main([path, "--only", only])
                    self.assertEqual(raised.exception.code, 2)

    def test_as_text_with_a_problem_prints_no_text(self):
        with tempfile.TemporaryDirectory() as folder:
            path = self._write(folder, result([finding(comment="see /Users/someone/x")]))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = post.main([path, "--as-text"])
            self.assertEqual(code, 1)
            self.assertNotIn("Automated review", out.getvalue())

    def test_as_text_prints_one_comment(self):
        with tempfile.TemporaryDirectory() as folder:
            path = self._write(folder, result([finding("Critical"), finding("Low")]))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = post.main([path, "--as-text"])
            self.assertEqual(code, 0)
            text = out.getvalue()
            self.assertEqual(text.count("\n---\n"), 2)
            self.assertIn("`lib/a.dart:10`", text)
            self.assertNotIn("model:", text)
            self.assertFalse(os.path.exists(os.path.join(folder, "12-abc1234.payload.json")))

    def test_nothing_to_post_has_its_own_exit_code(self):
        with tempfile.TemporaryDirectory() as folder:
            path = self._write(folder, result([finding("Pre-existing"), finding(already_reported=True)]))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = post.main([path])
            self.assertIn("still in the code: `lib/a.dart:10`", out.getvalue())
            self.assertEqual(code, 4)  # 2 is argparse's usage error


if __name__ == "__main__":
    unittest.main()
