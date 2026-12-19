# Re-run failed CI jobs with a PR comment: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A `/rerun-failed` PR comment re-runs the failed jobs on the PR's head commit, for the PR's author or anyone with triage access or higher.

**Architecture:** An `issue_comment` workflow, running main's copy only, sparse-checks out `scripts/` and runs `scripts/bots/rerun_failed_ci.py`. The script holds the pure decisions (command, permission, run selection, cap, reply text) and a `main` that drives the GitHub API through an injected `gh` callable, the pattern `dependabot_failure_alert.py` uses.

**Tech Stack:** Python 3 standard library, the `gh` CLI (on every GitHub-hosted runner), GitHub Actions YAML, `unittest`.

**Spec:** `docs/design/specs/2026-12-19-rerun-failed-ci-design.md`

> **Superseded in places by review:** this plan records how the feature was first built. Review rounds on PR #5949 later changed the permissions (adding `contents: read` and `issues: write`), the call order (the reply before a best-effort reaction), error handling (HTTP statuses tell a refused run from a broken bot, and only a 404 means no collaborator role), and inputs (the comment body is fetched by id, and the command ignores case). Where this plan and the spec or code differ, the spec and code are right.

## Global Constraints

- The workflow never checks out PR code: `actions/checkout` with no `ref:`, `sparse-checkout: scripts`, `persist-credentials: false`.
- Untrusted fields (logins) reach the script only through `env:`, never `${{ }}` inside `run:`; the comment body is fetched by id instead.
- Workflow permissions: `actions: write`, `contents: read`, `issues: write`, `pull-requests: write`.
- Allowed roles: `triage`, `write`, `maintain`, `admin`, or the PR's author.
- Re-run conclusions: `failure`, `timed_out`, `cancelled`. Cap: skip a run whose `run_attempt` is already `4`.
- No em-dashes anywhere; no AI tool named in any file.
- Calls `gh` rather than raw `urllib`: a builder's call, matching the sibling bots, still stdlib plus a CLI every runner has.

## Review Focus

1. A commenter with no collaborator record: the permission call fails (404). Expect the "not allowed" reply, not a crash. Test in Task 2.
2. Two runs of one workflow on the same head SHA (a superseded, cancelled one and a newer one): only the newer counts. Test in Task 1.
3. A head commit with no runs, or only green ones: reply that nothing failed, reaction `confused`, exit 0. Test in Task 2.
4. One `rerun-failed-jobs` call fails: the others still go ahead, the reply quotes GitHub's message for it, exit 0. Test in Task 2.
5. `/rerun-failed please` or the command on a later line: ignored with no API call. Test in Task 1.

---

### Task 1: Pure decisions in `rerun_failed_ci.py`

**Files:**
- Create: `scripts/bots/rerun_failed_ci.py`
- Test: `scripts/bots/rerun_failed_ci_test.py` (load the module with `importlib` like `dependabot_failure_alert_test.py`)

**Interfaces:**
- Produces:
  - `COMMAND = "/rerun-failed"`, `ALLOWED_ROLES`, `RERUN_CONCLUSIONS`, `MAX_ATTEMPT = 4`
  - `is_command(body: str) -> bool`: first line, stripped, equals `COMMAND`.
  - `is_allowed(commenter: str, pr_author: str, role_name: str | None) -> bool` (logins compared case-insensitively).
  - `latest_per_workflow(runs: list[dict]) -> list[dict]`: highest `id` per `workflow_id`.
  - `plan_reruns(runs: list[dict]) -> RerunPlan`, `RerunPlan` a NamedTuple of `rerun`, `capped`, `in_progress` (lists of run dicts), built from `latest_per_workflow`.
  - `format_reply(plan: RerunPlan, failures: dict[int, str]) -> str`: `failures` maps run id to GitHub's error for runs whose re-run call failed.

- [ ] **Step 1: Write the failing tests**
  - `test_is_command_exact_first_line`: true for `"/rerun-failed"`, `"  /rerun-failed  \nthanks"`; false for `"/rerun-failed please"`, `"hi\n/rerun-failed"`, `""`.
  - `test_is_allowed`: author allowed with role `None`; `Author` vs `author` allowed; each of the four roles allowed; `read`, `none`, `None` refused for a non-author.
  - `test_latest_per_workflow_drops_superseded`: workflow 1 runs id 10 (`cancelled`) and id 12 (`failure`) keep only 12.
  - `test_plan_reruns_buckets`: `failure`, `timed_out`, `cancelled` with attempt 1 go to `rerun`; `success`, `skipped`, `startup_failure` go nowhere; `status: in_progress` goes to `in_progress`; `failure` with `run_attempt: 4` goes to `capped`.
  - `test_format_reply`: names each re-run run by `name` with its `html_url`, says the capped run reached the limit of 3 re-runs, lists in-progress runs as not touched, quotes a failure message; an empty plan says nothing on the head commit had failed.
- [ ] **Step 2: Run** `python3.14 scripts/bots/rerun_failed_ci_test.py`; expect errors for missing names.
- [ ] **Step 3: Implement** the names above, with the module docstring explaining why the bot exists (#5926) and why it never checks out PR code.
- [ ] **Step 4: Run** the test file again; expect all pass.
- [ ] **Step 5: Commit** `feat(ci): decide which failed runs a /rerun-failed comment re-runs`

### Task 2: `main` drives the API

**Files:**
- Modify: `scripts/bots/rerun_failed_ci.py`
- Test: `scripts/bots/rerun_failed_ci_test.py`

**Interfaces:**
- Consumes: Task 1's names.
- Produces: `gh_cli(args: list[str]) -> str` (same as `dependabot_failure_alert.gh_cli`), `main(env: dict, gh=gh_cli) -> int`. `env` keys: `REPO`, `PR_NUMBER`, `COMMENT_ID`, `COMMENT_BODY`, `COMMENTER`.

Order of calls in `main`: return 0 if not `is_command`; `gh api repos/{repo}/pulls/{pr}`; if commenter is not the author, `gh api repos/{repo}/collaborators/{commenter}/permission` (a `CalledProcessError` means role `None`); refuse, or reply for a closed PR (`state != "open"`); `gh api --paginate --slurp "repos/{repo}/actions/runs?head_sha={sha}&per_page=100"` (flatten `workflow_runs` across pages); `gh api -X POST repos/{repo}/actions/runs/{id}/rerun-failed-jobs` per run, catching `CalledProcessError` into `failures` (message from `stderr`); `gh api -X POST repos/{repo}/issues/comments/{comment}/reactions -f content=rocket|confused`; `gh api -X POST repos/{repo}/issues/{pr}/comments -f body=<reply>`. Any other failed call propagates (job goes red).

- [ ] **Step 1: Write the failing tests** with a `FakeGh` recording calls and answering by argument prefix:
  - `test_non_command_makes_no_calls`
  - `test_author_reruns_failed_run`: one rerun POST for the failed run, reaction `rocket`, reply mentions the run, returns 0, no permission call.
  - `test_triage_member_allowed` and `test_outsider_refused`: role `triage` re-runs; role `read` gets the refusal reply, reaction `confused`, no rerun POST.
  - `test_permission_lookup_404_refuses` (Review Focus 1)
  - `test_closed_pr_replies_and_stops`
  - `test_nothing_failed` (Review Focus 3)
  - `test_one_rerun_failure_does_not_stop_others` (Review Focus 4)
  - `test_runs_pagination_flattened`: two pages, a failed run on each, both re-run.
  - `test_unexpected_api_error_raises`: the PR fetch fails, `main` raises.
- [ ] **Step 2: Run** the test file; expect failures.
- [ ] **Step 3: Implement** `gh_cli`, `main`, and `if __name__ == "__main__": sys.exit(main(os.environ))`.
- [ ] **Step 4: Run** the test file; expect all pass.
- [ ] **Step 5: Commit** `feat(ci): re-run failed jobs and reply on a /rerun-failed comment`

### Task 3: Workflow, CI wiring and docs

**Files:**
- Create: `.github/workflows/rerun-failed.yml`
- Modify: `.github/workflows/ci.yaml` (Script Tests: add `scripts/bots/rerun_failed_ci.py` to `guards`, add a `coverage run --append` line for its test)
- Modify: `scripts/README.md` (`bots/` list)
- Modify: `docs/contributing/pull-requests.md` ("Failed CI Checks")
- Test: `scripts/bots/rerun_failed_ci_test.py` (`WorkflowTest` reading the YAML as text, like `dependabot_failure_alert_test.py`)

Workflow shape: `name: Re-run failed CI`; `on: issue_comment: types: [created]`; top-level `permissions:` the two writes; `concurrency: group: rerun-failed-${{ github.event.issue.number }}`, `cancel-in-progress: false`; one job, `timeout-minutes: 5`, `if: github.event.issue.pull_request && startsWith(github.event.comment.body, '/rerun-failed')`; checkout per Global Constraints; a step running `python3 scripts/bots/rerun_failed_ci.py` with `GH_TOKEN: ${{ github.token }}` and the five env keys. A header comment says why `issue_comment` is safe here and that the first PR adding it cannot exercise it.

- [ ] **Step 1: Write the failing tests:** `test_workflow_never_checks_out_pr_code` (no `ref:`, has `persist-credentials: false` and `sparse-checkout: scripts`), `test_workflow_permissions_minimal` (exactly the two writes), `test_untrusted_fields_only_in_env` (no `${{ github.event.comment.body` inside a `run:` block), `test_ci_runs_this_test` (ci.yaml names `scripts/bots/rerun_failed_ci_test.py` and the script in `guards`).
- [ ] **Step 2: Run** the test file; expect the four to fail.
- [ ] **Step 3: Write** the workflow, the ci.yaml lines, the README entry ("re-runs a pull request's failed CI jobs when its author or a maintainer comments `/rerun-failed`") and a docs step under "Failed CI Checks" (a job that failed for an infrastructure reason can be re-run by commenting `/rerun-failed`; the PR's author or anyone with triage access; at most three re-runs per commit).
- [ ] **Step 4: Run** the test file, `python3.14 scripts/checks/check_scripts_index.py`, `python3.14 scripts/checks/check_docs_links.py`; expect all pass.
- [ ] **Step 5: Commit** `feat(ci): let PR authors re-run failed CI jobs with a /rerun-failed comment`
