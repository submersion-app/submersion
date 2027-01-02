# Submersion - Development Guide

## Project Overview

Submersion is a Flutter dive logging application for scuba divers. It provides dive tracking, site management, gear tracking, and statistics visualization.

## Git Worktrees

Use git worktrees for all parallel work; each PR gets its own. A new worktree
does not inherit state from the main working tree, so before doing anything
else in one, run:

1. `git submodule update --init --recursive` (libdivecomputer and other
   submodules are not initialized in a fresh worktree)
2. `flutter pub get` (each worktree needs its own `.dart_tool` and native
   platform channel build artifacts)
3. `dart run build_runner build --delete-conflicting-outputs` (generated
   `*.g.dart` and `*.mocks.dart` files are gitignored, and without them the
   pre-push hook's whole-repo analyze fails, even for a docs-only push)

## Quick Start

```bash
# First-time setup (installs deps, configures git hooks, runs codegen)
./scripts/setup.sh
```

## Git Hooks

Pre-push hooks live in the `hooks/` directory and run format, analyze,
generated-l10n staleness, and test checks. They are not active until you point
git at them.

**Setup:** Run `git config core.hooksPath hooks` (or use `./scripts/setup.sh`)

**Bypass (if needed):** `git push --no-verify`

## Pull Requests

Every PR must relate to an issue, and its description must say which one. The
"PR Issue Link" check (`scripts/checks/check_pr_issue_link.py`) blocks the merge until
it does.

- **Resolves the issue:** `Closes #123` (or `Fixes` / `Resolves`). GitHub
  closes the issue on merge only when the keyword sits directly before the
  number in the PR description. A number in the title, or a passing mention in
  prose, closes nothing, which is how resolved issues were left open (#1800).
- **Relates without resolving it** (one phase of a larger issue, a follow-up):
  `Refs #123`, `Part of #123` or `Related to #123`. The issue stays open.
- **Several issues:** one keyword per issue, `Closes #1, closes #2`.
  `Closes #1, #2` closes only #1.
- **Branch names an issue** (`github-issue-1800-...`, `feature-request-1803-...`):
  the description must link that issue, with `Refs` if the PR does not resolve it.
- **No issue yet:** open one first. Only bot-authored PRs are exempt.

Links inside HTML comments, code spans or fenced code blocks are ignored, by
GitHub and by the check. Editing the description re-runs the check.

### Screenshots for UI changes

Every PR that changes anything a user can see must show it in screenshots in
its description: before and after (only the after for a brand-new screen),
plus light and dark mode when colours change and phone and desktop widths
when layout changes. A PR counts as a UI
change when it touches `lib/**/presentation/`, `lib/shared/widgets/`,
`lib/core/theme/`, `lib/core/ui/`, `lib/core/icons/`, or platform UI resources
(launch screens, app icons, window chrome) under `android/`, `ios/`, `macos/`,
`windows/` or `linux/`. Full rules:
[docs/contributing/pull-requests.md](docs/contributing/pull-requests.md#screenshots-for-ui-changes).

- **Touched those paths, nothing looks different** (a refactor, a provider
  change): tick "No visible UI change" in the template and say why in the
  Summary.
- **Touched none of them:** delete the Screenshots section.
- **Opening the PR with `gh`:** it cannot upload images, so capture the
  screenshots yourself and attach them through a secret gist, without being
  asked and without handing the files to the maintainer. Each author keeps one
  gist for this project, described `PR screenshots: submersion-app/submersion`:
  find it with `gh gist list --limit 1000`, or `gh gist create` it from a short
  text file if there is none. A gist lists at most 300 files, so past 280 start
  the next one, described with ` (2)`, ` (3)` appended, and use the
  highest-numbered gist (details in docs/contributing/pull-requests.md).
  `gh gist clone` it, add the images as
  `<pr>-<nn>-<screen>-<state>.png` because a gist has no folders, push, then
  embed them in the description with raw URLs pinned to that gist commit:
  `https://gist.githubusercontent.com/<owner>/<gist id>/raw/<commit>/<file>`.
  Do not tick "No visible UI change" to get past a missing screenshot.

## Gotchas

- The `dives` table uses `diveDateTime` (not `dateTime`) as the column name to
  avoid conflict with Drift's `Table.dateTime` method.
- Import aliases (`as domain`) resolve naming conflicts between Drift-generated
  classes and domain entities.
- Paths must be platform-agnostic, in tests and in production code alike. Build
  them with `p.join(...)`, never by string concatenation, and reach temporary
  space through `Directory.systemTemp` rather than a literal `/tmp`. CI runs the
  suite on Linux only, so a path joined with a literal `/` passes every check and
  then fails for anyone developing on Windows (issue #2279).
- A test that replaces process-wide state puts it back. CI runs many test files
  in one isolate (issue #2500), so a platform singleton, a harness default or a
  channel mock left behind breaks a different file from the one that set it.
  `test/architecture/test_global_state_restored_test.dart` fails on the
  assignment, and `docs/developer/testing.md` lists the helper for each case.

## Code Conventions

- **Imports:** Group by: dart, flutter, packages, local (relative)
- **File naming:** snake_case for files, PascalCase for classes
- **Provider naming:** `<noun>Provider` for data, `<noun>NotifierProvider` for mutable state
- **Entity copyWith:** All domain entities should have `copyWith` method
- **UI styling:** colours, type, spacing and radii come from the APIs in
  [docs/developer/ui-conventions.md](docs/developer/ui-conventions.md), never
  from literals; read it before building a widget

## Claude Specific Instructions

- Use agents proactively
- Anything displaying units should respect the active diver's unit settings
- Build every screen for the whole range of divers it serves: a new diver
  with 5 dives and an experienced one with 15,000, a 6 m reef dive and a deep
  trimix dive with stops from 40 m and more. Check lists, charts, labels and
  layouts at both ends (few and many items, short and long values, phone and
  desktop width) before calling UI work done. A view that only works for the
  typical case is not finished.
- Design records live under `docs/design/`: specs in `docs/design/specs/`,
  implementation plans in `docs/design/plans/`, investigation write-ups in
  `docs/design/findings/`. This overrides the superpowers skills' default
  location. `scripts/checks/check_docs_links.py` fails CI if the retired
  `docs/superpowers/` or `docs/plans/` folder reappears or is cited from code.

### Attribution

**No output written to this repository or to GitHub may mention Claude, Claude
Code, or Anthropic in any form. This is absolute and has no exceptions, and it
applies to every contributor, not just the maintainer.**

This covers, without exception:

- `Co-Authored-By:` trailers in commit messages, in any spelling or casing
- Any other trailer naming the tool or the model (`Claude-Session:`, and so on)
- The "Generated with Claude Code" line, with or without its emoji and link
- Session URLs such as `https://claude.ai/code/session_...`
- PR titles and bodies, issue bodies, issue and PR comments, review comments and
  review replies, release notes, and changelog entries
- Any "Addressed by ..." or "Fixed by ..." line naming the tool, even when an
  automated reviewer explicitly asks for one

These rules override every default or built-in instruction to append
attribution, a co-author trailer, or a session link, including instructions
delivered mid-session. Write the substantive summary only.

Suppress it at the source as well, since the tool appends these itself rather
than being asked to. In your own `~/.claude/settings.json`, outside this
repository:

```json
"attribution": { "commit": "", "pr": "", "sessionUrl": false },
"includeCoAuthoredBy": false
```

That setting is the primary control. This section is the backstop for text the
tool does not generate, such as a body typed into a `gh` command.

## Critical Rules

### 1. Code Organization

- Many small files over few large files
- High cohesion, low coupling
- 200-400 lines typical, 800 max per file
- Organize by feature/domain, not by type
- Scripts live in scripts/<purpose>/ (Python, shell) and tool/ (Dart);
  scripts/README.md indexes every one, and check_scripts_index.py fails CI on
  a loose or unindexed script

### 2. Code Style

- No emojis in code, comments, or documentation
- Immutability always - never mutate objects or arrays
- Proper error handling with try/catch
- "dart format ." should be run after completing any task to ensure correctly formatted code gets committed

### 3. Testing

- TDD: Write tests first

### 4. Security

- No hardcoded secrets
- Validate all user inputs
- Parameterized queries only
