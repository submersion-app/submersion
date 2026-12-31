#!/usr/bin/env python3
"""Verify every workflow started by another workflow's run says which runs it accepts.

A workflow with an `on: workflow_run` trigger starts when a run of the workflow
it names completes. It runs from the default branch with this repository's
secrets, whatever started the run it follows: a push here, or a pull request,
which may come from a fork. The trigger's `branches` filter does not tell
those apart, because it matches the head branch of the triggering run by name
alone, and a pull request run carries the name of the branch it came from.

So the workflow has to say what it accepts, in the `if:` of every job that can
start on its own (issue #6360):

* The condition names the triggering event, with
  `github.event.workflow_run.event == '<event>'`.
* A job that accepts anything but pull request runs also pins the repository,
  with `github.event.workflow_run.head_repository.full_name ==
  github.repository`. A job that accepts pull request runs is meant to see
  forks, so it has no repository to pin.

A job that `needs` another is covered by it: when the guarded job is skipped,
so is every job that needs it. The exception is a job whose own condition
calls `always()`, `failure()` or `cancelled()`, which runs even then. Such a
job carries the guard itself or is listed in EXEMPT_JOBS with the reason it is
safe.

This reads conditions as text, so it checks that a workflow states what it
accepts, not that the expression as a whole is right. Pure stdlib, like the
other guards: the job that runs it installs no YAML parser, and the few keys
checked here are matched line by line.

Usage: check_workflow_run_guard.py [repo-root]
"""

import os
import re
import sys

WORKFLOW_DIR = os.path.join(".github", "workflows")

# Jobs that call a status function and deliberately carry no guard, keyed by
# (workflow file name, job id). Keep this as short as possible: every entry is
# a job that can run after a run this workflow did not accept.
#
#   beta.yml alert  Opens or closes the rolling Beta failure issue. It runs
#                   only this repository's script from the default branch, and
#                   its condition is false when every job it needs was
#                   skipped, which is what a refused run looks like.
EXEMPT_JOBS = {
    ("beta.yml", "alert"): "its condition is false when every needed job was skipped",
}

# Every pattern tolerates a trailing `# comment`, valid YAML with no meaning.
_COMMENT = r"\s*(?:#.*)?$"
_ON_KEY = re.compile(r"^(['\"]?)on\1:" + _COMMENT)
_TRIGGER = re.compile(r"^  workflow_run:" + _COMMENT)
_JOBS_KEY = re.compile(r"^jobs:" + _COMMENT)
_JOB_ID = re.compile(r"^  ([A-Za-z0-9_-]+):" + _COMMENT)
# Job-level keys sit at exactly four spaces; a step's `if:` is deeper.
_IF_KEY = re.compile(r"^    if:\s*(.*)$")
_NEEDS_KEY = re.compile(r"^    needs:")

_EVENT_TEST = re.compile(
    r"github\.event\.workflow_run\.event\s*==\s*['\"]([A-Za-z_]+)['\"]"
)
_REPOSITORY_TEST = re.compile(
    r"github\.event\.workflow_run\.head_repository\.full_name\s*==\s*"
    r"github\.repository\b"
)
_STATUS_FUNCTION = re.compile(r"\b(always|failure|cancelled)\s*\(")

EVENT_GUARD = "github.event.workflow_run.event == '<event>'"
REPOSITORY_GUARD = (
    "github.event.workflow_run.head_repository.full_name == github.repository"
)


def _is_top_level_key(line):
    """Return True for a line that starts a top-level key, ending the block above."""
    return bool(line) and not line[0].isspace() and not line.startswith("#")


def triggered_by_workflow_run(text):
    """Return True if the workflow's `on:` block declares a workflow_run trigger."""
    in_on = False
    for line in text.splitlines():
        if _ON_KEY.match(line):
            in_on = True
        elif _is_top_level_key(line):
            in_on = False
        elif in_on and _TRIGGER.match(line):
            return True
    return False


def _strip_comment(value):
    """Drop a trailing comment. ` #` starts one; a bare `#` inside a word does not."""
    cut = value.find(" #")
    return value if cut < 0 else value[:cut]


def _condition(body):
    """Return a job's own `if:` expression as one line, or None if it has none.

    Both spellings are read: the inline `if: expr` and the block scalar
    (`if: >-` with the expression on the lines below).
    """
    for index, line in enumerate(body):
        match = _IF_KEY.match(line)
        if not match:
            continue
        rest = match.group(1)
        if not rest.startswith((">", "|")):
            return _strip_comment(rest).strip()
        parts = []
        for follow in body[index + 1:]:
            if follow.strip() and len(follow) - len(follow.lstrip()) <= 4:
                break
            parts.append(follow.strip())
        return " ".join(part for part in parts if part)
    return None


def jobs(text):
    """Yield (job id, has needs, condition) for each job, in file order."""
    lines = text.splitlines()
    try:
        start = next(i for i, ln in enumerate(lines) if _JOBS_KEY.match(ln)) + 1
    except StopIteration:
        return
    found, current, body = [], None, []
    for line in lines[start:]:
        if _is_top_level_key(line):
            break
        match = _JOB_ID.match(line)
        if match:
            if current is not None:
                found.append((current, body))
            current, body = match.group(1), []
        elif current is not None:
            body.append(line)
    if current is not None:
        found.append((current, body))
    for job_id, job_body in found:
        has_needs = any(_NEEDS_KEY.match(ln) for ln in job_body)
        yield job_id, has_needs, _condition(job_body)


def _job_violation(job_id, has_needs, condition):
    """Return what is wrong with one job's condition, or None if it is fine."""
    status = _STATUS_FUNCTION.search(condition or "")
    if has_needs and not status:
        return None  # Skipped whenever the guarded job it needs is skipped.
    events = _EVENT_TEST.findall(condition or "")
    if not events:
        if status:
            why = (
                f"calls {status.group(1)}(), so it runs even when the jobs it "
                "needs were skipped, and its `if:` does not test"
            )
        else:
            why = "can start on its own and its `if:` does not test"
        return (
            f"job '{job_id}' {why} {EVENT_GUARD}, so it accepts a run started "
            "by any event"
        )
    if any(event != "pull_request" for event in events) and not _REPOSITORY_TEST.search(
        condition
    ):
        return (
            f"job '{job_id}' accepts {' and '.join(sorted(set(events)))} runs "
            f"without testing {REPOSITORY_GUARD}"
        )
    return None


def find_violations(text, name, exempt=None):
    """Return violation strings for one workflow; empty == it says what it accepts."""
    if exempt is None:
        exempt = EXEMPT_JOBS
    if not triggered_by_workflow_run(text):
        return []
    violations = []
    for job_id, has_needs, condition in jobs(text):
        if (os.path.basename(name), job_id) in exempt:
            continue
        violation = _job_violation(job_id, has_needs, condition)
        if violation:
            violations.append(f"{name}: {violation}")
    return violations


def _read(path):
    with open(path, encoding="utf-8", errors="replace") as fh:
        return fh.read()


def repo_violations(root, exempt=None):
    """Return violation strings for every workflow in the repository at `root`."""
    if exempt is None:
        exempt = EXEMPT_JOBS
    try:
        names = sorted(os.listdir(os.path.join(root, WORKFLOW_DIR)))
    except OSError as exc:
        return [f"cannot list {WORKFLOW_DIR}: {exc}"]
    violations, guarded_jobs = [], set()
    for file_name in names:
        if not file_name.endswith((".yml", ".yaml")):
            continue
        text = _read(os.path.join(root, WORKFLOW_DIR, file_name))
        if triggered_by_workflow_run(text):
            guarded_jobs.update((file_name, job_id) for job_id, _, _ in jobs(text))
        violations.extend(
            find_violations(text, os.path.join(WORKFLOW_DIR, file_name), exempt)
        )
    # An exemption nothing uses would quietly cover a job added under that name.
    for file_name, job_id in sorted(exempt):
        if (file_name, job_id) not in guarded_jobs:
            violations.append(
                f"EXEMPT_JOBS lists job '{job_id}' of {file_name}, which is not a "
                "job of a workflow_run workflow any more; remove the entry"
            )
    return violations


def main(argv):
    root = argv[1] if len(argv) > 1 else "."
    print(f"Checking workflow_run guards: {os.path.abspath(root)}")
    violations = repo_violations(root)
    for violation in violations:
        print(f"  FAIL  {violation}")
    if violations:
        print("  -> FAIL: a workflow can start from a run it was not written for")
        return 1
    print("  ok    every workflow_run workflow says which runs it accepts")
    print("  -> PASS")
    return 0


if __name__ == "__main__":  # pragma: no cover
    sys.exit(main(sys.argv))
