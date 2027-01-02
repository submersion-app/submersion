#!/usr/bin/env python3
"""Unit tests for the shape check_workflow_run_guard.py requires of a condition.

The guard has to restrict a job, not just appear in its `if:`. The check does
not evaluate expressions, so it accepts one shape: the event test and the
repository test are plain `&&` terms of every path the condition can take.
"""

import importlib.util
import os
import unittest

_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "check_workflow_run_guard",
    os.path.join(_HERE, "check_workflow_run_guard.py"),
)
guard = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(guard)

EVENT = "github.event.workflow_run.event"
REPOSITORY = "github.event.workflow_run.head_repository.full_name == github.repository"
PUSH = f"{EVENT} == 'push'"
PULL_REQUEST = f"{EVENT} == 'pull_request'"
SUCCEEDED = "github.event.workflow_run.conclusion == 'success'"

_HEAD = """\
name: Deploy
on:
  workflow_run:
    workflows: ["CI/CD"]
    types: [completed]

jobs:
  gate:
    runs-on: ubuntu-latest
    if: >-
"""
_STEPS = """\
    steps:
      - run: echo gate
"""


def _violations(condition):
    """Violations for a workflow whose one job has `condition` as its `if:`."""
    text = _HEAD + f"      {condition}\n" + _STEPS
    return guard.find_violations(text, "x.yml", {})


class AcceptedShapeTest(unittest.TestCase):
    def test_the_guard_as_plain_terms_passes(self):
        for condition in (
            PULL_REQUEST,
            f"{PULL_REQUEST} && {SUCCEEDED}",
            f"{SUCCEEDED} && {PUSH} && {REPOSITORY}",
            f"always() && {PUSH} && {REPOSITORY} && contains(needs.*.result, 'failure')",
        ):
            with self.subTest(condition=condition):
                self.assertEqual(_violations(condition), [])

    def test_redundant_parentheses_and_the_expression_wrapper_are_ignored(self):
        for condition in (
            f"(({PULL_REQUEST}))",
            f"({PUSH}) && ({REPOSITORY})",
            f"${{{{ {PULL_REQUEST} && {SUCCEEDED} }}}}",
        ):
            with self.subTest(condition=condition):
                self.assertEqual(_violations(condition), [])

    def test_a_choice_of_events_is_one_term(self):
        either = f"({PULL_REQUEST} || {PUSH})"
        self.assertEqual(_violations(f"{either} && {REPOSITORY}"), [])
        violations = _violations(f"{either} && {SUCCEEDED}")
        self.assertEqual(len(violations), 1)
        self.assertIn("pull_request and push runs", violations[0])

    def test_each_path_of_an_or_is_judged_on_its_own(self):
        self.assertEqual(
            _violations(f"{PULL_REQUEST} || ({PUSH} && {REPOSITORY})"), []
        )

    def test_a_path_only_another_trigger_takes_needs_no_guard(self):
        guarded = f"({PUSH} && {REPOSITORY})"
        for other in (
            "github.event_name != 'workflow_run'",
            "'workflow_run' != github.event_name",
            "github.event_name == 'workflow_dispatch'",
            "'schedule' == github.event_name",
            "(github.event_name == 'workflow_dispatch' && inputs.force)",
        ):
            with self.subTest(other=other):
                self.assertEqual(_violations(f"{other} || {guarded}"), [])

    def test_operators_inside_a_string_are_not_operators(self):
        condition = f"{PULL_REQUEST} && github.event.workflow_run.name != 'a || (b && ''c'"
        self.assertEqual(_violations(condition), [])


class RefusedShapeTest(unittest.TestCase):
    def _one(self, condition):
        violations = _violations(condition)
        self.assertEqual(len(violations), 1, violations)
        self.assertIn("'gate'", violations[0])
        return violations[0]

    def test_a_path_around_the_guard_is_a_violation(self):
        for condition in (
            f"{PUSH} && {REPOSITORY} || true",
            f"{PULL_REQUEST} || true",
            f"{PULL_REQUEST} || {SUCCEEDED}",
            f"github.event_name == 'workflow_run' || ({PUSH} && {REPOSITORY})",
        ):
            with self.subTest(condition=condition):
                self.assertIn("`&&` term", self._one(condition))

    def test_the_path_that_escapes_is_named(self):
        self.assertIn("`true`", self._one(f"{PUSH} && {REPOSITORY} || true"))

    def test_a_negated_guard_is_a_violation(self):
        for condition in (f"!({PULL_REQUEST})", f"!({PUSH}) && {REPOSITORY}"):
            with self.subTest(condition=condition):
                self.assertIn("`&&` term", self._one(condition))

    def test_an_event_test_beside_another_choice_is_a_violation(self):
        self.assertIn(
            "`&&` term", self._one(f"({PUSH} || {SUCCEEDED}) && {REPOSITORY}")
        )

    def test_a_repository_test_that_is_not_a_plain_term_does_not_count(self):
        for condition in (
            f"{PUSH} && ({REPOSITORY} || {SUCCEEDED})",
            f"{PUSH} && !({REPOSITORY})",
        ):
            with self.subTest(condition=condition):
                message = self._one(condition)
                self.assertIn("push runs", message)
                self.assertIn("`&&` term", message)

    def test_a_condition_that_is_not_an_expression_is_a_violation(self):
        for condition in (
            f"{PULL_REQUEST} && ({SUCCEEDED}",
            f"{PULL_REQUEST}) && {SUCCEEDED}",
            f"{PULL_REQUEST} && github.event.workflow_run.name == 'CI",
        ):
            with self.subTest(condition=condition):
                self.assertIn("cannot read", self._one(condition))


if __name__ == "__main__":
    unittest.main()
