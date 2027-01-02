#!/usr/bin/env python3
"""Unit tests for check_release_environment.py."""

import contextlib
import io
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_release_environment as guard  # noqa: E402

_ROOT = os.path.dirname(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
)


def workflow(job_body):
    """A one-job workflow whose job, `ship`, has the given body lines."""
    return "on: workflow_dispatch\njobs:\n  ship:\n" + job_body


STEP = """\
    steps:
      - run: ./ship.sh
        env:
          KEY: ${{ secrets.STORE_KEY }}
"""


class ProblemsTest(unittest.TestCase):
    def test_a_release_secret_without_the_environment_is_reported(self):
        self.assertEqual(
            guard.problems(workflow(STEP)),
            ["ship: uses STORE_KEY but does not set `environment: release`"],
        )

    def test_the_mapping_form_passes(self):
        body = "    environment:\n      name: release\n      deployment: false\n"
        self.assertEqual(guard.problems(workflow(body + STEP)), [])

    def test_the_short_form_passes(self):
        self.assertEqual(
            guard.problems(workflow("    environment: release # why\n" + STEP)), []
        )

    def test_another_environment_is_reported(self):
        # GitHub creates an environment it does not know, unprotected and
        # empty, so a typo must not pass.
        body = "    environment:\n      name: relaese\n"
        self.assertEqual(len(guard.problems(workflow(body + STEP))), 1)

    def test_a_step_name_is_not_the_environment_name(self):
        body = "    environment:\n      url: https://example.com\n"
        steps = "    steps:\n      name: release\n      - run: ${{ secrets.A_KEY }}\n"
        self.assertEqual(len(guard.problems(workflow(body + steps))), 1)

    def test_repository_secrets_need_no_environment(self):
        for name in sorted(guard.REPOSITORY_SECRETS):
            body = "    steps:\n      - run: echo ${{ secrets.%s }}\n" % name
            self.assertEqual(guard.problems(workflow(body)), [], name)

    def test_the_index_spelling_counts(self):
        body = "    steps:\n      - run: echo ${{ secrets['STORE_KEY'] }}\n"
        self.assertEqual(len(guard.problems(workflow(body))), 1)

    def test_the_context_counts_in_any_letter_case(self):
        # GitHub reads context and secret names without regard to case.
        for spelling in ("Secrets.STORE_KEY", "SECRETS['store_key']"):
            body = "    steps:\n      - run: echo ${{ %s }}\n" % spelling
            self.assertEqual(
                guard.problems(workflow(body)),
                ["ship: uses STORE_KEY but does not set `environment: release`"],
                spelling,
            )
        body = "    steps:\n      - run: echo ${{ secrets.github_token }}\n"
        self.assertEqual(guard.problems(workflow(body)), [])

    def test_secrets_read_without_a_name_need_the_environment(self):
        for spelling in (
            "toJSON(secrets)",
            "secrets[matrix.key]",
            "secrets[format('{0}_KEY', matrix.store)]",
            "join(secrets.*, ',')",
        ):
            body = "    steps:\n      - run: echo ${{ %s }}\n" % spelling
            self.assertEqual(
                guard.problems(workflow(body)),
                [
                    "ship: uses secrets it does not name but does not set"
                    " `environment: release`"
                ],
                spelling,
            )
            covered = "    environment: release\n" + body
            self.assertEqual(guard.problems(workflow(covered)), [], spelling)

    def test_another_contexts_secrets_property_does_not_count(self):
        body = "    steps:\n      - run: echo ${{ needs.scan.outputs.secrets }}\n"
        self.assertEqual(guard.problems(workflow(body)), [])

    def test_a_commented_out_secret_does_not_count(self):
        body = "    steps:\n      # ${{ secrets.STORE_KEY }}\n      - run: echo\n"
        self.assertEqual(guard.problems(workflow(body)), [])

    def test_a_job_that_calls_a_workflow_is_exempt(self):
        # GitHub rejects `environment` on such a job; the called workflow's
        # own jobs set it.
        body = (
            "    uses: ./.github/workflows/ship.yml\n"
            "    secrets:\n      STORE_KEY: ${{ secrets.STORE_KEY }}\n"
        )
        self.assertEqual(guard.problems(workflow(body)), [])

    def test_a_workflow_level_release_secret_is_reported(self):
        # Workflow-level env reaches every job, named environment or not.
        env = "env:\n  KEY: ${{ secrets.STORE_KEY }}\n"
        message = (
            "workflow level: uses STORE_KEY; bind it in the job that needs it,"
            " which can set `environment: release`"
        )
        covered = workflow("    environment: release\n" + STEP)
        self.assertEqual(guard.problems(env + covered), [message])
        self.assertEqual(guard.problems(covered + env), [message])

    def test_a_workflow_level_repository_secret_passes(self):
        env = "env:\n  # ${{ secrets.STORE_KEY }}\n  T: ${{ secrets.CODECOV_TOKEN }}\n"
        self.assertEqual(
            guard.problems(env + workflow("    environment: release\n" + STEP)), []
        )

    def test_declaring_a_called_workflows_secret_is_not_a_use(self):
        declared = "on:\n  workflow_call:\n    secrets:\n      STORE_KEY:\n"
        jobs = workflow("    environment: release\n" + STEP).partition("\n")[2]
        self.assertEqual(guard.problems(declared + jobs), [])

    def test_names_are_listed_once_and_sorted(self):
        body = (
            "    steps:\n"
            "      - run: ${{ secrets.B_KEY }} ${{ secrets.A_KEY }}\n"
            "      - run: ${{ secrets.B_KEY }}\n"
        )
        self.assertIn("uses A_KEY, B_KEY but", guard.problems(workflow(body))[0])


class LayoutTest(unittest.TestCase):
    """What the parser cannot read is a problem, never a pass."""

    COVERED = workflow("    environment: release\n" + STEP)

    def test_any_indentation_is_read(self):
        def wide(text):
            return "".join(
                " " * (len(line) - len(line.lstrip())) + line
                for line in text.splitlines(keepends=True)
            )

        self.assertEqual(
            guard.problems(wide(workflow(STEP))),
            ["ship: uses STORE_KEY but does not set `environment: release`"],
        )
        mapping = "    environment:\n      name: release\n"
        self.assertEqual(guard.problems(wide(workflow(mapping + STEP))), [])
        caller = "    uses: ./a.yml\n    secrets:\n      K: ${{ secrets.K }}\n"
        self.assertEqual(guard.problems(wide(workflow(caller))), [])

    def test_a_quoted_job_id_is_not_part_of_the_job_above(self):
        self.assertEqual(
            guard.problems(self.COVERED + '  "upload":\n' + STEP),
            ["upload: uses STORE_KEY but does not set `environment: release`"],
        )

    def test_a_job_that_cannot_be_read_is_reported(self):
        for header in ("upload: &upload", "? upload"):
            found = guard.problems(self.COVERED + f"  {header}\n" + STEP)
            self.assertEqual(len(found), 1, header)
            self.assertIn(f"`{header}`", found[0])

    def test_an_unreadable_job_is_fine_where_no_release_secret_is_used(self):
        steps = "    steps:\n      - run: echo ${{ secrets.GITHUB_TOKEN }}\n"
        self.assertEqual(guard.problems(workflow(steps) + "  x: &x\n" + steps), [])

    def test_an_alias_outside_the_environment_is_reported(self):
        # The steps, and the secrets in them, are written in another job.
        anchored = self.COVERED.replace("    steps:", "    steps: &steps")
        self.assertEqual(
            guard.problems(anchored + "  upload:\n    steps: *steps\n"),
            [
                "upload: takes part of itself from a YAML alias, which may use"
                " a release secret, but does not set `environment: release`"
            ],
        )
        self.assertEqual(
            guard.problems(
                anchored + "  upload:\n    environment: release\n    steps: *steps\n"
            ),
            [],
        )


class MainTest(unittest.TestCase):
    def run_main(self, text):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "ship.yml")
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(text)
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = guard.main([path])
            return code, out.getvalue()

    def test_a_problem_fails_and_names_the_file(self):
        code, out = self.run_main(workflow(STEP))
        self.assertEqual(code, 1)
        self.assertIn("ship.yml: ship: uses STORE_KEY", out)

    def test_a_covered_job_passes(self):
        code, _ = self.run_main(workflow("    environment: release\n" + STEP))
        self.assertEqual(code, 0)

    def test_finding_no_release_job_at_all_fails(self):
        # The parser reads fixed indentation. If the workflows were reindented
        # it would see no jobs, which must not read as success.
        code, out = self.run_main(workflow("    steps:\n      - run: echo\n"))
        self.assertEqual(code, 1)
        self.assertIn("no job", out)

    def test_the_workflows_in_this_repository_pass(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = guard.main(guard.workflow_files(_ROOT))
        self.assertEqual(code, 0, out.getvalue())


if __name__ == "__main__":
    unittest.main()
