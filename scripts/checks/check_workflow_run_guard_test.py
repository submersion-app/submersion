#!/usr/bin/env python3
"""Unit tests for check_workflow_run_guard.py."""

import contextlib
import importlib.util
import io
import os
import tempfile
import unittest
from unittest import mock

_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "check_workflow_run_guard",
    os.path.join(_HERE, "check_workflow_run_guard.py"),
)
guard = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(guard)

_REPO_ROOT = os.path.join(_HERE, os.pardir, os.pardir)

# A workflow that builds what another workflow validated. Its first job says
# which runs it accepts: a push, to this repository.
PUSH_GUARDED = """\
name: Beta
on:
  workflow_run:
    workflows: ["CI/CD"]
    types: [completed]
    branches: [main]
  workflow_dispatch:

permissions:
  contents: read

jobs:
  precheck:
    name: Compute version and gate
    runs-on: ubuntu-latest
    if: >-
      github.event_name != 'workflow_run' || (
        github.event.workflow_run.conclusion == 'success' &&
        github.event.workflow_run.event == 'push' &&
        github.event.workflow_run.head_repository.full_name == github.repository &&
        github.event.workflow_run.head_branch == 'main')
    steps:
      - run: echo gate
  build:
    name: Build
    needs: precheck
    if: needs.precheck.outputs.proceed == 'true'
    runs-on: ubuntu-latest
    steps:
      - run: echo build
"""

_PUSH_CONDITION = """\
    if: >-
      github.event_name != 'workflow_run' || (
        github.event.workflow_run.conclusion == 'success' &&
        github.event.workflow_run.event == 'push' &&
        github.event.workflow_run.head_repository.full_name == github.repository &&
        github.event.workflow_run.head_branch == 'main')
"""


def _with_condition(replacement):
    """PUSH_GUARDED with precheck's condition swapped for `replacement`."""
    assert _PUSH_CONDITION in PUSH_GUARDED
    return PUSH_GUARDED.replace(_PUSH_CONDITION, replacement)


# The condition beta.yml carried before this guard existed: it checks that
# the triggering run passed, never what kind of run it was.
CONCLUSION_ONLY = _with_condition(
    "    if: github.event_name != 'workflow_run' ||"
    " github.event.workflow_run.conclusion == 'success'\n"
)

NO_CONDITION = _with_condition("")

PUSH_WITHOUT_REPOSITORY = _with_condition(
    "    if: github.event.workflow_run.event == 'push'\n"
)

# A workflow that comments on pull requests accepts pull request runs on
# purpose, forks included, so it has no repository to pin.
PULL_REQUEST_GUARDED = """\
name: PR Artifact Links
on:
  workflow_run:
    workflows: ["CI/CD"]
    types: [completed]

jobs:
  artifact-links:
    name: Post artifact links to PR
    runs-on: ubuntu-latest
    if: >
      github.event.workflow_run.event == 'pull_request' &&
      github.event.workflow_run.conclusion != 'cancelled'
    steps:
      - run: echo links
"""

# Not started by another workflow's run, so nothing here needs the guard,
# although the text mentions workflow_run in a comment and in a script.
NOT_TRIGGERED = """\
name: Alert
# This used to be a workflow_run trigger.
on:
  schedule:
    - cron: "17 13 * * *"
  workflow_dispatch:

jobs:
  alert:
    runs-on: ubuntu-latest
    steps:
      - run: gh api repos/o/r/actions/runs --jq '.workflow_runs[0].id'
"""

# `alert` needs a guarded job, but always() runs it when that job was skipped.
_ALERT_JOB = """\
  alert:
    name: Alert on failure
    needs: [precheck, build]
    if: always() && contains(needs.*.result, 'failure')
    runs-on: ubuntu-latest
    steps:
      - run: echo alert
"""
STATUS_FUNCTION_UNGUARDED = PUSH_GUARDED + _ALERT_JOB

STATUS_FUNCTION_GUARDED = PUSH_GUARDED + _ALERT_JOB.replace(
    "always() &&",
    "always() && github.event.workflow_run.event == 'push' &&"
    " github.event.workflow_run.head_repository.full_name == github.repository &&",
)


class TriggerDetectionTest(unittest.TestCase):
    def test_block_trigger_is_detected(self):
        self.assertTrue(guard.triggered_by_workflow_run(PUSH_GUARDED))

    def test_quoted_on_key_is_detected(self):
        quoted = PUSH_GUARDED.replace("\non:\n", '\n"on":\n')
        self.assertTrue(guard.triggered_by_workflow_run(quoted))

    def test_a_mention_outside_the_on_block_is_not_a_trigger(self):
        self.assertFalse(guard.triggered_by_workflow_run(NOT_TRIGGERED))

    def test_a_commented_out_trigger_is_not_a_trigger(self):
        commented = NOT_TRIGGERED.replace(
            "  workflow_dispatch:\n", "  # workflow_run:\n  workflow_dispatch:\n"
        )
        self.assertFalse(guard.triggered_by_workflow_run(commented))

    def test_a_key_of_that_name_under_another_top_level_key_is_not_a_trigger(self):
        elsewhere = NOT_TRIGGERED.replace(
            "\njobs:\n", "\nenv:\n  workflow_run: nope\n\njobs:\n"
        )
        self.assertFalse(guard.triggered_by_workflow_run(elsewhere))


class ConditionParsingTest(unittest.TestCase):
    def _conditions(self, text):
        return {job: cond for job, _, cond in guard.jobs(text)}

    def test_folded_condition_is_read_whole(self):
        condition = self._conditions(PUSH_GUARDED)["precheck"]
        self.assertIn("github.event.workflow_run.event == 'push'", condition)
        self.assertIn("github.event.workflow_run.head_branch == 'main'", condition)

    def test_inline_condition_is_read(self):
        self.assertEqual(
            self._conditions(PUSH_GUARDED)["build"],
            "needs.precheck.outputs.proceed == 'true'",
        )

    def test_a_job_without_a_condition_has_none(self):
        self.assertIsNone(self._conditions(NO_CONDITION)["precheck"])

    def test_a_step_condition_is_not_the_jobs(self):
        text = NO_CONDITION.replace(
            "      - run: echo gate\n",
            "      - run: echo gate\n"
            "        if: github.event.workflow_run.event == 'push'\n",
        )
        self.assertIsNone(self._conditions(text)["precheck"])

    def test_needs_are_reported(self):
        needs = {job: needed for job, needed, _ in guard.jobs(PUSH_GUARDED)}
        self.assertFalse(needs["precheck"])
        self.assertTrue(needs["build"])

    def test_a_top_level_key_after_jobs_ends_the_jobs(self):
        text = PUSH_GUARDED + "defaults:\n  run:\n    shell: bash\n"
        self.assertEqual([job for job, _, _ in guard.jobs(text)], ["precheck", "build"])

    def test_a_workflow_without_jobs_has_none(self):
        self.assertEqual(list(guard.jobs("name: Empty\non:\n  push:\n")), [])


class FindViolationsTest(unittest.TestCase):
    def test_push_guard_with_repository_passes(self):
        self.assertEqual(guard.find_violations(PUSH_GUARDED, "beta.yml"), [])

    def test_pull_request_guard_needs_no_repository(self):
        self.assertEqual(
            guard.find_violations(PULL_REQUEST_GUARDED, "artifact-links.yml"), []
        )

    def test_a_workflow_not_triggered_by_workflow_run_is_ignored(self):
        self.assertEqual(guard.find_violations(NOT_TRIGGERED, "alert.yml"), [])

    def test_conclusion_alone_does_not_say_which_event(self):
        violations = guard.find_violations(CONCLUSION_ONLY, "beta.yml")
        self.assertEqual(len(violations), 1)
        self.assertIn("beta.yml", violations[0])
        self.assertIn("'precheck'", violations[0])
        self.assertIn("github.event.workflow_run.event", violations[0])

    def test_an_entry_job_without_a_condition_is_flagged(self):
        violations = guard.find_violations(NO_CONDITION, "beta.yml")
        self.assertEqual(len(violations), 1)
        self.assertIn("'precheck'", violations[0])

    def test_accepting_push_runs_requires_the_repository(self):
        violations = guard.find_violations(PUSH_WITHOUT_REPOSITORY, "beta.yml")
        self.assertEqual(len(violations), 1)
        self.assertIn("'precheck'", violations[0])
        self.assertIn("head_repository.full_name == github.repository", violations[0])

    def test_a_negated_event_test_does_not_name_an_accepted_event(self):
        text = _with_condition(
            "    if: github.event.workflow_run.event != 'pull_request'\n"
        )
        violations = guard.find_violations(text, "beta.yml")
        self.assertEqual(len(violations), 1)
        self.assertIn("github.event.workflow_run.event", violations[0])

    def test_a_guard_in_a_trailing_comment_does_not_count(self):
        text = _with_condition(
            "    if: github.event.workflow_run.conclusion == 'success'"
            "  # github.event.workflow_run.event == 'pull_request'\n"
        )
        self.assertEqual(len(guard.find_violations(text, "beta.yml")), 1)

    def test_a_job_that_needs_a_guarded_job_is_covered(self):
        # `build` has no guard of its own and is not flagged in PUSH_GUARDED:
        # a skipped precheck skips it.
        jobs = [job for job, _, _ in guard.jobs(PUSH_GUARDED)]
        self.assertIn("build", jobs)
        self.assertEqual(guard.find_violations(PUSH_GUARDED, "beta.yml"), [])

    def test_a_status_function_job_must_carry_the_guard_itself(self):
        violations = guard.find_violations(STATUS_FUNCTION_UNGUARDED, "other.yml")
        self.assertEqual(len(violations), 1)
        self.assertIn("'alert'", violations[0])
        self.assertIn("always()", violations[0])

    def test_a_guarded_status_function_job_passes(self):
        self.assertEqual(
            guard.find_violations(STATUS_FUNCTION_GUARDED, "other.yml"), []
        )

    def test_failure_and_cancelled_count_as_status_functions(self):
        for function in ("failure()", "cancelled()", "!cancelled()"):
            with self.subTest(function=function):
                text = STATUS_FUNCTION_UNGUARDED.replace("always()", function)
                violations = guard.find_violations(text, "other.yml")
                self.assertEqual(len(violations), 1)
                self.assertIn("'alert'", violations[0])

    def test_an_exempt_job_is_not_flagged(self):
        exempt = {("other.yml", "alert"): "condition is false when needs skip"}
        self.assertEqual(
            guard.find_violations(STATUS_FUNCTION_UNGUARDED, "other.yml", exempt), []
        )

    def test_an_exemption_is_per_workflow(self):
        exempt = {("beta.yml", "alert"): "condition is false when needs skip"}
        violations = guard.find_violations(
            STATUS_FUNCTION_UNGUARDED, "other.yml", exempt
        )
        self.assertEqual(len(violations), 1)


def _write(root, name, text):
    folder = os.path.join(root, ".github", "workflows")
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, name), "w", encoding="utf-8") as fh:
        fh.write(text)


class RepoViolationsTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = tmp.name

    def test_every_workflow_file_is_read(self):
        _write(self.root, "beta.yml", CONCLUSION_ONLY)
        _write(self.root, "links.yaml", PULL_REQUEST_GUARDED)
        _write(self.root, "alert.yml", NOT_TRIGGERED)
        _write(self.root, "notes.txt", CONCLUSION_ONLY)
        violations = guard.repo_violations(self.root, exempt={})
        self.assertEqual(len(violations), 1)
        self.assertIn(os.path.join(".github", "workflows", "beta.yml"), violations[0])

    def test_a_missing_workflow_folder_is_a_violation(self):
        violations = guard.repo_violations(self.root, exempt={})
        self.assertEqual(len(violations), 1)
        self.assertIn("cannot list", violations[0])

    def test_an_exemption_for_a_job_that_is_gone_is_a_violation(self):
        _write(self.root, "beta.yml", PUSH_GUARDED)
        exempt = {("beta.yml", "alert"): "no longer there"}
        violations = guard.repo_violations(self.root, exempt=exempt)
        self.assertEqual(len(violations), 1)
        self.assertIn("EXEMPT_JOBS", violations[0])
        self.assertIn("'alert'", violations[0])

    def test_an_exemption_for_a_workflow_that_is_gone_is_a_violation(self):
        _write(self.root, "beta.yml", PUSH_GUARDED)
        exempt = {("gone.yml", "alert"): "no longer there"}
        violations = guard.repo_violations(self.root, exempt=exempt)
        self.assertEqual(len(violations), 1)
        self.assertIn("gone.yml", violations[0])

    def test_an_exemption_still_in_use_is_not_stale(self):
        _write(self.root, "other.yml", STATUS_FUNCTION_UNGUARDED)
        exempt = {("other.yml", "alert"): "condition is false when needs skip"}
        self.assertEqual(guard.repo_violations(self.root, exempt=exempt), [])

    def test_this_repository_passes(self):
        # The real workflows, with the real exemptions.
        self.assertEqual(guard.repo_violations(_REPO_ROOT), [])


class MainTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = tmp.name
        # main() applies the repository's own exemptions, which name workflows
        # these temporary repositories do not have.
        patcher = mock.patch.object(guard, "EXEMPT_JOBS", {})
        patcher.start()
        self.addCleanup(patcher.stop)

    def _run(self, *argv):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = guard.main(["check_workflow_run_guard.py", *argv])
        return code, out.getvalue()

    def test_a_guarded_repository_passes(self):
        _write(self.root, "links.yml", PULL_REQUEST_GUARDED)
        code, output = self._run(self.root)
        self.assertEqual(code, 0)
        self.assertIn("-> PASS", output)

    def test_an_unguarded_workflow_fails(self):
        _write(self.root, "beta.yml", CONCLUSION_ONLY)
        code, output = self._run(self.root)
        self.assertEqual(code, 1)
        self.assertIn("FAIL", output)
        self.assertIn("'precheck'", output)

    def test_the_default_root_is_the_working_directory(self):
        _write(self.root, "links.yml", PULL_REQUEST_GUARDED)
        previous = os.getcwd()
        self.addCleanup(os.chdir, previous)
        os.chdir(self.root)
        code, _ = self._run()
        self.assertEqual(code, 0)


if __name__ == "__main__":
    unittest.main()
