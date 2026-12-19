#!/usr/bin/env python3
"""Unit tests for rerun_failed_ci.py."""

import contextlib
import importlib.util
import io
import json
import os
import re
import subprocess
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
ROOT = os.path.join(_HERE, "..", "..")
WORKFLOW = os.path.join(ROOT, ".github", "workflows", "rerun-failed.yml")
CI = os.path.join(ROOT, ".github", "workflows", "ci.yaml")


def run_(run_id, workflow_id, conclusion, status="completed", attempt=1, name=None,
         event="pull_request"):
    return {
        "id": run_id,
        "workflow_id": workflow_id,
        "event": event,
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
        self.assertTrue(bot.is_command("/Rerun-Failed"))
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

    def test_awaiting_approval_is_its_own_bucket(self):
        plan = bot.plan_reruns([run_(1, 1, "action_required", name="CI/CD")])
        self.assertEqual(plan.rerun, [])
        self.assertEqual([r["id"] for r in plan.awaiting_approval], [1])
        reply = bot.format_reply(plan, {})
        self.assertIn("waiting for a maintainer to approve", reply)
        self.assertNotIn("Nothing to re-run", reply)

    def test_attempt_below_cap_is_rerun(self):
        plan = bot.plan_reruns([run_(1, 1, "failure", attempt=3)])
        self.assertEqual([r["id"] for r in plan.rerun], [1])

    def test_push_run_does_not_hide_pull_request_run(self):
        # Native Plugin Tests runs on push to any branch and on pull_request,
        # so a same-repo PR branch has both on its head commit.
        runs = [run_(100, 1, "failure"), run_(101, 1, "success", event="push")]
        plan = bot.plan_reruns(runs)
        self.assertEqual([r["id"] for r in plan.rerun], [100])

    def test_superseded_failure_is_not_rerun(self):
        plan = bot.plan_reruns([run_(10, 1, "failure"), run_(12, 1, "success")])
        self.assertEqual(plan.rerun, [])


class FormatReplyTest(unittest.TestCase):
    def test_format_reply_lists_every_bucket(self):
        plan = bot.RerunPlan(
            rerun=[run_(1, 1, "failure", name="CI/CD"), run_(2, 2, "failure", name="CodeQL")],
            capped=[run_(3, 3, "failure", attempt=4, name="iOS Runner Tests")],
            in_progress=[run_(4, 4, None, status="in_progress", name="macOS Runner Tests")],
            awaiting_approval=[],
        )
        reply = bot.format_reply(plan, {2: "HTTP 403: This workflow run cannot be rerun"})
        self.assertIn(f"[CI/CD](https://github.com/{REPO}/actions/runs/1)", reply)
        self.assertIn("CodeQL", reply)
        self.assertIn("HTTP 403: This workflow run cannot be rerun", reply)
        self.assertIn("iOS Runner Tests", reply)
        self.assertIn("3 re-runs", reply)
        self.assertIn("macOS Runner Tests", reply)
        self.assertIn("not finished yet", reply)
        # A run whose re-run call failed is not reported as re-run.
        rerun_section = reply.split("Could not re-run")[0]
        self.assertNotIn("CodeQL", rerun_section)

    def test_waiting_run_is_not_called_running(self):
        plan = bot.plan_reruns([run_(1, 1, None, status="waiting", name="Deploy")])
        self.assertEqual([r["id"] for r in plan.in_progress], [1])
        reply = bot.format_reply(plan, {})
        self.assertIn("not finished yet", reply)
        self.assertNotIn("running", reply.replace("re-run", ""))

    def test_format_reply_nothing_failed(self):
        reply = bot.format_reply(bot.RerunPlan([], [], [], []), {})
        self.assertIn("Nothing to re-run", reply)


PR = "42"
COMMENT = "9001"
SHA = "abc123"
PR_PATH = ("api", f"repos/{REPO}/pulls/{PR}")
COMMENT_PATH = ("api", f"repos/{REPO}/issues/comments/{COMMENT}")
RUNS_PATH = (
    "api", "--paginate", "--slurp",
    f"repos/{REPO}/actions/runs?head_sha={SHA}&per_page=100",
)


def permission_path(user):
    return ("api", f"repos/{REPO}/collaborators/{user}/permission")


def rerun_path(run_id):
    return ("api", "-X", "POST", f"repos/{REPO}/actions/runs/{run_id}/rerun-failed-jobs")


REACTION_PATH = ("api", "-X", "POST", f"repos/{REPO}/issues/comments/{COMMENT}/reactions")
REPLY_PATH = ("api", "-X", "POST", f"repos/{REPO}/issues/{PR}/comments")


def pr_json(author="author", state="open"):
    return json.dumps({"user": {"login": author}, "state": state, "head": {"sha": SHA}})


def comment_json(body="/rerun-failed"):
    return json.dumps({"body": body})


def runs_pages(*pages):
    return json.dumps([{"workflow_runs": list(page)} for page in pages])


def error(message):
    return subprocess.CalledProcessError(1, ["gh"], output="", stderr=message)


class FakeGh:
    """Answers gh calls by the longest matching argument prefix."""

    def __init__(self, responses):
        self.responses = dict(responses)
        self.calls = []

    def __call__(self, args):
        self.calls.append(tuple(args))
        matches = [key for key in self.responses if tuple(args[: len(key)]) == key]
        if not matches:
            return ""
        answer = self.responses[max(matches, key=len)]
        if isinstance(answer, Exception):
            raise answer
        return answer

    def called(self, prefix):
        return [call for call in self.calls if call[: len(prefix)] == prefix]

    def reaction(self):
        (call,) = self.called(REACTION_PATH)
        return call[-1]

    def reply(self):
        (call,) = self.called(REPLY_PATH)
        field = call[-1]
        assert field.startswith("body="), field
        return field[len("body="):]


def env(commenter="author"):
    return {
        "REPO": REPO,
        "PR_NUMBER": PR,
        "COMMENT_ID": COMMENT,
        "COMMENTER": commenter,
    }


class MainTest(unittest.TestCase):
    def _gh(self, runs=None, author="author", state="open", body="/rerun-failed", **extra):
        responses = {
            COMMENT_PATH: comment_json(body),
            PR_PATH: pr_json(author, state),
            RUNS_PATH: runs_pages(runs or []),
        }
        responses.update(extra.get("responses", {}))
        return FakeGh(responses)

    def test_non_command_reads_only_the_comment(self):
        # The body is fetched by id rather than passed in an env var, which
        # Linux caps at 128 KiB per string.
        gh = self._gh(body="/rerun-failed please")
        self.assertEqual(bot.main(env(), gh=gh), 0)
        self.assertEqual(gh.calls, [COMMENT_PATH])

    def test_command_is_case_insensitive(self):
        # The workflow's startsWith filter ignores case, so the script must too.
        gh = self._gh(runs=[run_(7, 1, "failure")], body="/Rerun-Failed")
        self.assertEqual(bot.main(env(), gh=gh), 0)
        self.assertEqual(len(gh.called(rerun_path(7))), 1)

    def test_author_reruns_failed_run(self):
        gh = self._gh(runs=[run_(7, 1, "failure", name="CI/CD"), run_(8, 2, "success")])
        self.assertEqual(bot.main(env(), gh=gh), 0)
        self.assertEqual(len(gh.called(rerun_path(7))), 1)
        self.assertEqual(gh.called(rerun_path(8)), [])
        self.assertEqual(gh.called(permission_path("author")), [])
        self.assertEqual(gh.reaction(), "content=rocket")
        self.assertIn("CI/CD", gh.reply())

    def test_triage_member_allowed(self):
        gh = self._gh(
            runs=[run_(7, 1, "failure")],
            responses={permission_path("member"): json.dumps({"role_name": "triage"})},
        )
        self.assertEqual(bot.main(env(commenter="member"), gh=gh), 0)
        self.assertEqual(len(gh.called(rerun_path(7))), 1)

    def test_outsider_refused(self):
        gh = self._gh(
            runs=[run_(7, 1, "failure")],
            responses={permission_path("outsider"): json.dumps({"role_name": "read"})},
        )
        self.assertEqual(bot.main(env(commenter="outsider"), gh=gh), 0)
        self.assertEqual(gh.called(rerun_path(7)), [])
        self.assertEqual(gh.called(RUNS_PATH), [])
        self.assertEqual(gh.reaction(), "content=confused")
        self.assertIn("triage access", gh.reply())

    def test_permission_lookup_404_refuses(self):
        gh = self._gh(
            runs=[run_(7, 1, "failure")],
            responses={permission_path("stranger"): error("gh: Not Found (HTTP 404)")},
        )
        self.assertEqual(bot.main(env(commenter="stranger"), gh=gh), 0)
        self.assertEqual(gh.called(rerun_path(7)), [])
        self.assertEqual(gh.reaction(), "content=confused")

    def test_closed_pr_replies_and_stops(self):
        gh = self._gh(runs=[run_(7, 1, "failure")], state="closed")
        self.assertEqual(bot.main(env(), gh=gh), 0)
        self.assertEqual(gh.called(RUNS_PATH), [])
        self.assertEqual(gh.reaction(), "content=confused")
        self.assertIn("closed", gh.reply())

    def test_nothing_failed(self):
        gh = self._gh(runs=[run_(7, 1, "success")])
        self.assertEqual(bot.main(env(), gh=gh), 0)
        self.assertEqual(gh.called(rerun_path(7)), [])
        self.assertEqual(gh.reaction(), "content=confused")
        self.assertIn("Nothing to re-run", gh.reply())

    def test_one_rerun_failure_does_not_stop_others(self):
        gh = self._gh(
            runs=[run_(7, 1, "cancelled", name="CodeQL"), run_(8, 2, "failure", name="CI/CD")],
            responses={rerun_path(7): error("HTTP 403: This workflow run cannot be rerun")},
        )
        self.assertEqual(bot.main(env(), gh=gh), 0)
        self.assertEqual(len(gh.called(rerun_path(8))), 1)
        self.assertEqual(gh.reaction(), "content=rocket")
        self.assertIn("HTTP 403: This workflow run cannot be rerun", gh.reply())

    def test_rerun_server_errors_reply_then_fail_the_job(self):
        # A 5xx, a rate limit or a bad token is not GitHub refusing that run:
        # the other runs still go ahead and the reply says so, but the job
        # turns red so a broken bot is noticed.
        cases = {
            "server error": "gh: Server Error (HTTP 502)",
            "rate limit": "gh: Too Many Requests (HTTP 429)",
            "secondary rate limit": "gh: You have exceeded a secondary rate limit (HTTP 403)",
            "bad token": "gh: Bad credentials (HTTP 401)",
            "token lacks actions: write": "gh: Resource not accessible by integration (HTTP 403)",
            "no admin rights": "gh: Must have admin rights to Repository. (HTTP 403)",
            "no status": "error connecting to api.github.com",
        }
        for label, message in cases.items():
            with self.subTest(label):
                gh = self._gh(
                    runs=[run_(7, 1, "failure", name="CodeQL"), run_(8, 2, "failure")],
                    responses={rerun_path(7): error(message)},
                )
                with contextlib.redirect_stdout(io.StringIO()):
                    self.assertEqual(bot.main(env(), gh=gh), 1)
                self.assertEqual(len(gh.called(rerun_path(8))), 1)
                self.assertIn("CodeQL", gh.reply())

    def test_every_rerun_refused_reacts_confused(self):
        gh = self._gh(
            runs=[run_(7, 1, "cancelled")],
            responses={rerun_path(7): error("HTTP 403: nope")},
        )
        self.assertEqual(bot.main(env(), gh=gh), 0)
        self.assertEqual(gh.reaction(), "content=confused")

    def test_reply_posted_before_reaction(self):
        gh = self._gh(runs=[run_(7, 1, "failure")])
        bot.main(env(), gh=gh)
        reply_at = gh.calls.index(gh.called(REPLY_PATH)[0])
        reaction_at = gh.calls.index(gh.called(REACTION_PATH)[0])
        self.assertLess(reply_at, reaction_at)

    def test_reaction_failure_keeps_reply_and_exit_code(self):
        gh = self._gh(
            runs=[run_(7, 1, "failure", name="CI/CD")],
            responses={REACTION_PATH: error("gh: Server Error (HTTP 500)")},
        )
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(bot.main(env(), gh=gh), 0)
        self.assertIn("CI/CD", gh.reply())
        self.assertIn("::warning::", out.getvalue())

    def test_multi_line_error_stays_in_its_bullet(self):
        gh = self._gh(
            runs=[run_(7, 1, "cancelled", name="CodeQL")],
            responses={rerun_path(7): error("gh: This run cannot be rerun (HTTP 403)\nhint: wait\n")},
        )
        bot.main(env(), gh=gh)
        self.assertIn("gh: This run cannot be rerun (HTTP 403) hint: wait", gh.reply())

    def test_permission_lookup_server_error_raises(self):
        gh = self._gh(
            runs=[run_(7, 1, "failure")],
            responses={permission_path("member"): error("gh: Bad Gateway (HTTP 502)")},
        )
        with self.assertRaises(subprocess.CalledProcessError):
            bot.main(env(commenter="member"), gh=gh)
        self.assertEqual(gh.called(REPLY_PATH), [])

    def test_runs_pagination_flattened(self):
        gh = FakeGh({
            COMMENT_PATH: comment_json(),
            PR_PATH: pr_json(),
            RUNS_PATH: runs_pages([run_(7, 1, "failure")], [run_(8, 2, "timed_out")]),
        })
        self.assertEqual(bot.main(env(), gh=gh), 0)
        self.assertEqual(len(gh.called(rerun_path(7))), 1)
        self.assertEqual(len(gh.called(rerun_path(8))), 1)

    def test_unexpected_api_error_raises(self):
        gh = FakeGh({COMMENT_PATH: comment_json(), PR_PATH: error("HTTP 502: Bad Gateway")})
        with self.assertRaises(subprocess.CalledProcessError):
            bot.main(env(), gh=gh)


class WorkflowTest(unittest.TestCase):
    """Pins the rules that keep this workflow from running PR code."""

    def setUp(self):
        with open(WORKFLOW, encoding="utf-8") as fh:
            self.text = fh.read()

    def test_workflow_never_checks_out_pr_code(self):
        self.assertNotIn("ref:", self.text)
        self.assertIn("persist-credentials: false", self.text)
        self.assertIn("sparse-checkout: scripts", self.text)

    def test_workflow_permissions_minimal(self):
        block = self.text.split("permissions:", 1)[1].split("\n\n", 1)[0]
        granted = sorted(
            line.strip()
            for line in block.splitlines()
            if line.strip() and not line.strip().startswith("#")
        )
        # contents: read lets actions/checkout fetch main's scripts/;
        # issues: write backs the reply and reaction, which go through the
        # Issues endpoints (artifact-links.yml grants it for the same reason).
        self.assertEqual(
            granted,
            ["actions: write", "contents: read", "issues: write", "pull-requests: write"],
        )
        self.assertEqual(self.text.count("permissions:"), 1)

    def _run_values(self):
        """Return the text of every run: value, block scalars included, and
        nothing else from the step, so key order inside a step is free."""
        lines = self.text.splitlines()
        values = []
        for index, line in enumerate(lines):
            match = re.match(r"^(\s*)(?:- )?run:\s?(.*)$", line)
            if not match:
                continue
            indent = len(match.group(1))
            body = [match.group(2)]
            for following in lines[index + 1:]:
                if following.strip() and len(following) - len(following.lstrip()) <= indent:
                    break
                body.append(following)
            values.append("\n".join(body))
        return values

    def test_untrusted_fields_only_in_env(self):
        values = self._run_values()
        self.assertTrue(values)
        for value in values:
            self.assertNotIn("github.event", value)

    def test_run_value_check_ignores_key_order(self):
        # An env: block after run: in the same step must not count as shell text.
        self.text = (
            "      - name: x\n"
            "        run: python3 x.py\n"
            "        env:\n"
            "          BODY: ${{ github.event.comment.body }}\n"
        )
        self.assertEqual(self._run_values(), ["python3 x.py"])

    def test_comment_body_not_passed_to_the_job(self):
        # The script reads the body by comment id; an env var holding it can
        # exceed Linux's 128 KiB per-string limit and fail the step.
        self.assertNotIn("COMMENT_BODY", self.text)

    def test_runs_on_pr_comments_only(self):
        self.assertIn("issue_comment:", self.text)
        self.assertIn("github.event.issue.pull_request", self.text)


class CiWiringTest(unittest.TestCase):
    def test_ci_runs_this_test(self):
        with open(CI, encoding="utf-8") as fh:
            text = fh.read()
        self.assertIn("scripts/bots/rerun_failed_ci_test.py", text)
        guards = text.split("guards='", 1)[1].split("'", 1)[0].split(",")
        self.assertIn("scripts/bots/rerun_failed_ci.py", guards)


if __name__ == "__main__":
    unittest.main()
