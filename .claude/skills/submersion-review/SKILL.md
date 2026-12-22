---
name: submersion-review
description: Submersion repository and its worktrees only. Code review of a pull request or branch with weighted findings (Critical / Medium / Low / Pre-existing), in the style of the Copilot review; never changes code. The review runs as a background agent with a fixed model. For a PR (number or link) the result is posted as a GitHub review with inline comments; a local branch is only reviewed. Triggers: "review the PR", "code review of PR", "review my branch", "/submersion-review".
argument-hint: "[pr-number | pr-link | branch] [--repo owner/name] [--local-only] [--depth low|high|xhigh|max] [--model opus|sonnet|haiku|fable]"
---

# Submersion review

Purpose: point out weaknesses. Neither this skill nor its agents change code;
fixing happens afterwards in the conversation, if the user wants it.

Files:
- `workflow.md` (this folder): instructions for the review agent
- `scripts/review/review_depth.py`: line count, fixed risk detection, depth
- `scripts/review/post_review.py`: builds the review payload, never sends
- `scripts/review/agent_status.py`: whether the agents are working, waiting,
  done or silent

Design and reasons: `docs/design/specs/2026-12-22-submersion-review-skill-design.md`.

Assume no fixed paths or names: drive, folders, operating system and remote
names differ between machines and environments, cloud sessions included.
Talk to GitHub only through REST endpoints under `repos/<REPO>/...` with
`gh api`, lists page by page; no `gh pr view`, no GraphQL, no `--paginate`
(cloud sessions block them).

## 1. Find the environment

1. **Skill folder `<SKILL>`:** the base directory named when this skill was loaded.
2. **Scripts `<SCRIPTS>`:** `git -C <SKILL> rev-parse --show-toplevel`, plus
   `/scripts/review`.
3. **Python `<PY>`:** `python3 --version`; if that fails, `python --version`.
   Neither: stop and tell the user.
4. **Main folder `<MAIN>`:** `git rev-parse --path-format=absolute --git-common-dir`
   in the current folder; the main folder is its parent (also from a worktree).
   Not a git repository: ask.
5. **Repository `<REPO>`:** `submersion-app/submersion`, unless `--repo
   <owner/name>` or a PR link names another one (a fork, for a test PR).
6. **Remote `<REMOTE>`:** `git -C <MAIN> remote -v`; the first remote whose URL
   contains `<REPO>`. None: stop and tell the user.
7. **Work folder `<WORK>`:** `<MAIN>` for a PR; for a branch or no target,
   `git rev-parse --show-toplevel` in the current folder.
8. **Language `<LANG>`:** the language the user writes in.

## 2. Start the review

1. Read the arguments: PR number, PR link
   (`https://github.com/<owner>/<name>/pull/<n>`), branch, or nothing (the
   current worktree); optionally `--depth`, `--model` (only `opus`, `sonnet`,
   `haiku`, `fable`; otherwise ask), `--repo` and `--local-only` (review a PR
   but do not post).
2. Start the review agent with the Agent tool:
   - `subagent_type: general-purpose`, `model: opus` (always, whatever the
     session's model, so every review is run the same way), in the background
   - `description: "PR review <target>"`
   - prompt: "Read `<SKILL>/workflow.md` and follow it exactly. Target:
     <PR number or branch>. Arguments: <--depth/--model or none>. Your
     description: PR review <target>. SKILL=<...> SCRIPTS=<...> PY=<...>
     MAIN=<...> REPO=<...> REMOTE=<...> WORK=<...> LANG=<...>"
3. Tell the user briefly: started, expected duration (depth `low`: about 1 to
   2 minutes, `high`: about 4 to 6, an extra `xhigh` pass: about 10 more) and
   that they can ask for the status.

## 3. While it runs

- Wait for the notification; do not poll with `sleep`.
- When the user asks for the status, or the expected duration is exceeded
  more than twice: run `<PY> -I <SCRIPTS>/agent_status.py --hours 1` and
  explain the rows for "PR review <target>" and its sub-agents: working,
  waiting on sub-agent (not stuck), done, or silent since, with the last step.
  Silent for more than 10 minutes: offer to stop it.

## 4. Show the report

- The agent returns a report following the template in `workflow.md` (step 10)
  and ends with a JSON block with `status`, `problems`, `evidence`,
  `result_file`.
- Show the report word for word, without the JSON block and without
  explanations of your own in between.
- `status` other than `ok`, or no JSON block: put a `> [!CAUTION]` box with
  **Review incomplete** and the problems above the report. Never report
  "no findings" then.

## 5. Post or not

- **Target is a PR (number or link):** the request is to post the review on
  the PR. Go on with step 6 without asking, unless `--local-only` is set or
  nothing can be posted (then post nothing and say so at the end).
- **Target is a branch or the current worktree:** never post; go to step 7.

## 6. Post

1. Read the head commit again (`gh api repos/<REPO>/pulls/<n> --jq .head.sha`).
   If it differs from `head` in the result file: do not post, offer a new
   review, go to step 7. A review pinned to an old commit lands on code that
   has changed since.
2. Build the payload: `<PY> -I <SCRIPTS>/post_review.py <result_file>`.
   It never includes pre-existing findings or points already raised.
3. It reports a PROBLEM (personal data, tool attribution): do not send; show
   the problem and offer the text to copy (point 5).
4. Send:
   `gh api repos/<REPO>/pulls/<n>/reviews --method POST --input <result_file without .json>.payload.json`
   Then check with `gh api "repos/<REPO>/pulls/<n>/reviews?per_page=100"` and
   give the link to the review.
5. **No GitHub access** (`gh` missing or not signed in, or sending fails, for
   example without the rights in a cloud session): show the error, do not try
   another way, and print the whole comment to copy:
   `<PY> -I <SCRIPTS>/post_review.py <result_file> --as-text`
   Show the output unchanged in a code block and say to paste it as a comment
   on the PR.

The review header names the model the review ran with, so readers can tell
what produced it. `--without-model` on both calls leaves it out; set
`MODEL_IN_HEADER` below to `false` to make that the default.

`MODEL_IN_HEADER: true`

## 7. Finish

Say briefly what happened (posted, with the link; not posted, with the
reason; or a local review only) and offer:
- **Fix:** in the conversation, the usual way (worktree, diff, test), only
  the findings the user picks. Not with `--fix`.
- **Nothing more.**
