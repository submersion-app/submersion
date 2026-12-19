#!/usr/bin/env python3
"""Unit tests for rerun_failed_ci.py."""

import importlib.util
import os
import unittest

_HERE = os.path.dirname(os.path.abspath(__file__))


def _load(name):
    spec = importlib.util.spec_from_file_location(
        name, os.path.join(_HERE, f"{name}.py")
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


bot = _load("rerun_failed_ci")

REPO = "submersion-app/submersion"


def run_(run_id, workflow_id, conclusion, status="completed", attempt=1, name=None):
    return {
        "id": run_id,
        "workflow_id": workflow_id,
        "name": name or f"Workflow {workflow_id}",
        "status": status,
        "conclusion": conclusion,
        "run_attempt": attempt,
        "html_url": f"https://github.com/{REPO}/actions/runs/{run_id}",
    }


class IsCommandTest(unittest.TestCase):
    def test_is_command_exact_first_line(self):
        self.assertTrue(bot.is_command("/rerun-failed"))
        self.assertTrue(bot.is_command("  /rerun-failed  \nthanks"))
        self.assertTrue(bot.is_command("/rerun-failed\r\n"))
        self.assertFalse(bot.is_command("/rerun-failed please"))
        self.assertFalse(bot.is_command("hi\n/rerun-failed"))
        self.assertFalse(bot.is_command(""))
        self.assertFalse(bot.is_command(None))


class IsAllowedTest(unittest.TestCase):
    def test_author_is_allowed_without_a_role(self):
        self.assertTrue(bot.is_allowed("author", "author", None))
        self.assertTrue(bot.is_allowed("Author", "author", None))

    def test_triage_or_higher_is_allowed(self):
        for role in ("triage", "write", "maintain", "admin"):
            with self.subTest(role=role):
                self.assertTrue(bot.is_allowed("member", "author", role))

    def test_lower_roles_are_refused(self):
        for role in ("read", "none", None, ""):
            with self.subTest(role=role):
                self.assertFalse(bot.is_allowed("outsider", "author", role))


class LatestPerWorkflowTest(unittest.TestCase):
    def test_latest_per_workflow_drops_superseded(self):
        runs = [run_(10, 1, "cancelled"), run_(12, 1, "failure"), run_(11, 2, "success")]
        latest = bot.latest_per_workflow(runs)
        self.assertEqual(sorted(r["id"] for r in latest), [11, 12])


class PlanRerunsTest(unittest.TestCase):
    def test_plan_reruns_buckets(self):
        runs = [
            run_(1, 1, "failure"),
            run_(2, 2, "timed_out"),
            run_(3, 3, "cancelled"),
            run_(4, 4, "success"),
            run_(5, 5, "skipped"),
            run_(6, 6, "startup_failure"),
            run_(7, 7, None, status="in_progress"),
            run_(8, 8, "failure", attempt=4),
        ]
        plan = bot.plan_reruns(runs)
        self.assertEqual([r["id"] for r in plan.rerun], [1, 2, 3])
        self.assertEqual([r["id"] for r in plan.capped], [8])
        self.assertEqual([r["id"] for r in plan.in_progress], [7])

    def test_attempt_below_cap_is_rerun(self):
        plan = bot.plan_reruns([run_(1, 1, "failure", attempt=3)])
        self.assertEqual([r["id"] for r in plan.rerun], [1])

    def test_superseded_failure_is_not_rerun(self):
        plan = bot.plan_reruns([run_(10, 1, "failure"), run_(12, 1, "success")])
        self.assertEqual(plan.rerun, [])


class FormatReplyTest(unittest.TestCase):
    def test_format_reply_lists_every_bucket(self):
        plan = bot.RerunPlan(
            rerun=[run_(1, 1, "failure", name="CI/CD"), run_(2, 2, "failure", name="CodeQL")],
            capped=[run_(3, 3, "failure", attempt=4, name="iOS Runner Tests")],
            in_progress=[run_(4, 4, None, status="in_progress", name="macOS Runner Tests")],
        )
        reply = bot.format_reply(plan, {2: "HTTP 403: This workflow run cannot be rerun"})
        self.assertIn(f"[CI/CD](https://github.com/{REPO}/actions/runs/1)", reply)
        self.assertIn("CodeQL", reply)
        self.assertIn("HTTP 403: This workflow run cannot be rerun", reply)
        self.assertIn("iOS Runner Tests", reply)
        self.assertIn("3 re-runs", reply)
        self.assertIn("macOS Runner Tests", reply)
        self.assertIn("still running", reply)
        # A run whose re-run call failed is not reported as re-run.
        rerun_section = reply.split("Could not re-run")[0]
        self.assertNotIn("CodeQL", rerun_section)

    def test_format_reply_nothing_failed(self):
        reply = bot.format_reply(bot.RerunPlan([], [], []), {})
        self.assertIn("Nothing to re-run", reply)


if __name__ == "__main__":
    unittest.main()
