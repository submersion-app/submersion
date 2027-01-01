#!/usr/bin/env python3
"""Unit tests for post_review.py."""

import contextlib
import importlib.util
import io
import json
import os
import tempfile
import unittest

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

    def test_outside_the_diff_goes_to_the_body(self):
        built = post.build(result([finding(in_diff=False), finding(line="12")]))
        self.assertEqual(built["inline"], [])
        self.assertEqual(len(built["outside"]), 2)
        self.assertIn("Findings outside the changed lines", built["body"])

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
            ),
            with_model=True,
        )
        self.assertEqual(
            built["header"],
            "Automated review · 1 changed file · 1 comment (0 Critical, 1 Medium, 0 Low)"
            " · model: opus-x-y (user-selected) · depth: high (user-selected),"
            " plus xhigh on 2 risk-flagged files",
        )

    def test_header_one_risk_flagged_file(self):
        built = post.build(result([finding()], xhigh_files=["lib/a.dart"]))
        self.assertTrue(built["header"].endswith("plus xhigh on 1 risk-flagged file"))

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
        for bad in ("/srv/checkout-1/lib/a.dart", "C:/checkout/lib/a.dart", "../other/lib/a.dart"):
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
            path = self._write(folder, result([finding()], head="abc1234"))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = post.main([path])
            self.assertEqual(code, 1)
            self.assertFalse(os.path.exists(os.path.join(folder, "12-abc1234.payload.json")))

    def test_bad_only_value_is_a_usage_error(self):
        with tempfile.TemporaryDirectory() as folder:
            path = self._write(folder, result([finding()]))
            with contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit) as raised:
                    post.main([path, "--only", "1,,3"])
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

    def test_nothing_to_post_exits_with_2(self):
        with tempfile.TemporaryDirectory() as folder:
            path = self._write(folder, result([finding("Pre-existing")]))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = post.main([path])
            self.assertEqual(code, 2)


if __name__ == "__main__":
    unittest.main()
