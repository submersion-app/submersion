# Pull Request Guidelines

This guide explains how to submit effective pull requests.

## Before You Start

### Check Existing Work

1. Search [existing issues](https://github.com/submersion-app/submersion/issues)
2. Check [open PRs](https://github.com/submersion-app/submersion/pulls)
3. Review the [roadmap](roadmap.md)

Every PR must relate to an issue (see [Linking Issues](#linking-issues)). If
none exists for your change, open one before you open the PR.

### Discuss Large Changes

For significant changes:

1. Open an issue first
2. Discuss the approach
3. Get feedback before coding

## Creating a Pull Request

### 1. Fork and Branch

```bash
# Fork on GitHub, then clone
git clone https://github.com/YOUR_USERNAME/submersion.git
cd submersion

# Add upstream
git remote add upstream https://github.com/submersion-app/submersion.git

# Create branch
git checkout -b feature/your-feature
```

### 2. Make Changes

- Follow [code style](code-style.md)
- Write tests for new code
- Update documentation if needed

### 3. Commit

Use [conventional commits](https://www.conventionalcommits.org/):

```bash
git commit -m "feat: add nitrox calculator"
git commit -m "fix: correct MOD calculation for trimix"
git commit -m "docs: add calculator documentation"
git commit -m "test: add unit tests for gas calculations"
```

### 4. Push

```bash
git push origin feature/your-feature
```

### 5. Open PR

1. Go to your fork on GitHub
2. Click "Compare & pull request"
3. Fill out the template

## PR Template

GitHub pre-fills new PRs from
[`.github/PULL_REQUEST_TEMPLATE.md`](https://github.com/submersion-app/submersion/blob/main/.github/PULL_REQUEST_TEMPLATE.md).
A filled-out description looks like this:

```markdown
## Related Issue

Closes #123

## Summary

Fixes the MOD calculation for trimix, which used the O2 fraction of air.

## Changes

- Pass the mix's own O2 fraction into `calculateMod`
- Add unit tests for air, EAN32 and 18/45 trimix

## Test Plan

- [x] `flutter test` passes
- [x] `flutter analyze` passes
- [x] Manual testing on: macOS

## Browser

- [x] Nothing device-only: no hardware, local files, background work, new plugin, media write or database swap
```

This PR touches no UI code, so its author deleted the Screenshots section.
Its change is shared calculation code, which the web app runs as is, so
one box covers the [browser check](#the-browser-check).
For a PR that does, see
[Screenshots for UI Changes](#screenshots-for-ui-changes).

## Linking Issues

Every PR must relate to an issue. The **PR Issue Link** check blocks the merge
until the description links one, and re-runs whenever the description is
edited.

| The PR... | Write | On merge |
| --- | --- | --- |
| fully resolves the issue | `Closes #123` (or `Fixes` / `Resolves`) | the issue closes |
| is one step of a larger issue | `Part of #123` | the issue stays open |
| is related work or a follow-up | `Refs #123` or `Related to #123` | the issue stays open |

Things that trip people up:

- **Only the description counts.** GitHub closes an issue only when a closing
  keyword sits directly before the number in the PR description. A number in
  the PR title, or a passing mention like "builds on #123", links nothing.
- **One keyword per issue.** `Closes #1, closes #2` closes both;
  `Closes #1, #2` closes only #1.
- **Comments and code do not count.** A link inside an HTML comment
  (`<!-- -->`) or a code span is ignored, by GitHub and by the check. The
  template's examples live in a comment for that reason, so an unedited
  template fails.
- **Branch names are checked.** If the branch name contains an issue number
  (`issue-123-...`, `github-issue-123-...`, `feature-request-123-...`), the
  description must link that issue, with `Refs` if the PR does not resolve it.
- **No issue yet?** Open one first. Only bot-authored PRs (version bumps,
  Dependabot) are exempt.

## Screenshots for UI Changes

Every PR that changes anything a user can see must show the change in
screenshots in its description. Reviewers judge UI work from the images, and
the images record what shipped long after the branch is gone.

### What counts as a UI change

A PR needs screenshots when it changes files in any of these places:

| Area | Paths |
| --- | --- |
| Feature screens, widgets and their providers | `lib/**/presentation/` |
| Shared widgets, theme and icons | `lib/shared/widgets/`, `lib/core/theme/`, `lib/core/ui/`, `lib/core/icons/` |
| Platform UI resources | launch screens, app icons and window chrome under `android/`, `ios/`, `macos/`, `windows/`, `linux/` |
| The browser's shell and what a browser may show | `web/` (the page, its manifest and icons), `lib/core/platform/device_capabilities*.dart` (which features each device offers) |

When in doubt, include a screenshot.

### What to capture

- **Before and after**, side by side or one after the other, for anything that
  changed. A new screen needs only the after.
- **Light and dark mode** when the change touches colours, tints or contrast.
- **Phone and desktop widths** when the change touches layout. Submersion
  switches between single-pane and master-detail layouts by width, so a change
  that looks right on one can break on the other.
- **The platform it affects**, when the change is platform-specific.
- **Realistic data.** Use a dive with a profile, tanks and a site rather than an
  empty record, and test with the units that make the change visible (metric
  and imperial when the change displays units).

### How to add them

In the browser, drag the images into the PR description on github.com. GitHub
hosts them and puts the Markdown in for you.

`gh` and the REST API cannot upload images, so a PR opened from the command line
attaches them through a secret gist instead. Each author keeps one gist for this
project and starts a numbered next one only when it is nearly full:

1. Find your gist described `PR screenshots: submersion-app/submersion` with
   `gh gist list --limit 1000`. If there are several, take the highest-numbered
   one. If there is none, `gh gist create` a short text file and give it that
   description. Check that the gist has room for your images (see below).
2. `gh gist clone` it. A gist has no folders, so name the images
   `<pr>-<nn>-<screen>-<state>.png`. Copy them in, commit and push.
3. Embed them in the description with raw URLs pinned to that commit:
   `https://gist.githubusercontent.com/<owner>/<gist id>/raw/<commit>/<file>`

Deleting the gist breaks the images in every PR that links it, so keep it. Treat
a PR as not ready for review until its screenshots are there.

The gist API lists at most 300 files of a gist; past that it silently returns
only the first 300 and nothing warns you. Before adding images, count the files
in your gist (`gh api gists/<gist id> --jq '.files | length'`). If the new ones
would take it past 280, start the next gist instead and describe it with a
running number, `PR screenshots: submersion-app/submersion (2)`, and so on.
Upload to the highest-numbered gist. Keep the full ones: earlier PRs still link
them.

A filled-out section looks like this:

```markdown
## Screenshots

| Before | After |
| --- | --- |
| ![before](https://github.com/user-attachments/assets/...) | ![after](https://github.com/user-attachments/assets/...) |

Dark mode:

![after, dark](https://github.com/user-attachments/assets/...)
```

### No visible change

Some PRs touch UI paths without changing what anyone sees: a refactor, a
provider rewrite, a renamed widget. Tick the template's **No visible UI
change** box and say in the Summary why nothing looks different. A reviewer who
disagrees will ask for screenshots.

A PR that touches none of those paths deletes the Screenshots section.

## The browser check

The web app is the same code as the installed apps, built for a browser.
CI proves that it compiles (`test/architecture/` keeps native-only imports
and `dart:io`'s `Platform` out of shared code) and that its first run,
sync round trip, restore and sample logbook work in Firefox and WebKit. It
cannot prove that a new feature behaves there, so the template's
**Browser** section asks.

Most PRs tick the first box. A change with a device-only part ticks each
line it covers:

- **Hardware, local files or background work.** A browser has no
  Bluetooth, USB, NFC, camera, file paths or background tasks. Add a field
  to `DeviceCapabilities`, set it false in `DeviceCapabilities.web`, and
  hide the feature behind it. A screen with its own route also goes in
  `webUnavailableRoutePrefixes` (or `webUnavailableSections` for a
  `?selected=` section), so a link to it explains itself instead of
  failing.
- **Plugins and files.** A plugin with no web implementation, or code that
  uses `dart:io` files or `path_provider` behind a shared seam, still
  builds and then fails when a browser runs it.
- **Media writes.** Media is read-only in a browser, so anything that
  writes media, or a synced row about media, checks `mediaAttach`.
- **Swapping or wiping the database.** Browser tabs share one database, so
  the step runs under `SyncCoordinator.joinAcrossTabs`, which no tab's sync
  runs beside.
- **Opened in a browser.** When the change shows on a screen a browser
  reaches, build with `scripts/web/build_web.sh`, serve with
  `python3 scripts/web/serve_bundle.py --dir build/web --port 8080` and
  look.

[docs/developer/web.md](../developer/web.md#platform-seams) explains the
seams behind each line.

## PR Best Practices

### Keep PRs Small

- Focus on one thing
- Easier to review
- Faster to merge

### Write Good Descriptions

- Explain what and why
- Include context
- Link the issue with `Closes #N` or `Refs #N` (see [Linking Issues](#linking-issues))

### Add Screenshots

Required for every UI change. See
[Screenshots for UI Changes](#screenshots-for-ui-changes) for what counts and
what to capture.

### Respond to Feedback

- Address all comments
- Ask for clarification if needed
- Make requested changes promptly

### Merge Main Only for a Conflict

Do not merge or rebase `main` into your branch to keep it current. Do it only
when GitHub reports a conflict, or when your change needs something that has
just landed on `main`.

- **It adds no coverage.** CI never tests your branch alone: every run tests
  the merge of your branch into the current `main`. A branch that is behind
  `main` is tested against the newest `main` on its next push anyway.
- **It is not needed to merge.** A pull request does not have to be up to date
  with `main`, only free of conflicts.
- **It costs everyone else.** Each push starts a full pipeline of about 27
  jobs, and the iOS and macOS builds share a small pool of runners. Several
  branches merging `main` at once have kept every other pull request's builds
  queued for close to an hour.

This applies to automation too. If an agent or a script keeps your branches
current, set it to act only when a pull request shows a conflict, and not on
every merge to `main`.

CI skips the iOS, macOS and Windows builds for a push that only merges `main`
into a commit whose builds already passed, so such a push usually takes no
macOS runner. It still runs every other job. The builds do run when:

- `main` has changed something only they compile since that commit was built:
  `ios/`, `macos/`, `windows/`, `pubspec.yaml`, `pubspec.lock`, a plugin under
  `packages/`, assets, shaders, build scripts or the workflows. Changes to
  Dart sources, tests and docs do not count, because analyze, the tests and
  the Android, Linux and web builds check the same combination.
- the pull request changes code the macOS integration tests cover.
- the merge needed a conflict resolved or carries a hand edit.
- `[full-ci]` is in a commit message or the pull request title.

When the builds are skipped, the build artifacts comment keeps the macOS and
Windows downloads from the commit that was built, marked with that commit.

## Review Process

### Two Reviews Before Ready for Review

Two different AI models review every PR before it is marked Ready for Review.
One model alone misses too much.

1. **Open the PR as a draft.** A draft means: this is being worked on and has
   not been fully checked yet.
2. **Run both reviews.** The first with the `submersion-review` skill, the
   second with Copilot or Codex.
3. **Fix the findings.** Everything rated P1 or P2 (Critical or Medium in the
   skill) has to be fixed. If a finding is wrong, explain why in the PR. Minor
   points (Low) are optional.
4. **Repeat** until both reviews find only minor points.
5. **Mark the PR Ready for Review** once CI is green as well. This means: as
   far as you can tell, the PR can be merged.

The maintainer then does one last review, fixes anything it finds, and merges.

If you do not have access to one of these tools, say so in the PR. The
maintainer then runs the missing reviews.

### Who Fixes the Findings

- **Someone is assigned:** that person fixes them. Nobody else changes the PR,
  so no work is done twice.
- **Nobody is assigned:** the maintainer takes over.

To hand a PR over, remove your assignment or assign the maintainer. Nobody is
obliged to spend time or quota on a PR.

### What Reviewers Look For

| Area | Checks |
|------|--------|
| **Code Quality** | Clean, readable, follows conventions |
| **Testing** | Adequate coverage, tests pass |
| **Documentation** | Updated if needed |
| **Performance** | No obvious bottlenecks |
| **Security** | No vulnerabilities introduced |

### Review Timeline

- Initial review: 1-3 days
- Follow-up reviews: 1-2 days
- Complex PRs may take longer

### Addressing Feedback

```bash
# Make changes based on feedback
git add .
git commit -m "fix: address review feedback"
git push origin feature/your-feature
```

## After Merge

### Clean Up

```bash
# Switch to main
git checkout main

# Delete local branch
git branch -d feature/your-feature

# Update from upstream
git pull upstream main
```

### Celebrate

Your contribution is now part of Submersion!

## Types of PRs

### Bug Fixes

```markdown
## Related Issue
Closes #123

## Description
Fixes incorrect depth unit conversion when switching between metric and imperial.

## Root Cause
The conversion factor was inverted in `depth_converter.dart`.

## Solution
Corrected the conversion factor from 3.28084 to 0.3048 for feet to meters.

## Testing
- Added unit tests for both conversion directions
- Manually verified in settings page
```

### New Features

```markdown
## Related Issue
Closes #456

## Description
Adds a nitrox calculator to the tools section.

## Changes Made
- Created NitroxCalculatorPage widget
- Added calculateBestMix method to GasMix entity
- Added route in app_router.dart
- Added unit tests for calculations

## Screenshots
[Include screenshots of the new UI]

## Documentation
- Updated tools section in user guide
```

### Refactoring

```markdown
## Related Issue
Refs #789

## Description
Refactors dive repository to use a base repository class.

## Motivation
Reduces code duplication across repositories.

## Changes
- Created BaseRepository with common CRUD methods
- Updated DiveRepository to extend BaseRepository
- No functional changes

## Testing
All existing tests pass without modification.
```

## Common Issues

### Merge Conflicts

A conflict is the one reason to bring `main` into your branch; see
[Merge Main Only for a Conflict](#merge-main-only-for-a-conflict).

```bash
# Fetch latest from upstream
git fetch upstream

# Rebase on main
git rebase upstream/main

# Resolve conflicts, then continue
git add .
git rebase --continue

# Force push (only for your branch!)
git push origin feature/your-feature --force
```

### Failed CI Checks

1. Check the CI logs
2. Run tests locally: `flutter test`
3. Run analyzer: `flutter analyze`
4. Fix issues and push again

If a job failed for a reason that has nothing to do with your change (a
runner that timed out downloading an action, a simulator that hung before
the tests started), comment `/rerun-failed` on the pull request instead of
pushing an empty commit. It re-runs only the failed jobs on the latest
commit and replies with what it re-ran. The pull request's author and
anyone with triage access can use it. Each failed run can be re-run up to
three times, and re-runs started from the Actions page count too.

### Stale PRs

PRs inactive for 30+ days may be closed. To reopen:

1. Rebase on latest main
2. Resolve any conflicts
3. Comment that it's ready for review

## Special PRs

### Breaking Changes

- Clearly mark in PR title: `feat!: new dive format`
- Explain migration path
- Update all affected documentation

### Documentation Only

- Use `docs:` prefix
- No code changes required
- Can be merged quickly

### Dependency Updates

- Include changelog summary
- Note any breaking changes
- Test thoroughly

## Questions?

- Comment on the PR
- Ask in [discussions](https://github.com/submersion-app/submersion/discussions)
- Reference this guide

Thank you for contributing!
