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
so is every job that needs it. That is GitHub's default `success()` gate, and
a condition that names a status function itself (`always()`, `failure()`,
`cancelled()` or `success()`, in any letter case) replaces the gate with
whatever the condition says, so `!success()` runs a job after the job it
needs was skipped. Such a job carries the guard itself, or is listed in
EXEMPT_JOBS with the exact condition that makes it safe.

A test that only appears in a condition does not restrict the job: `|| true`
beside it, or a `!` around it, lets every run through. The check does not
evaluate expressions, so it accepts one shape and refuses the rest. A
condition is a choice of paths joined by `||`, each a list of terms joined by
`&&`, and on every path a workflow_run run can take, the event test and the
repository test are terms of their own. A choice of events,
`(event == 'a' || event == 'b')`, counts as one term. A path that tests
`github.event_name` for another trigger is not one a workflow_run run takes.

Pure stdlib, like the other guards: the job that runs it installs no YAML
parser, and the few keys checked here are matched line by line, at whatever
indentation the file uses.
What those lines cannot show is a violation, never a pass: a job header that
is not a plain job id, a workflow_run workflow in which no job was found, an
`on:`, `if:` or `needs:` that comes from a YAML alias or a merge key, and a
condition whose strings or parentheses are not closed.

Usage: check_workflow_run_guard.py [repo-root]
"""

import os
import re
import sys

WORKFLOW_DIR = os.path.join(".github", "workflows")

# Jobs that call a status function and deliberately carry no guard, keyed by
# (workflow file name, job id). The value is the job's whole `if:`. A job is
# exempted for what that condition does, so the exemption holds only while the
# workflow still says exactly that, white space aside: an edit to the
# condition has to be judged again here. Keep this as short as possible: every
# entry is a job that can run after a run this workflow did not accept.
#
#   beta.yml alert  Opens or closes the rolling Beta failure issue. It runs
#                   only this repository's script from the default branch, and
#                   its condition is false when every job it needs was
#                   skipped, which is what a refused run looks like.
EXEMPT_JOBS = {
    ("beta.yml", "alert"): (
        "always() && github.ref == 'refs/heads/main' && ("
        " contains(needs.*.result, 'failure') ||"
        " contains(needs.*.result, 'cancelled') ||"
        " !contains(needs.*.result, 'skipped'))"
    ),
}

# A key may be quoted and may have a space before its colon; both are valid
# YAML. What follows the colon is captured, to be read or refused.
_ON_KEY = re.compile(r"^(['\"]?)on\1\s*:(.*)$")
_JOBS_KEY = re.compile(r"^(['\"]?)jobs\1\s*:(.*)$")
_JOB_ID = re.compile(r"^\s+(['\"]?)([A-Za-z_][A-Za-z0-9_-]*)\1\s*:(.*)$")
_IF_KEY = re.compile(r"^\s+(['\"]?)if\1\s*:(.*)$")
_NEEDS_KEY = re.compile(r"^\s+(['\"]?)needs\1\s*:(.*)$")
_MERGE_KEY = re.compile(r"^\s+(['\"]?)<<\1\s*:")
# The trigger as a key (`workflow_run:`) or as an item of a list of triggers.
_TRIGGER = re.compile(r"^\s+(?:-\s+)?(['\"]?)workflow_run\1\s*(?::.*)?$")
_TRIGGER_WORD = re.compile(r"\bworkflow_run\b")
_ANCHOR = re.compile(r"^&\S+\s*")

# GitHub reads context and function names in any letter case, and compares
# strings without regard to case, so every test here does too. Each test is
# accepted with its operands in either order.
_EVENT = r"github\.event\.workflow_run\.event"
_REPOSITORY = r"github\.event\.workflow_run\.head_repository\.full_name"
_LITERAL = r"'([A-Za-z_]+)'"
_EVENT_TEST = re.compile(
    rf"{_EVENT}\s*==\s*{_LITERAL}|{_LITERAL}\s*==\s*{_EVENT}", re.IGNORECASE
)
_REPOSITORY_TEST = re.compile(
    rf"{_REPOSITORY}\s*==\s*github\.repository\b"
    rf"|\bgithub\.repository\s*==\s*{_REPOSITORY}",
    re.IGNORECASE,
)
_STATUS_FUNCTION = re.compile(
    r"\b(always|failure|cancelled|success)\s*\(", re.IGNORECASE
)

# A test only a run started by another trigger passes, in either order.
_EVENT_NAME = r"github\.event_name"
_OTHER = r"'(?!workflow_run')\w+'"
_OTHER_TRIGGER = re.compile(
    rf"{_EVENT_NAME}\s*!=\s*'workflow_run'|'workflow_run'\s*!=\s*{_EVENT_NAME}"
    rf"|{_EVENT_NAME}\s*==\s*{_OTHER}|{_OTHER}\s*==\s*{_EVENT_NAME}",
    re.IGNORECASE,
)

EVENT_GUARD = "github.event.workflow_run.event == '<event>'"
REPOSITORY_GUARD = (
    "github.event.workflow_run.head_repository.full_name == github.repository"
)

_TRIGGERED, _NOT_TRIGGERED, _UNREADABLE = "triggered", "not triggered", "unreadable"


def _is_top_level_key(line):
    """Return True for a line that starts a top-level key, ending the block above."""
    return bool(line) and not line[0].isspace() and not line.startswith("#")


def _is_blank(line):
    """Return True for a line that carries no YAML: empty, or only a comment."""
    stripped = line.strip()
    return not stripped or stripped.startswith("#")


def _indent(line):
    return len(line) - len(line.lstrip())


def _strip_comment(value):
    """Drop a trailing comment. ` #` starts one; a bare `#` inside a word does not."""
    cut = value.find(" #")
    return value if cut < 0 else value[:cut]


def _top_level_value(lines, key):
    """Return (text after the colon, lines below) for a top-level key, or None."""
    for index, line in enumerate(lines):
        match = key.match(line)
        if not match:
            continue
        below = []
        for follow in lines[index + 1:]:
            if _is_top_level_key(follow):
                break
            below.append(follow)
        return _strip_comment(match.group(2)).strip(), below
    return None


def _trigger(text):
    """Say whether `on:` declares a workflow_run trigger, or cannot be read."""
    value = _top_level_value(text.splitlines(), _ON_KEY)
    if value is None:
        return _NOT_TRIGGERED
    inline, below = value
    children = [_strip_comment(line).rstrip() for line in below if not _is_blank(line)]
    first = inline or (children[0].strip() if children else "")
    if first.startswith("*"):
        return _UNREADABLE  # An alias: the triggers are written somewhere else.
    if inline or first.startswith(("{", "[")):
        # Flow style, or a single trigger. The name anywhere in it counts.
        found = _TRIGGER_WORD.search(" ".join([inline] + children))
        return _TRIGGERED if found else _NOT_TRIGGERED
    state = _NOT_TRIGGERED
    for child in children:
        if _indent(child) != _indent(children[0]):
            continue  # Deeper lines configure a trigger; they do not name one.
        if _TRIGGER.match(child):
            return _TRIGGERED
        if _MERGE_KEY.match(child):
            state = _UNREADABLE  # A merge key can bring the trigger in.
    return state


def triggered_by_workflow_run(text):
    """Return True if the workflow's `on:` declares a workflow_run trigger."""
    return _trigger(text) == _TRIGGERED


def _quoted(text):
    """Return what a quoted scalar holds: the text inside its quotes, unescaped.

    Whatever follows the closing quote, a comment, is left out.
    """
    quote, index, held = text[0], 1, []
    while index < len(text):
        char = text[index]
        if quote == '"' and char == "\\":
            held.append(text[index + 1:index + 2])  # An escaped character.
            index += 2
        elif char != quote:
            held.append(char)
            index += 1
        elif quote == "'" and text[index + 1:index + 2] == "'":
            held.append("'")  # '' is a quote inside a single-quoted scalar.
            index += 2
        else:
            return "".join(held)
    return "".join(held)  # Never closed: everything after the quote.


def _scalar(rest, below):
    """Return (text, is alias) for a key's value.

    `rest` is what follows the colon and `below` the deeper lines under the
    key. Every spelling is read: a plain value on one line or continued over
    several, a quoted one, a block scalar (`>-` with the text on the lines
    below), and a list, which comes back as its text.
    """
    rest = _ANCHOR.sub("", rest.strip())
    if rest[:1] in (">", "|"):
        # A block scalar is all text; a `#` in it is not a comment.
        return " ".join(line.strip() for line in below if line.strip()), False
    parts = [part for part in [rest] + [line.strip() for line in below] if part]
    if not parts:
        return "", False
    if parts[0].startswith("*"):
        return "", True
    if parts[0][0] in "'\"":
        return _quoted(" ".join(parts)), False
    plain = [_strip_comment(part).strip() for part in parts if not part.startswith("#")]
    return " ".join(part for part in plain if part), False


def _parse_jobs(text):
    """Return ([(job id, its lines)], [what could not be read]) for `jobs:`."""
    value = _top_level_value(text.splitlines(), _JOBS_KEY)
    if value is None:
        return [], []
    inline, below = value
    if inline:
        return [], [
            "`jobs:` is not written as a block of jobs, so the check cannot "
            "read a job in it"
        ]
    found, problems, current, body, job_indent = [], [], None, [], None
    for line in below:
        if not _is_blank(line) and job_indent is None:
            job_indent = _indent(line)
        if _is_blank(line) or _indent(line) > job_indent:
            body.append(line)
            continue
        if current is not None:
            found.append((current, body))
        current, body = None, []
        match = _JOB_ID.match(line)
        if (
            match
            and _indent(line) == job_indent
            and not _strip_comment(match.group(3)).strip()
        ):
            current = match.group(2)
        else:
            # Its lines go nowhere, rather than into the job above.
            problems.append(
                f"`{line.strip()}` under `jobs:` is not a job id the check can "
                "read; write the job as a plain `id:` with its keys below"
            )
    if current is not None:
        found.append((current, body))
    return found, problems


def _read_job(body):
    """Return (has needs, condition, what could not be read) for one job's lines."""
    key_lines = [line for line in body if not _is_blank(line)]
    if not key_lines:
        return False, None, None
    key_indent = _indent(key_lines[0])
    has_needs, condition, problem = False, None, None
    for index, line in enumerate(body):
        if _is_blank(line) or _indent(line) != key_indent:
            continue  # A step's `if:` is deeper than the job's own keys.
        if _MERGE_KEY.match(line):
            problem = (
                "uses a YAML merge key (`<<:`), which can bring in an `if:` or "
                "a `needs:` the check cannot see"
            )
            continue
        match = _IF_KEY.match(line) or _NEEDS_KEY.match(line)
        if not match:
            continue
        below = []
        for follow in body[index + 1:]:
            if follow.strip() and _indent(follow) <= key_indent:
                break
            below.append(follow)
        text, is_alias = _scalar(match.group(2), below)
        name = "if" if _IF_KEY.match(line) else "needs"
        if is_alias:
            problem = (
                f"takes its `{name}:` from a YAML alias, which the check "
                "cannot follow"
            )
        elif name == "if":
            condition = text
        else:
            # `needs: []` names no job, so nothing can skip this one.
            has_needs = bool(re.search(r"\w", text))
    return has_needs, condition, problem


def jobs(text):
    """Yield (job id, has needs, condition) for each job, in file order."""
    for job_id, body in _parse_jobs(text)[0]:
        has_needs, condition, _ = _read_job(body)
        yield job_id, has_needs, condition


def _depths(text):
    """Return each character's nesting depth, None inside a string.

    Returns None for the whole text when a string or a parenthesis is not
    closed. An operator at depth 0 is one of the expression's own.
    """
    depths, depth, index = [], 0, 0
    while index < len(text):
        char = text[index]
        if char == "'":
            close = index + 1
            # The string ends at a quote that is not doubled: '' is a quote
            # inside a string.
            while close < len(text) and (
                text[close] != "'" or text[close + 1:close + 2] == "'"
            ):
                close += 2 if text[close] == "'" else 1
            if close >= len(text):
                return None
            depths.extend([None] * (close - index + 1))
            index = close + 1
            continue
        if char in ")]":
            depth -= 1
        if depth < 0:
            return None
        depths.append(depth)
        if char in "([":
            depth += 1
        index += 1
    return depths if depth == 0 else None


def _unwrap(text):
    """Drop parentheses that enclose the whole of `text`."""
    while len(text) >= 2 and text[0] == "(" and text[-1] == ")":
        if any(depth == 0 for depth in _depths(text)[1:-1]):
            break  # `(a) && (b)`: the first one closes before the end.
        text = text[1:-1].strip()
    return text


def _split(text, operator):
    """Split `text` at each `operator` of its own, outside parentheses and strings."""
    parts, start = [], 0
    for index, depth in enumerate(_depths(text)):
        if depth == 0 and text.startswith(operator, index):
            parts.append(text[start:index])
            start = index + len(operator)
    parts.append(text[start:])
    return [_unwrap(part.strip()) for part in parts]


def _expression(condition):
    """Return a condition without the `${{ }}` that may wrap the whole of it."""
    text = (condition or "").strip()
    if text.startswith("${{") and text.endswith("}}"):
        text = text[3:-2].strip()
    return text


def _events(terms):
    """Return the events a path accepts: those its own terms test for."""
    events = set()
    for term in terms:
        # `(event == 'a' || event == 'b')` is one term that accepts both.
        tests = [_EVENT_TEST.fullmatch(choice) for choice in _split(term, "||")]
        if all(tests):
            events.update((test.group(1) or test.group(2)).lower() for test in tests)
    return sorted(events)


def _job_violation(job_id, has_needs, condition):
    """Return what is wrong with one job's condition, or None if it is fine."""
    text = _expression(condition)
    status = _STATUS_FUNCTION.search(text)
    if has_needs and not status:
        return None  # Skipped whenever the guarded job it needs is skipped.
    if _depths(text) is None:
        return (
            f"job '{job_id}' has an `if:` the check cannot read as an "
            "expression: a string or a parenthesis in it is not closed"
        )
    for path in _split(_unwrap(text), "||"):
        terms = _split(path, "&&")
        if any(_OTHER_TRIGGER.fullmatch(term) for term in terms):
            continue  # Only a run started by another trigger takes this path.
        events = _events(terms)
        if not events:
            return _unguarded(job_id, status, text, path)
        pinned = any(_REPOSITORY_TEST.fullmatch(term) for term in terms)
        if any(event != "pull_request" for event in events) and not pinned:
            return (
                f"job '{job_id}' accepts {' and '.join(events)} runs without "
                f"testing {REPOSITORY_GUARD} as a plain `&&` term beside the "
                "event test"
            )
    return None


def _unguarded(job_id, status, text, path):
    """Return the violation for a path a run can take without an event test."""
    if _EVENT_TEST.search(text):
        return (
            f"job '{job_id}' can run when `{path}` is true, and that path "
            f"does not have {EVENT_GUARD} as a plain `&&` term; a test under "
            "`||`, `!` or a function does not restrict the job"
        )
    if status:
        why = (
            f"calls {status.group(1).lower()}(), which replaces GitHub's "
            "default gate, so it can run when the jobs it needs were "
            "skipped, and its `if:` does not test"
        )
    else:
        why = "can start on its own and its `if:` does not test"
    return (
        f"job '{job_id}' {why} {EVENT_GUARD}, so it accepts a run started "
        "by any event"
    )


def _squeeze(text):
    return re.sub(r"\s+", "", text or "")


def _exemption_violation(job_id, condition, recorded):
    """Return why an exemption no longer holds, or None while it does."""
    if _squeeze(condition) == _squeeze(recorded):
        return None
    return (
        f"job '{job_id}' is exempt only with the `if:` that EXEMPT_JOBS "
        "records, and the workflow's has changed; check that the job still "
        "cannot run after a run the workflow refused, then update the entry"
    )


def find_violations(text, name, exempt=None):
    """Return violation strings for one workflow; empty == it says what it accepts."""
    if exempt is None:
        exempt = EXEMPT_JOBS
    state = _trigger(text)
    if state == _NOT_TRIGGERED:
        return []
    if state == _UNREADABLE:
        return [
            f"{name}: `on:` takes its triggers from a YAML alias or a merge "
            "key, so the check cannot tell whether workflow_run is one of "
            "them; write the triggers out"
        ]
    found, problems = _parse_jobs(text)
    violations = [f"{name}: {problem}" for problem in problems]
    if not found and not problems:
        violations.append(
            f"{name}: is started by workflow_run, and the check found no job "
            "in it to read"
        )
    for job_id, body in found:
        has_needs, condition, problem = _read_job(body)
        recorded = exempt.get((os.path.basename(name), job_id))
        if problem:
            violation = f"job '{job_id}' {problem}"
        elif recorded is not None:
            violation = _exemption_violation(job_id, condition, recorded)
        else:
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
