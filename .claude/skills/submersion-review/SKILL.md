---
name: submersion-review
description: Submersion repository and its worktrees only. Code review of a pull request or branch with weighted findings (Critical / Medium / Low / Pre-existing), in the style of the Copilot review; never changes code. The review runs as a background agent with a fixed model. For a PR (number or link) the result is posted as a GitHub review with inline comments; a local branch is only reviewed. Without a target it reviews the branch of the worktree the conversation works in, and asks when that is unclear. Use for "review the PR", "code review of PR", "review my branch", "/submersion-review".
argument-hint: "[pr-number | pr-link | branch | nothing: the current worktree's branch] [--repo owner/name] [--local-only] [--depth low|high|xhigh|max] [--model opus|sonnet|haiku|fable]"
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

Put every path in a shell command in single quotes, as in the commands below.

The skill and its scripts run as they lie in this checkout. A PR is read from
GitHub and never checked out, so it cannot change them. Somebody else's
branch checked out here can: if this checkout or `<MAIN>` is on one that
touches `.claude/`, `scripts/review/` or `.github/copilot-instructions.md`,
tell the user and stop; the review belongs in a checkout of `main`. This is a
reminder, not a barrier: a hostile branch could remove this paragraph, so
never start the skill from a checkout you do not trust.

1. **Skill folder `<SKILL>`:** the base directory named when this skill was loaded.
2. **Scripts `<SCRIPTS>`:** `git -C '<SKILL>' rev-parse --show-toplevel`, plus
   `/scripts/review`.
3. **Python `<PY>`:** `python3 --version`; if that fails, `python --version`.
   Neither: stop and tell the user.
4. **Main folder `<MAIN>`:** `git rev-parse --path-format=absolute --git-common-dir`
   in the current folder; the main folder is its parent (also from a worktree).
   Not a git repository: ask.
5. **Repository `<REPO>`:** `submersion-app/submersion`, unless `--repo
   <owner/name>` or a PR link names another one (a fork, for a test PR).
   It goes into shell commands, so check it before the first one: the whole
   value must match `[A-Za-z0-9][A-Za-z0-9_-]*/[A-Za-z0-9._-]+`, and a PR
   number only digits. Look at the text yourself, not with a shell command.
   Anything else: run nothing, stop and tell the user.
6. **Remote `<REMOTE>`:** `git -C '<MAIN>' remote -v`; the first remote whose URL
   ends in `/<REPO>` or `:<REPO>`, with or without `.git` (a plain substring
   match would also take `<REPO>-something`). None: stop and tell the user
   for a branch; a PR is read from GitHub, so go on with `REMOTE=none`.
   The name goes into shell commands too: it must match
   `[A-Za-z0-9][A-Za-z0-9._/-]*` as a whole. Otherwise treat it as not found.
7. **Language `<LANG>`:** the language the user writes in.
8. **Work folder `<WORK>`:** `<MAIN>` for a PR. For a named branch, the
   worktree that has it checked out (`git -C '<MAIN>' worktree list --porcelain`,
   the `worktree` line before `branch refs/heads/<branch>`); the session may sit
   in the main folder while the work happens in a worktree. The branch is not
   checked out anywhere: stop and say so. No target: see "Without a target"
   below.

### Without a target

Find out what the user means before anything starts, in this order:

1. The current folder is a worktree on a branch other than `main`: review that
   branch there.
2. The conversation has been working on a branch or in a worktree (files
   edited, commits made there): review that one.
3. Otherwise, or when 1 and 2 point to different places: list the worktrees
   (`git -C '<MAIN>' worktree list`) with their branches and ask which one to
   review, or whether a PR is meant. Never review `main` against itself.

Say in one line which branch and folder will be reviewed when the review
starts.

## 2. Start the review

1. Read the arguments: PR number, PR link
   (`https://github.com/<owner>/<name>/pull/<n>`), branch, or nothing (the
   current worktree); optionally `--depth` (only `low`, `high`, `xhigh`, `max`;
   otherwise ask), `--model` (only `opus`, `sonnet`,
   `haiku`, `fable`; otherwise ask), `--repo` and `--local-only` (review a PR
   but do not post).
2. Start the review agent with the Agent tool:
   - `subagent_type: general-purpose`, `model: opus` (always, whatever the
     session's model, so every review is run the same way; the alias without
     a version always means the newest opus), in the background
   - `<RUN>`: an ID for this run, made with
     `<PY> -I -c "import time, uuid; print(time.strftime('%H%M%S') + '-' + uuid.uuid4().hex[:6])"`.
     It is part of every name this review uses, so two reviews of the same
     target, even started at the same moment, never share a log or a file.
   - `<target>`: the PR number, never the link: from
     `https://github.com/<owner>/<name>/pull/<n>` take `<n>` here and
     `<owner>/<name>` as `<REPO>`. For a branch, its name with every character
     other than letters, digits, `.`, `_` and `-` replaced by `-`. Git allows
     names such as `fix$(id)`, which a shell would run: never put the raw name
     of a branch into a shell command.
   - `description: "PR review <target> <RUN>"`
   - prompt: "Read `<SKILL>/workflow.md` and follow it exactly. Target:
     <target>. KIND=<pr or branch>. Arguments: <--depth/--model or none>. Your
     description: PR review <target> <RUN>. RUN=<...> SKILL=<...> SCRIPTS=<...> PY=<...>
     MAIN=<...> REPO=<...> REMOTE=<...> WORK=<...> LANG=<...>"
3. Tell the user briefly: which branch in which folder (or which PR) is
   reviewed, that uncommitted changes are not part of it, the expected duration (depth `low`: about 1 to
   2 minutes, `high`: about 4 to 6, an extra `xhigh` pass: about 10 more) and
   that they can ask for the status.
4. Set a check for yourself at twice the expected duration, with whatever the
   session offers for it (a scheduled wake-up, for example), so a review that
   hangs is noticed without anyone asking. When it fires and the review is not
   back, go through "While it runs" below; cancel it when the review is done.
   The session offers nothing like that: say so, so the user knows to ask.

The review agent writes outside the repository: the system temp folder and
the result folder `<config>/submersion-review/`, nothing else. A background agent cannot ask for
permission; if a write is refused, it reports the problem and the review
ends as incomplete.

## 3. While it runs

- Wait for the notification; do not poll with `sleep`.
- When the user asks for the status, or the expected duration is exceeded
  more than twice: run `<PY> -I '<SCRIPTS>/agent_status.py' --hours 1` and
  explain the rows for "PR review <target> <RUN>" and its sub-agents: working,
  waiting on sub-agent (not stuck), done, or silent since, with the last step.
  Silent for more than 10 minutes: offer to stop it. After stopping, delete
  its temporary diff file (`submersion-review-<slug>-<head7>-<RUN>.diff` in the
  system temp folder). Leave refs under `refs/remotes/review/` alone: another
  review of the same PR may use them.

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
  nothing can be posted (then post nothing and say so at the end). With a
  `status` other than `ok` nothing is posted automatically. Show the problems
  and ask whether to post anyway (without a result file there is nothing to
  post: say that instead); the header then says "incomplete review".
- **Target is a branch or the current worktree:** never post; go to step 7.

## 6. Post

1. Read the head commit of the PR: `gh api repos/<REPO>/pulls/<n> --jq .head.sha`.
   If it differs from `head` in the result file: do not post and do not offer
   the text for pasting; say so, offer a new review, go to step 7. If it cannot
   be read, say that with the text in 5.
   Then build the payload: `<PY> -I '<SCRIPTS>/post_review.py' '<result_file>' --repo <REPO>`.
   It reads the PR's diff and puts findings outside it into the review text,
   because GitHub refuses a review with a single comment outside the diff.
   It never includes pre-existing findings. Points already raised are only
   named in one line, with file and line.
   Exit code 4 ("Nothing to post"): send nothing, not even an older payload
   file of the same name; when it names points that were already reported and
   are still in the code, tell the user. Exit code 2 means the call itself was wrong, not
   that the review is clean: correct the call. A line "Note: not a file of
   this PR" names a finding in an unchanged file, or a misspelt path. Exit code 3 (the diff could not be read, after one
   retry): send nothing either and go on as without GitHub access (5.).
2. It reports a PROBLEM (personal data, tool attribution, no full head SHA):
   do not send, and do not offer the text for pasting either. Show the
   problem; the user decides whether the finding is reworded or left out.
   Exception: a text longer than GitHub takes, here or in 5. Then go through the
   findings in groups with `--only 1,2,3` and send or print one group after the
   other; a single finding that is too long has to be shortened. When sending
   fails partway, print only the groups that are not on the PR yet.
3. Directly before sending, compare the head commit once more as in 1. A review
   pinned to an old commit lands on code that has changed since.
4. Send:
   `gh api repos/<REPO>/pulls/<n>/reviews --method POST --input '<result_file without .json>.payload.json'`
   The answer carries the new review's `html_url`: give that link. Only if it
   is missing, look the review up page by page
   (`gh api "repos/<REPO>/pulls/<n>/reviews?per_page=100&page=<p>"`).
   After an error without a clear refusal (a 5xx answer, a timeout), the review
   may have been created all the same: look it up that way first. It is this one only
   when its `body` and `commit_id` equal those of the payload and it was submitted
   after this attempt began; an earlier review of the same head is another one.
   It is there: neither send again nor offer the text.
5. **No GitHub access** (`gh` missing or not signed in, or sending fails, for
   example without the rights in a cloud session): show the error, do not try
   another way, and print the whole comment to copy:
   `<PY> -I '<SCRIPTS>/post_review.py' '<result_file>' --as-text`
   Show the output unchanged in a code block, fenced with one backtick more
   than the longest run in the text (at least four), so a code example in a
   finding does not end it early, and say to paste it as a comment
   on the PR.

The review header leaves the model out. If the user picked another model with
`--model`, it says "non-default model", so readers can tell that the review
did not follow the shared settings. Only when the user asks for the model to
be named, add `--with-model` to both calls.

## 7. Finish

Say briefly what happened (posted, with the link; not posted, with the
reason; or a local review only) and offer:
- **Fix:** in the conversation, the usual way (worktree, diff, test), only
  the findings the user picks. Not with `--fix`.
- **Nothing more.**
