# Contributing to Submersion

These repository rules apply to every contribution, including documentation
and automation changes. Keep changes focused and follow the existing project
conventions.

## Worktree setup

Use a separate Git worktree for parallel work and for each pull request. In a
fresh worktree, run the following before editing or testing:

```bash
git submodule update --init --recursive
flutter pub get
dart run build_runner build --delete-conflicting-outputs
git config core.hooksPath hooks
```

The setup script, `./scripts/setup.sh`, does not initialize submodules. Run
`git submodule update --init --recursive` separately first in every fresh
worktree. The script then gets Flutter dependencies, runs code generation, and
configures the hooks. The generated `*.g.dart` and `*.mocks.dart` files are
gitignored, but they are required for whole-repository analysis and the
pre-push checks. Generated localization files under
`lib/l10n/arb/app_localizations*.dart` are tracked and must be regenerated with
`flutter gen-l10n` and committed when ARB files change.

Pre-push hooks run formatting, analysis, generated-l10n staleness, and test
checks. If a push must bypass them, use `git push --no-verify` deliberately and
record why in the pull request.

## Changes and tests

- Write or update tests with behavior changes, following the project’s
  test-driven workflow.
- Run `dart format .`, `flutter analyze`, and `flutter test` before pushing.
- Regenerate Drift, Riverpod, and other generated files after changing their
  inputs.
- Use platform-agnostic paths: build them with `p.join(...)` and use
  `Directory.systemTemp` for temporary space.
- Restore process-wide state, platform singletons, harness defaults, and
  channel mocks after tests that replace them.
- Respect the active diver’s unit preferences whenever displaying depth,
  temperature, pressure, volume, or other measurements.

## Project-specific gotchas

- The `dives` table uses `diveDateTime` (not `dateTime`) as the column name to
  avoid conflict with Drift's `Table.dateTime` method.
- Import aliases (`as domain`) resolve naming conflicts between Drift-generated
  classes and domain entities.
- Paths must be platform-agnostic, in tests and in production code alike. Build
  them with `p.join(...)`, never by string concatenation, and reach temporary
  space through `Directory.systemTemp` rather than a literal `/tmp`. CI runs
  the suite on Linux only, so a path joined with a literal `/` passes every
  check and then fails for anyone developing on Windows (issue #2279).
- A test that replaces process-wide state puts it back. CI runs many test files
  in one isolate (issue #2500), so a platform singleton, a harness default or a
  channel mock left behind breaks a different file from the one that set it.
  `test/architecture/test_global_state_restored_test.dart` fails on the
  assignment, and `docs/developer/testing.md` lists the helper for each case.

## General Project Instructions

- Anything displaying units should respect the active diver's unit settings.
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

## Code Conventions

- **Imports:** Group by: dart, flutter, packages, local (relative)
- **File naming:** snake_case for files, PascalCase for classes
- **Provider naming:** `<noun>Provider` for data, `<noun>NotifierProvider` for mutable state
- **Entity copyWith:** All domain entities should have `copyWith` method
- **UI styling:** colours, type, spacing and radii come from the APIs in
  [docs/developer/ui-conventions.md](docs/developer/ui-conventions.md), never
  from literals; read it before building a widget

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

## Security and data handling

- Never commit secrets or hard-coded credentials.
- Validate and safely handle all user-controlled input.
- Use parameterized queries for database access.
- Preserve existing privacy, security, and data-integrity guarantees when
  changing import, sync, storage, or export behavior.

## Issues and pull requests

- Every pull request must relate to a GitHub issue. Use `Closes #123` (or
  `Fixes` / `Resolves`) when the pull request fully resolves it; use `Refs`,
  `Part of`, or `Related to` when it does not. Put one keyword directly before
  each issue number in the pull request description.
- Keep pull requests focused and reasonably small. Discuss significant changes
  in an issue before implementation.
- Open pull requests as drafts. The author marks the pull request ready for
  review after both reviews; agents must leave that transition to the author.
- Use the repository pull request template and complete its test and browser
  checks. Do not merge or rebase `main` merely to catch up; do so only for a
  reported conflict or when the change genuinely requires newly landed code.
- Changes that affect anything users can see must include the required before
  and after screenshots in the pull request description. Include light/dark
  mode and phone/desktop views when the change affects colors or layout. For a
  refactor in a UI path with no visible change, select “No visible UI change”
  and explain why; changes outside UI paths should remove the Screenshots
  section.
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
  Do not tick “No visible UI change” to get past a missing screenshot.

## Commits

Sign every commit. Do not disable commit signing. Use clear, descriptive
commit messages.

## Scope

Before making a change, read the relevant documentation under `docs/`, the
pull request template, and any applicable project conventions. Update user or
developer documentation when behavior or workflows change. Keep generated
artifacts and unrelated files out of a change. The detailed screenshot and
browser rules live in
[`docs/contributing/pull-requests.md`](docs/contributing/pull-requests.md).
