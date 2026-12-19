#!/usr/bin/env python3
"""Re-run a pull request's failed CI jobs when someone comments /rerun-failed.

Runs from .github/workflows/rerun-failed.yml on every new PR comment that
starts with the command. Contributors who work from a fork cannot re-run a
job on their own pull request: GitHub wants write access for that. When one
job failed for an infrastructure reason (a runner that timed out fetching an
action, an iOS test runner that hung before connecting), their only way out
was an empty commit, which re-runs everything for 45 to 60 minutes (#5926).

  who      The pull request's author, or anyone whose collaborator role is
           triage or higher. The comment's author_association is not used:
           COLLABORATOR also covers read-only collaborators.
  what     The newest run of each workflow and trigger on the PR's current
           head commit, when it completed as failed, timed out or cancelled.
           Taking only the newest run means one that a later run superseded
           (cancelled by concurrency) is never picked. GitHub re-runs the
           failed jobs and the jobs that depend on them, so CI Success
           reports again.
  limit    A run already on attempt MAX_ATTEMPT (the first run plus three
           re-runs) is skipped, so a genuinely failing PR is not retried
           forever. GitHub keeps the count; re-runs from the UI count too.
  reply    One reply listing what was re-run, what was skipped and why, then
           a reaction on the comment (best effort).

This script never checks out or executes code from the pull request. It only
calls the GitHub API, so a pull request cannot use it to run code with the
repository's token. The workflow runs main's copy of this file.

A re-run call that GitHub refuses for one run (a 4xx) is reported in the
reply and the other runs still go ahead. A re-run call that fails for any
other reason (a 5xx, a rate limit, a bad token or a missing permission, the
network) is reported the same way, and then the job exits non-zero. Any other failed call raises.
Either way a broken bot shows red rather than looking like a normal reply.

Pure stdlib plus the `gh` CLI, which every GitHub-hosted runner carries.

Usage: rerun_failed_ci.py   (inputs come from the environment, see main)
"""

import json
import os
import re
import subprocess
import sys
from typing import NamedTuple

COMMAND = "/rerun-failed"
ALLOWED_ROLES = frozenset({"triage", "write", "maintain", "admin"})
RERUN_CONCLUSIONS = frozenset({"failure", "timed_out", "cancelled"})
MAX_ATTEMPT = 4
MAX_RERUNS = MAX_ATTEMPT - 1


class RerunPlan(NamedTuple):
    rerun: list
    capped: list
    in_progress: list


def is_command(body):
    """Return whether the comment's first line, trimmed, is the command."""
    if not body:
        return False
    return body.splitlines()[0].strip() == COMMAND


def is_allowed(commenter, pr_author, role_name):
    """Return whether the commenter may re-run this pull request's jobs."""
    if commenter.lower() == pr_author.lower():
        return True
    return role_name in ALLOWED_ROLES


def latest_per_workflow(runs):
    """Return the newest run (highest id) of each workflow and trigger.

    Keyed on the event too: some workflows run on push to any branch as well
    as on pull_request, so a same-repo PR's head commit carries both, and a
    green push run must not hide a failed pull_request run.
    """
    latest = {}
    for run in runs:
        key = (run["workflow_id"], run.get("event"))
        current = latest.get(key)
        if current is None or run["id"] > current["id"]:
            latest[key] = run
    return sorted(latest.values(), key=lambda run: run["id"])


def plan_reruns(runs):
    """Sort the head commit's runs into re-run, capped and not finished.

    Anything not yet completed (queued, waiting on an approval, running) is
    left alone: there is nothing to re-run until it ends.
    """
    rerun, capped, in_progress = [], [], []
    for run in latest_per_workflow(runs):
        if run["status"] != "completed":
            in_progress.append(run)
        elif run["conclusion"] not in RERUN_CONCLUSIONS:
            continue
        elif run["run_attempt"] >= MAX_ATTEMPT:
            capped.append(run)
        else:
            rerun.append(run)
    return RerunPlan(rerun, capped, in_progress)


def _link(run):
    return f"[{run['name']}]({run['html_url']})"


def format_reply(plan, failures):
    """Return the reply comment for a plan and the re-runs GitHub refused."""
    started = [run for run in plan.rerun if run["id"] not in failures]
    refused = [run for run in plan.rerun if run["id"] in failures]
    lines = []
    if started:
        lines.append("Re-running the failed jobs in:")
        lines.extend(f"- {_link(run)}" for run in started)
    if refused:
        lines.append("Could not re-run:")
        lines.extend(f"- {_link(run)}: {failures[run['id']]}" for run in refused)
    if plan.capped:
        lines.append(f"Not re-run, reached the limit of {MAX_RERUNS} re-runs on this commit:")
        lines.extend(f"- {_link(run)}" for run in plan.capped)
        lines.append("Push a fix, or ask a maintainer to look at it.")
    if plan.in_progress:
        lines.append("Not touched, not finished yet:")
        lines.extend(f"- {_link(run)}" for run in plan.in_progress)
    if not lines:
        lines.append("Nothing to re-run: no workflow run on the head commit has failed.")
    return "\n".join(lines)


REFUSED = (
    "Only the pull request's author, or someone with triage access or higher, "
    f"can use `{COMMAND}`."
)
CLOSED = f"This pull request is closed, so `{COMMAND}` does nothing."


def gh_cli(args):
    """Run gh and return stdout; raises CalledProcessError on failure."""
    completed = subprocess.run(
        ["gh", *args], check=True, capture_output=True, text=True
    )
    return completed.stdout


def _error_message(exc):
    """Return gh's error on one line, so it stays inside its reply bullet."""
    return " ".join((exc.stderr or exc.output or str(exc)).split())


def _warn(message):
    print(f"::warning::{message}")


_HTTP_STATUS_RE = re.compile(r"\bHTTP (\d{3})\b")

# 403 messages that mean this bot's token lacks a right, not that GitHub
# refused one run. The second is what GitHub says to a caller without write
# access, the very message #5926 calls misleading.
_BROKEN_403_MARKERS = (
    "rate limit",
    "resource not accessible by integration",
    "must have admin rights",
)


def _http_status(message):
    """Return the HTTP status gh reports in an error message, or None."""
    match = _HTTP_STATUS_RE.search(message)
    return int(match.group(1)) if match else None


def is_refusal(message):
    """Return whether a failed re-run call is GitHub refusing that one run.

    GitHub answers a run it will not re-run (too old, not finished, already
    re-running) with a 4xx. A 401 (bad token), a 429, a 403 for a rate limit
    or a missing permission, a 5xx, or no status at all (the network) says
    nothing about the run: the bot itself is in trouble.
    """
    status = _http_status(message)
    if status is None or not 400 <= status < 500:
        return False
    if status in (401, 429):
        return False
    lowered = message.lower()
    return not any(marker in lowered for marker in _BROKEN_403_MARKERS)


def _role(gh, repo, user):
    """Return the user's collaborator role, or None if GitHub has none."""
    try:
        data = json.loads(gh(["api", f"repos/{repo}/collaborators/{user}/permission"]))
    except subprocess.CalledProcessError as exc:
        # 404 for someone who is not a collaborator: no role, so refused. Any
        # other failure (a 5xx, a rate limit) raises, rather than telling a
        # maintainer they are not allowed.
        if _http_status(_error_message(exc)) == 404:
            return None
        raise
    return data.get("role_name")


def _head_runs(gh, repo, sha):
    path = f"repos/{repo}/actions/runs?head_sha={sha}&per_page=100"
    pages = json.loads(gh(["api", "--paginate", "--slurp", path]) or "[]")
    return [run for page in pages for run in page.get("workflow_runs", [])]


def _answer(gh, env, reaction, body):
    """Post the reply, then react to the comment.

    The reply goes first because it is the one that says what was re-run;
    the reaction is a courtesy, so a failed reaction only warns.
    """
    repo, comment = env["REPO"], env["COMMENT_ID"]
    gh(["api", "-X", "POST", f"repos/{repo}/issues/{env['PR_NUMBER']}/comments",
        "-f", f"body={body}"])
    try:
        gh(["api", "-X", "POST", f"repos/{repo}/issues/comments/{comment}/reactions",
            "-f", f"content={reaction}"])
    except subprocess.CalledProcessError as exc:
        _warn(f"Could not react to comment {comment}: {_error_message(exc)}")


def main(env, gh=gh_cli):
    """Handle one PR comment. Inputs: REPO, PR_NUMBER, COMMENT_ID,
    COMMENT_BODY and COMMENTER."""
    if not is_command(env.get("COMMENT_BODY")):
        return 0
    repo, commenter = env["REPO"], env["COMMENTER"]
    pr = json.loads(gh(["api", f"repos/{repo}/pulls/{env['PR_NUMBER']}"]))
    author = pr["user"]["login"]
    role = None if commenter.lower() == author.lower() else _role(gh, repo, commenter)
    if not is_allowed(commenter, author, role):
        _answer(gh, env, "confused", REFUSED)
        return 0
    if pr["state"] != "open":
        _answer(gh, env, "confused", CLOSED)
        return 0

    plan = plan_reruns(_head_runs(gh, repo, pr["head"]["sha"]))
    failures = {}
    broken = False
    for run in plan.rerun:
        try:
            gh(["api", "-X", "POST", f"repos/{repo}/actions/runs/{run['id']}/rerun-failed-jobs"])
        except subprocess.CalledProcessError as exc:
            message = _error_message(exc)
            failures[run["id"]] = message
            if not is_refusal(message):
                broken = True
                print(f"::error::Re-running run {run['id']} failed: {message}")
    started = len(plan.rerun) - len(failures)
    _answer(gh, env, "rocket" if started else "confused", format_reply(plan, failures))
    # The reply still lists every run; a failure that was not GitHub refusing
    # one run turns the job red so a broken bot is noticed.
    return 1 if broken else 0


if __name__ == "__main__":
    sys.exit(main(os.environ))
