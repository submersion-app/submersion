# Re-run failed CI jobs with a PR comment (#5926)

## Why

Contributors who work from a fork cannot re-run a failed CI job on their own
pull request: GitHub requires write access for that. When one job fails for an
infrastructure reason (a runner timeout downloading an action, an iOS test
runner that hung before connecting), their only way out is an empty commit,
which re-runs everything and costs 45 to 60 minutes and a lot of runner
minutes. A `/rerun-failed` comment gives them a way to re-run only what failed,
without granting anyone extra rights on the repository.

## Goals

- The PR's author, or anyone with triage access or higher, comments
  `/rerun-failed` and the failed jobs on the PR's current head commit re-run.
- The commenter learns what happened from a reply: what was re-run, what was
  skipped and why, or why they are not allowed.
- A genuinely failing PR cannot be retried forever.

## Non-goals

- Re-running jobs that passed, or a whole run. Only failed jobs (and the jobs
  that depend on them, which GitHub re-runs on its own, so CI Success reports
  again).
- Re-running runs on older commits of the PR.
- Any other comment command.

## Anti-goals

- The workflow must never check out or execute code from the pull request. It
  calls the GitHub API only. A PR must not be able to use it to run code with
  the repository's token.
- Untrusted fields (the comment body, logins) never reach a shell through
  `${{ }}` interpolation; they go through env vars, as in `pr-issue-link.yml`.

## Approaches

- **A. Thin workflow plus a tested Python script in `scripts/bots/` (picked).**
  The workflow filters the trigger and hands the event fields to the script;
  the script holds the permission check, run selection, cap and reply, and a
  `_test.py` runs in Script Tests. Picked because the parts that matter for
  safety are unit-tested, and it follows the `pr-issue-link.yml` pattern.
- B. All logic inline in `actions/github-script`. One file, but none of the
  logic is tested.
- C. Shell steps with `gh`. Quickest, untestable, and the comment text sits
  close to shell quoting.

## Design

### Workflow: `.github/workflows/rerun-failed.yml`

- Trigger: `issue_comment` with `types: [created]`. The job runs only when
  `github.event.issue.pull_request` is set and the comment starts with
  `/rerun-failed` (`startsWith` ignores case); the script re-checks that the
  trimmed first line is the command, also ignoring case.
- `issue_comment` always runs the workflow file and script as they are on
  main, so a PR cannot edit the gate that judges it. Consequence: the feature
  can only be exercised live once this PR has merged.
- Permissions: `actions: write` (re-run), `pull-requests: write` (reply and
  reaction), `contents: read` (so `actions/checkout` can fetch main's
  `scripts/`; a top-level `permissions:` block sets every scope it leaves out
  to none), and `issues: write` (the reply and reaction go through the Issues
  endpoints; `artifact-links.yml` grants it for the same calls, and nothing
  here can be tried live before merge).
- Concurrency: one group per PR number, `cancel-in-progress: false`, so two
  quick comments do not race on the same runs.
- Steps: sparse checkout of `scripts/` from main with `persist-credentials:
  false` (no `ref:`), then `python3 scripts/bots/rerun_failed_ci.py` with the
  repo, PR number, comment id and commenter login in env vars, and the job
  token as `GH_TOKEN`. The comment body is not passed: Linux caps one env
  string at 128 KiB, which a long comment of multibyte characters can pass,
  so the script reads the body through the API by comment id.

### Script: `scripts/bots/rerun_failed_ci.py`

Standard library plus the `gh` CLI (on every GitHub-hosted runner), like the
other scripts in `scripts/bots/`. Every API call goes through a `gh` callable
that `main` takes as a parameter, which the tests replace with a fake.

1. **Command check.** Fetch the comment by id. Exit quietly unless its first
   line, trimmed and ignoring case, is `/rerun-failed`.
2. **Who.** Fetch the PR. Allowed if the commenter is the PR's author, or if
   `GET /repos/{o}/{r}/collaborators/{user}/permission` gives a `role_name`
   of `triage`, `write`, `maintain` or `admin`. The comment's
   `author_association` is not used: `COLLABORATOR` includes read-only
   collaborators. Anyone else gets a reply saying who may use the command, and
   nothing is re-run.
3. **PR state.** A closed or merged PR gets a reply and nothing is re-run.
4. **Which runs.** List workflow runs for the PR's current head SHA
   (`GET /actions/runs?head_sha=<sha>`, paginated). Keep only the latest run
   of each workflow and trigger (some workflows run on push to any branch as
   well as on pull_request), so a run cancelled because a newer one
   superseded it is never chosen. Of those, re-run the ones whose `status` is
   `completed` and whose `conclusion` is `failure`, `timed_out` or
   `cancelled`. Runs not finished yet are listed in the reply as not touched,
   and runs that completed as `action_required` (a fork PR's workflows a
   maintainer has not approved) are listed as waiting for approval, so the
   reply never says nothing failed when CI never ran.
5. **Cap.** A run whose `run_attempt` is already 4 (the first run plus three
   re-runs) is skipped and listed in the reply as having reached the limit.
   The count lives in GitHub, so nothing is stored, and re-runs done from the
   UI count too.
6. **Re-run.** `POST /actions/runs/{id}/rerun-failed-jobs` for each chosen
   run. GitHub's docs do not say whether it accepts a run whose jobs were only
   cancelled; if the call fails for a run, the reply names the run and
   GitHub's message, and the other runs still go ahead.
7. **Reply.** Post one comment listing each run re-run (with a link), each
   run skipped and why, or that nothing on the head commit had failed. Then
   react to the comment (`rocket` when something was re-run, `confused`
   otherwise); a failed reaction only warns.
8. Exit non-zero when a re-run call failed for a reason other than GitHub
   refusing that run (a 5xx, a 401, a rate limit, the network), after the
   reply; any other failed API call raises. A broken bot shows red.

### Wiring and docs

- `ci.yaml` Script Tests: add the script to the coverage `guards` list and run
  its `_test.py` with the others.
- `scripts/README.md`: index the script under `bots/`.
- `docs/contributing/pull-requests.md`, "Failed CI Checks": a short note that
  a job that failed for an infrastructure reason can be re-run with a
  `/rerun-failed` comment, by the PR's author or anyone with triage access or
  higher, each failed run
  at most three times.

## Left to the builder

- Reply wording, kept short and plain.
- How the run listing paginates (`per_page=100`, follow pages).
