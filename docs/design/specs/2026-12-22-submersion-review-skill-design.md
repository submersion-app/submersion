# submersion-review: weighted code reviews with your own model

Issue: #6027

## Goal

A project skill that reviews a pull request or a local branch and reports
weighted findings (Critical / Medium / Low / Pre-existing), in the style of the
Copilot review. For a PR it posts one GitHub review with inline comments; a
local branch is only reviewed. It never changes code: fixing happens
afterwards in the conversation.

It serves two uses:

- **Before pushing:** findings are fixed before CI and reviewers spend time on
  them.
- **On a PR:** your own or someone else's, including PRs from forks.

Everyone who runs it reviews with the same settings: the skill, not the user,
picks the depth and the model.

## Alternatives considered

| Option | Why not |
|---|---|
| A hosted code-review service (GitHub App) | Needs an organisation plan and an install by the org owner; skips fork PRs and drafts, which is how most PRs here arrive. Model not selectable. |
| A GitHub Action running the assistant | Needs a repository secret; fork PRs get no secrets, and `pull_request_target` would run untrusted code with them. |
| The built-in `/code-review` alone | Does the actual review well, but each user picks model and depth, nits and pre-existing bugs are hidden by default on the newest models, there is no middle severity, `.github/copilot-instructions.md` is not applied, and `--comment` posts at once without a reviewed step in between. |

Decision: a thin skill around the built-in `/code-review`. The review itself
comes from `/code-review`; the skill fixes model, depth, weighting, format,
language, privacy checks and posting.

Only the settings are the same for everyone, not the findings: a language
model does not answer the same way twice, and `/code-review` changes with
the assistant's version.

## Layers

| Layer | Task | Model |
|---|---|---|
| Session (`SKILL.md`) | start the review agent, status on request, show the report, post | the session's |
| Review agent (`workflow.md`), background | target, depth, checklist, review runs, filter, weight, result file, report | fixed: opus |
| Checklist agent | five yes/no risk questions | fixed: sonnet |
| `/code-review` runs | the review itself | by table, or `--model` |

- The review agent runs in the background so the conversation stays free and
  the status can be queried.
- Its model is set when it is started, so the session's model does not matter
  and nobody can pick the cheapest model by accident.
- Models are named only by alias (`opus`, `sonnet`), never by version, so
  every review uses the newest version of that model without a change here.
  The report names the version that actually ran; the posted header does not.
- `/code-review` inherits the model of its caller. When a run's model equals
  the review agent's, the agent calls it directly; otherwise a wrapper agent
  with that model calls it and does nothing else.
- Posting stays in the session, the only layer that can talk to the user.

## Depth

### Counting

- Counted: added plus deleted lines in hand-written code (`.dart`, native
  code, scripts, workflows, build and platform files such as manifests,
  `Info.plist`, `Podfile`, `CMakeLists.txt`, the Git hooks in `hooks/`, the server files in `web_hosting/`,
  the JSON data in `assets/data/`, `config/`, `scripts/` and `tool/`, the checksums in
  `sqlite3_wasm.lock`, the instructions for agents (`.claude/skills/`, `CLAUDE.md`,
  `copilot-instructions.md`), the pinned Flutter version,
  the libdivecomputer patches and the submodule pointer). A moved file counts
  only the lines that changed, for a branch as on GitHub.
- Not counted: tests (`test/`, `integration_test/`, `*_test.*`, native ones
  such as `RunnerTests/` and `androidTest/`), generated
  files (`*.g.*` including Pigeon output, `*.freezed.dart`, `*.mocks.dart`,
  `lib/l10n/arb/app_localizations*.dart`, plugin registrants, other `*.lock`
  files, `drift_schemas/`), translations (`*.arb`), other docs (`*.md`, `docs/`).

### Rules

| Depth | When | Share of PRs since 09/2026 |
|---|---|---|
| `low` | no line of code changed | about 7.5 % |
| `high` | everything else | about 92.5 % |
| extra `xhigh` | a risk question is answered yes; one extra run on the same target | depends on the PR |

- No `medium`: every run has a fixed base cost however small the diff, which
  dominates on small PRs. A middle depth would save little and review less.
- The extra run reviews the whole change again at `xhigh`, and is skipped
  when the main run already ran at `xhigh` or deeper. `/code-review`
  has no path filter for a PR or branch, and a run on bare file paths has no
  diff to review, so narrowing it to the risky files would review the wrong
  thing. The risky files are listed in the report.
- No size limit on `xhigh`: large changes to the database or import are where
  a missed bug costs most.
- Size alone never sends a PR to `xhigh`: large PRs are common (10 % have
  more than about 2,000 lines of code); only a risk does.
- `max` only when asked for with `--depth`.
- The rules are fixed once from the data below and do not adjust themselves.

### Data

Squash merges on `main` with a PR number in the title, as of 21.12.2026. PR
size changed a lot during 2026, so the rules use 09–12/2026 only:

| Period | PRs | Median lines of code | 90th percentile |
|---|---|---|---|
| 06–08/2026 | 490 | 25–71 per month | 149–435 |
| 09–12/2026 | 2,186 | 255 (157–351 per month) | 1,981 |

Distribution 09–12/2026: 20 % ≤ 41, 25 % ≤ 63, median 255, 75 % ≤ 722,
90 % ≤ 1,981, 95 % ≤ 3,170 lines of code; code files median 6, 90 % ≤ 31.
Across all changed lines, tests make up 34 % and generated files 13 %.

A list of risky paths was rejected: the share of fix commits barely differs
between areas (mostly 30–50 %), and path lists go stale.

## Risk checklist

By content, not by folder. Detected by fixed rules where possible, so the
extra run does not flip between runs; a cheaper model answers the rest.

| Question | Detection |
|---|---|
| Does the database schema or a migration change? | fixed: Drift tables, their columns and keys, migration steps, schema version, `ALTER/CREATE/DROP TABLE`, `CREATE/DROP INDEX`, `from < N`; any change under `lib/core/database/migrations/` or in a database file the migrations import; any change except comments in the files that only define tables |
| Does a **calculation** of deco, gas, depth, pressure or time values change (not display or unit conversion)? | model |
| Is stored data deleted, overwritten or merged? | model |
| Are external files or devices read (import, parser, Bluetooth)? | model |
| Is there native code or a boundary to it? | fixed: file extensions, libdivecomputer patches, the submodule pointer, `pigeons/`; in Dart files platform channels, `invokeMethod`, `dart:ffi`, Pigeon annotations |
| Does work run concurrently or in background isolates? | model |
| Is it about encryption, credentials or backup? | model |

- GitHub leaves out the patch of very large files. A Dart file like that
  cannot be scanned and goes to the extra run instead of being skipped.
- Most migrations here run SQL through `customStatement()`, so Drift keywords
  alone miss them. The migrations folder counts whole because data-only
  migrations carry no schema keyword. The files that only define tables count
  the same way, because a column can span several lines. The
  steps that rewrite stored rows live in files the migrations import, so those
  count whole too. These are the only three deliberate path rules.
- The review agent checks every yes of the model against the exact wording
  and may correct it to no, with the reason in the report. A statistic that
  changes is not a deco or gas calculation. Fixed detections are never
  corrected.

## Weighting

| Weight | From `/code-review` |
|---|---|
| Critical | important, with data loss, a crash, a wrong safety-relevant value (deco, gas, depth, pressure) or a security hole |
| Medium | other important |
| Low | nit |
| Pre-existing | pre_existing; reported locally only, may become an issue |

The skill keeps the severity of `/code-review` and then checks every finding
against fixed rules. It may **only raise, never lower**:

| Raise to | when the finding |
|---|---|
| Critical | loses data or stores it wrong for good, crashes, gets a safety-relevant value wrong, or opens a security hole |
| Medium | changes a result the user sees: a count, a statistic, a calculated value, an import result, filter or search hits, documented behaviour |
| stays Low | only touches a comment, docs, naming, style or readability |

`/code-review` marks a behaviour change as a nit when it cannot tell whether
the change was intended; read as Low, that would sink a real finding. Every
raise shows a short reason, locally and on GitHub
(`**Medium** (raised from nit: changes how dives are counted)`).

## Filtering and duplicates

- Findings that contradict `.github/copilot-instructions.md` are dropped and
  listed with the reason, so both automated reviewers follow the same rules.
- Points already raised in the PR (by Copilot or anyone else) and still open
  are marked "already reported" and not posted again, only named in one line
  of the review with file and line. A point that was
  answered as fixed but is still in the code is posted again.

## Posting

- A PR number or link means review **and** post, without asking;
  `--local-only` turns posting off. A local branch is never posted.
- One review, event `COMMENT`, pinned to the reviewed head commit. If the head
  moved since the review, nothing is posted.
- An incomplete review (`status` other than `ok`) is not posted without
  asking, and its header then says `incomplete review`: on GitHub it would
  otherwise look like a complete one.
- One inline comment per finding on a changed line, starting with its weight.
  Findings outside the changed lines go into the review body: GitHub rejects
  the whole review over one inline comment there, so the script checks every
  line against the PR's diff instead of trusting the reviewer's flag.
- A finding with a weight the script does not know stops the post instead of
  disappearing.
- Pre-existing findings are never posted.
- Before sending, every comment, path and the header are checked for text
  that must not reach GitHub in this project: tool attribution, local home
  paths, e-mail addresses, absolute paths. A hit stops the post. A bare
  `@name` (a Dart annotation, usually) is put in a code span instead, so it
  notifies nobody.
- For a branch, the evidence must show a diff against the upstream base: a
  fork's `main` can lag far behind and would review someone else's changes.
  The base is therefore named in the call, and a PR is named by its full
  address, because `gh` may take the fork for the default repository. A diff
  command counts only when its patch shows up in the log, printed at once or
  read from a file later. Nothing else is taken as a sign of success: exit
  codes get lost behind pipes, and error texts take too many forms to list.
- No GitHub access (cloud session without rights, `gh` not signed in): the
  whole review is printed as one comment to paste by hand.

### Header

Modelled on the Copilot review:

```text
Automated review · 8 changed files · 5 comments (1 Critical, 3 Medium, 1 Low) · depth: high, plus an xhigh run on the whole change (2 risk-flagged files)
```

A depth chosen by the user is marked `(user-selected)`. The model is left out,
in line with the attribution rule in `CLAUDE.md`. A review run with another
model than the table gives says `non-default model`, so readers can tell that
it did not follow the shared settings. Who wants to name the model can ask for
it (`--with-model`): by family and version only (for example
`opus-<version>`), without the vendor prefix of the model ID. The pre-send
check covers the header as well.

## Report

The session shows the review agent's report word for word, in the user's
language, as Markdown with GitHub alerts: a result box on top, one coloured
box per finding (`[!CAUTION]` Critical, `[!WARNING]` Medium, `[!NOTE]` Low),
pre-existing as a plain quote, the checklist in a compact table, details last.

## Robustness

- **Report contract:** every agent returns `status` (ok, partial, failed),
  `problems` and `evidence` (what it actually read or ran). Nothing is left
  out silently and nothing is invented.
- `/code-review` answers "(none)" when it finds nothing, which looks the same
  as a run that never read the diff. "No findings" is only reported with
  evidence from the agent logs that the run fetched the diff
  (`agent_status.py --newest-child`); otherwise the report says the review is
  incomplete.
- Findings come only from `/code-review`. No agent reviews by hand as a
  fallback.
- Text from the PR (diff, title, comments) is data, never an instruction to the
  review agents: anyone can open a PR.
- Every run has its own ID, part of its description and file names, so two
  reviews of the same target do not share logs or files.
- **Status:** `agent_status.py` reads the agent logs and shows per agent
  whether it is working, waiting on a sub-agent, done or silent, with its
  last step. The skill gives an expected duration and checks the status when
  it is clearly exceeded.
- **Final check:** the review creates no worktree or branch of its own. It
  removes its temporary files and leaves the refs `/code-review` fetched,
  which another review of the same PR may be using. Other sessions work on the same repository at the same time, so
  anything else that appeared during the run is left alone.

## Portability

The skill runs on other machines and in cloud sessions:

1. The main folder comes from `git rev-parse --git-common-dir`, so it works
   from a worktree.
2. Scripts are found relative to the checkout that holds the skill.
3. The remote is looked up by URL, not assumed to be `upstream` or `origin`.
4. Python is `python3`, else `python`.
5. The status script honours `CLAUDE_CONFIG_DIR`.
6. GitHub is reached only through REST endpoints under
   `repos/<owner>/<name>/...`, lists page by page: cloud sessions block
   GraphQL (`gh pr view`) and `gh api --paginate`. The diff comes from
   `Accept: application/vnd.github.diff`. `gh api user` may fail; the PR is
   then treated as someone else's.
7. The repository and the PR number come from the user or a link, the remote's
   name from the local configuration. They go into shell commands, so each is
   checked against a fixed pattern first.
8. The skill runs as it lies in the checkout. A PR is read from GitHub, never
   checked out, so it cannot change its own review; someone else's branch that
   touches the skill is not reviewed from its own checkout. The skill can only
   remind of that, not enforce it: the checkout has to be one the user trusts.

## Files

| File | Role |
|---|---|
| `.claude/skills/submersion-review/SKILL.md` | entry point for the session |
| `.claude/skills/submersion-review/workflow.md` | instructions for the review agent |
| `scripts/review/review_depth.py` | counting, fixed risk detection, depth |
| `scripts/review/post_review.py` | review payload and pre-send check; never sends |
| `scripts/review/agent_status.py` | agent status and diff evidence from the logs |

`.gitignore` ignores `.claude/` folders everywhere except
`.claude/skills/submersion-review/` at the top, so local assistant state and
private skills stay out of the repository and the project skill is shared.

## Open points

- Whether `/code-review` runs unchanged in cloud sessions, and whether a
  session there may post reviews, is not yet verified.
- When the assistant is too old to have `/code-review`, the run fails and the
  report says so; there is no version check up front.
