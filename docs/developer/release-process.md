# Release Process

Submersion uses a two-channel release model: a green merge to `main` becomes
a **beta** automatically, and a **stable** release is a promotion of a beta
that soaked well: the identical artifacts, never a rebuild. The design history
lives in `docs/design/specs/2026-07-28-release-channels-design.md`; this page
is the operational guide for whoever runs the pipeline.

Two pages in the user guide cover the same ground from outside:

- [How Releases Work](../user/how-releases-work.md): the journey of a change,
  how long each platform takes and how often stable ships. Start there if you
  only want to know how and when.
- [Update Channels](../user/update-channels.md): joining and leaving the beta.

## The pipeline at a glance

```
merge PR to main
  -> CI/CD (ci.yaml)                       tests, analyze, all-platform smoke
  -> Beta (beta.yml, on CI success)        signed builds via build-all.yml
       -> beta-builds release              dmg/exe/tar.gz/deb/rpm/apk/aab/ipa/pkg/Web.zip
          + appcast-beta.xml               Sparkle beta feed
       -> TestFlight                       iOS + macOS, "Public Beta" group
       -> Play internal testing            every beta, no review wait
          -> open + closed testing         a copy, at most once per cooldown
       -> beta.web.submersion.app          the release's own Web.zip

promote (workflow_dispatch, manual)
  -> Promote Beta (promote.yml)            copies the chosen beta's artifacts
       -> main-repo tag + stable release   + appcast.xml entry (stored sig)
       -> Play: testing -> production      identical AAB, every user at once
       -> App Store: submit existing build, releases on approval
       -> web.submersion.app               the release's own Web.zip
       -> container image                  ghcr.io/submersion-app/submersion-web
       -> version-bump PR                  auto-merges; opens the next train
```

## Versioning

- Marketing version comes from `pubspec.yaml` (bumped only by the post-
  promotion bump PR, via `scripts/release/bump_version.sh`).
- Build number is the commit count on `main`, injected at build time; a
  beta identifies as e.g. `1.7.2 (4977)`, tagged `v1.7.2.4977`.
- There is no `-beta` suffix anywhere in a binary: channel identity lives in
  where a build is published, which is what lets stable ship the exact bytes
  testers ran.
- A beta's tag exists only in `submersion-app/beta-builds`, and its
  `metadata.json` records the commit it was built from. This repository gets
  its tag at promotion, on that commit.

## Day to day: nothing

Merging a PR is releasing to beta. `beta.yml` starts when a CI/CD run on
`main` succeeds, builds the exact CI-validated commit, and publishes
everywhere. There is nothing to remember per merge.

Only a push to this repository's `main` starts one. A CI/CD run for a pull
request, or from a fork, is refused even when its branch is named `main`:
the run shows as skipped and raises nothing. `precheck` then confirms the
commit is one `main` contains before anything builds, and fails the run if
it is not.

Two things shape what a beta contains:

- **Merges that land close together ship as one beta.** CI/CD on `main` never
  cancels a run that has started, but it keeps only one waiting, so a newer
  push replaces a run that has not begun. A newer Beta run also cancels an
  older one's build. Nothing is lost: each beta builds the newest commit,
  which holds everything before it. Once a lane starts talking to a store it
  is never cancelled; the next run's lane queues behind it.
- **A beta is all or nothing.** Every publish lane needs the whole
  `build-all.yml` call, so one failed platform build, or a failed Linux
  package check, publishes nothing anywhere.

### Guards that can stop a beta

All five run in the `precheck` job, within seconds.

| Guard | What the run does | Meaning | Fix |
|---|---|---|---|
| Train closed | Fails | `pubspec` marketing version already has a stable tag | Land the version bump (normally the auto-merged bump PR from promotion) |
| Build number > 65535 | Fails | Windows `VersionInfoVersion` parts are 16-bit | Requires a new numbering scheme. About four years away at the late-2026 rate of some 36 builds a day |
| Nothing shippable | Skips every job | Every file changed since the last beta is inert (below) | Nothing to do; by design |
| Already published | Skips every job | HEAD is the same commit as the newest beta | Nothing to do; a rerun, not a failure |
| Behind the newest beta | Skips every job | HEAD is a commit the newest beta already contains: an older CI/CD run that was re-run and finished late | Nothing to do; the newer beta holds that commit |

A failed run raises the rolling Beta failure issue. A skipped one raises
nothing and shows as skipped in the Actions list.

"Inert" means every changed file is one of: anything under `.github/` except
`.github/flutter-version.txt` and the `.github/actions/setup-flutter/` action,
any `*.md`, anything under `docs/` or `hooks/`, `LICENSE*`, `.gitignore`,
`.gitattributes`, `.editorconfig`, or an image (`png`, `jpg`, `jpeg`, `gif`,
`svg`, `webp`, `ico`) wherever it sits. The `changes` job in `ci.yaml` holds
the same list, and the two are edited together. Three consequences are easy
to miss:

- A change to image files alone, bundled assets and platform icons included,
  makes no beta. It ships with the next change to anything else.
- A change to `scripts/`, `test/` or `tool/` alone does make one.
- A moved file counts under its old path as well as its new one, so moving
  code into `docs/` still makes a beta.

### Running Beta by hand

Actions > Beta > Run workflow starts a run with no CI gate; the five guards
still apply. Its one input, `skip-publish`, runs the full signed and notarized
build, leaves the artifacts on the run for 5 days, and skips the beta-builds
release, both TestFlight jobs, Play and the web deploy.

Two hazards:

- `skip-publish` is off by default, and the run builds whatever ref it was
  started on. Dispatching from a branch with it off publishes that branch to
  every beta channel. Tick it unless the ref is `main`.
- A manual run shares the `beta-build` concurrency group with the automatic
  ones, so it cancels a beta build in flight, and the next merge cancels it.

## Promoting a beta to stable

Pick the newest beta that soaked without incident (the
[beta-builds releases](https://github.com/submersion-app/beta-builds/releases)
list, newest first; betas are pruned to the newest 30). Disqualifying issues
get the `beta-blocker` label, which hard-blocks promotion until closed.

There is no minimum soak time. The call is the maintainer's: enough has
accumulated to be worth a release, the newest beta has been with testers
without a serious report, and no `beta-blocker` issue is open.

Two limits on which build to pick:

- **It must still be on a Play testing track.** Open testing holds the last
  build copied there and internal testing holds the newest beta, so those two
  are the only builds `promote-play` can move to production (see
  [Play Store state](#play-store-state)). Any other build publishes the GitHub
  release and submits to Apple, then fails the Play leg.
- **It should be newer than the current stable.** Nothing checks the order,
  and the promoted release is marked Latest, which is what the stable update
  feed follows.

Then either:

- **CLI:** `./scripts/release/promote.sh 4977` (or `--latest`); options
  `--rollout 0.2`, `--bump minor`. Run `--help` for details.
- **Web:** Actions > Promote Beta > Run workflow, same inputs.

What the workflow does: verifies the beta (checksums, blockers, source
commit on `main`), creates the stable tag on that commit and publishes the
stable GitHub release, marked Latest, with the copied artifacts and an
`appcast.xml` entry built from the Sparkle signature stored at beta-build
time, promotes the identical AAB from the Play testing track to production,
submits the existing TestFlight builds for App Review, opens the version-bump
PR (auto-merges on green CI), deploys the web app, and publishes its
[container image](web-site-setup.md#the-container-image).

Promotions queue: one runs at a time and none is cancelled.

The jobs after the release are independent: a partial failure opens a
tracking issue (`notify-failures`, titled "Promotion of build N partially
failed"). To redo a failed leg, fix the cause and dispatch the same promotion
again: every job skips the work already done (see
[Troubleshooting](#troubleshooting)). The web deploy and the container image
can also be run alone, from the Deploy Web App and Publish Web Image
workflows.

### After promoting

Usually nothing. iOS and macOS carry `automatic_release: true`, so both go
live on their own once Apple approves (~24-48h); the bump PR merges itself,
and the next merge to `main` starts the next beta train.

Four things still want a human:

- **A rejection.** Auto-release only covers the approved path. A rejected
  version sits in App Store Connect until someone addresses it. If the
  rejection is a misunderstanding rather than a defect (1.7.4 and 1.7.5 were
  both flagged under 5.1.1(v) because the first-launch "Create Your Profile"
  step reads as account creation), reply in the Resolution Center thread and
  do **not** re-run promote: the submission is still open, Apple approves
  from the reply, and promote would cancel that submission and start over.
  The standing explanation Apple reads before every review lives in
  `ios/fastlane/metadata/review_information/notes.txt` (macOS has an
  identical copy; `scripts/release/app_review_notes_test.sh` enforces
  that). Update it whenever a reviewer needs context a reply had to supply.
- **A bad build.** There is no staged rollout to halt and no rollback once a
  version is live. Recovering means pulling it and shipping a fix through
  another review cycle. If that risk ever outweighs the convenience, set
  `phased_release: true` in `ios/fastlane/Fastfile` for a haltable 7-day iOS
  rollout, or put `automatic_release` back to `false` in both Fastfiles.
- **A skipped App Store submission.** App Store Connect takes one submission
  at a time. If Apple is still reviewing the previous version when a promotion
  runs, `submit_existing` logs the reason and skips, and the job stays green.
  That version reaches the App Store only if the same promotion is dispatched
  again once the earlier review has cleared. A rejected version does not
  block: the lane resubmits over it.
- **The announcement.** `docs/releases/v<tag>.md` is written by hand and
  merged in an ordinary PR (see [Release notes](#release-notes)).

## Release notes

Five texts describe a release. Four are generated; one is written by hand.

| Text | Where it shows | How it is made |
|---|---|---|
| Beta notes | The beta-builds release, TestFlight "What to Test", Play testing and the beta update dialog | `beta_release_notes.sh`, once per beta in `precheck`: what changed since the previous beta, then a cumulative section since the last stable release. The TestFlight copy is capped at 4000 characters and the Play copy at 500 |
| Stable release body | The GitHub release page and the Sparkle update dialog | `generate_changelog.sh --notes-only`, at promotion: every commit since the previous tag, grouped by type, with the credits described below |
| App Store "What's New" | Both App Store listings | The release body through `sanitize_apple_store_notes.py`, then cut to 3900 characters (Apple's limit is 4000) |
| Play production notes | The Play listing | Promotion writes none. The build moves to production as a copy of its testing release |
| Announcement | `docs/releases/v<tag>.md` | By hand, after promotion, in an ordinary PR |

A release body runs far past that App Store limit (1.8.9's was over 27,000
characters), so "What's New" is in practice the top of the Features list.

`CHANGELOG.md` is not one of these texts. Only `generate_changelog.sh` without
`--notes-only` writes it, and only the legacy `release.sh` calls it that way,
so its newest entry is 1.7.1 (2026-07-30). The GitHub release pages are the
record of what changed since.

## Contributor credits

The stable release body credits work as it goes. `generate_changelog.sh`
attributes every bullet to the person who wrote it and the PR that merged it
(`- fixed a thing by @octocat in #42`), and closes with a **New Contributors**
section naming anyone whose first commit to the repository landed in this
release. Nothing to run by hand: `promote.yml` generates it.

Where the authorship comes from, in `scripts/release/contributors.sh`:

- **PR numbers come from git alone.** A merge commit records
  `Merge pull request #N`, and its second parent names the commits that PR
  contributed. A squash-merged commit carries `(#N)` in its subject instead.
  Either way no network is involved.
- **GitHub logins come from the API.** Git records a name and an email, never
  a login, so an @mention that actually notifies someone has to be looked up
  through `repos/.../compare`. First contributions are a second lookup per
  contributor.

Credits never block a release. If the API is unavailable the script falls back
to logins derived from `@users.noreply.github.com` commit emails, and where
even that fails the bullet simply renders without a name. First contributions
are only ever claimed from the API, because announcing someone as a first-time
contributor when they are not is worse than saying nothing. Bots are never
credited and never announced.

Two consumers treat the credits differently, from the same source:

- The **Sparkle update dialog** and the GitHub release page show them in full.
- The **App Store "What's New"** does not.
  `sanitize_apple_store_notes.py` strips the handles, the PR numbers and the
  whole New Contributors section, because `promote.yml` derives that field
  from the published release body and an @handle is not a name.

Pass `--no-attribution` to `generate_changelog.sh` to reproduce the older,
uncredited body.

**In the announcement, too.** Every `docs/releases/v<version>.md` since 1.7.4
carries a `## 🙏 Contributors` section thanking the release's contributors by handle,
with first-time contributors called out. Take the list from the generated
release body rather than reconstructing it. It sits just above the Download
section that closes each announcement since 1.7.7.

The emoji is deliberate and local to these files. `docs/releases/*.md` are
ScubaBoard posts rather than developer documentation, and every section
heading in them carries one (`## ✨ New and improved`, `## 🐞 Bug fixes`,
`## ⚠️ Upgrade notes`; announcements up to 1.7.1 also had an "Under the hood"
section). No other document under `docs/` does. A bare `## Contributors`
would be the odd heading out in its own file; the no-emoji rule in CLAUDE.md
governs everything except this format.

## How an update reaches an install

Which build a user runs decides how the next one finds them. The channel is
compiled in, with the `UPDATE_CHANNEL` define `build-all.yml` passes.

| Install | Stable | Beta |
|---|---|---|
| macOS DMG, Windows installer | Sparkle or WinSparkle reads `appcast.xml` from this repository's Latest release | `appcast-beta.xml` from the Latest release of beta-builds |
| Linux tarball, Android APK | The app asks the GitHub API for this repository's Latest release and takes the asset for its platform | The same, from beta-builds |
| Linux `.deb` and `.rpm` | The same check; the banner shows the package manager command instead of downloading | The same |
| Play bundle, App Store builds, web app | No in-app updater: the store or the site delivers | TestFlight, Play testing, or the beta site |

The app checks every 4 hours by default. Three things follow from this design:

- `appcast.xml` describes one release, and the stable feed is whichever
  release GitHub marks Latest. That is why promotion passes `--latest`.
- `appcast-beta.xml` is a superset: the beta's item first, then the stable
  feed's, so a device switched back to stable still walks forward onto the
  next stable release. If the stable feed cannot be fetched when a beta
  publishes, the beta feed goes out alone.
- The Linux tarball and Android APK installs find a release only through its
  `Linux.tar.gz` or `Android.apk` asset, which is part of what promotion's
  validation step checks.

## Play Store state

Google granted production access on 2026-09-22, so betas reach the open
`beta` track (by way of internal testing, below) and the `promote-play` leg
works. Before that they targeted the
closed `alpha` track, because open testing is gated behind production access
and a closed test with 12+ testers over 14 days is what earns it.

The track remains a single switch: `PLAY_BETA_TRACK` (default `beta` in
`android/fastlane/Fastfile`), so a one-off run can still target `alpha`
without a code change. That means a fastlane run from a checkout: `beta.yml`
passes neither `PLAY_BETA_TRACK` nor `PLAY_BETA_MIRROR_TRACK` to its Play
steps, so the pipeline always uses the defaults.

**Every beta goes to internal testing; open testing gets one on a cooldown.**
Every Play release on a reviewed track (open, closed, production) goes through
Google's review, and Google counts the review turnaround "from the last
submitted change to an app": a new release submitted while another is in
review sends the app to the back of the queue. With a beta per merge, often
several a day, 1.8.1 sat in review for days while open testers stayed on
8556 (#2887). So:

- The `upload_internal` lane uploads every beta to the **internal testing**
  track, which Play publishes without a review wait. It holds up to 100
  testers, added by email under Test and release > Internal testing.
- `scripts/release/play_beta_cooldown.py` then reads earlier Beta runs for the
  last successful "Promote to Play open testing" step. If that is older than
  the cooldown (or there is none), the `promote_beta` lane copies this build,
  notes included, from internal to open testing. Otherwise the step is
  skipped and the review in progress is left alone; the next merge after the
  cooldown ships the newest build. The notes carry a cumulative section since
  the last production release, so open testers who skip builds still see
  everything that changed.
- The cooldown is the `PLAY_OPEN_TESTING_COOLDOWN_HOURS` Actions variable,
  48 when unset. `0` copies every beta, the old behaviour. The check fails the
  job, rather than guessing, if it cannot read the run history.

**Closed testers get each open beta too.** Play makes closed testers eligible
for production and their closed track only, never open testing, so a beta
that went only to open testing would reach none of them. After the copy to
open testing, the `mirror_beta` lane copies the same release onto the closed
`alpha` track. Each copy is a copy of the release, not a second upload, since
Play takes each version code once.

Each runs as its own step in `beta.yml` for the same reason: a retry repeats
only that copy, never the upload. A failed copy turns the Play job red without
holding up TestFlight or the beta-builds release. `PLAY_BETA_MIRROR_TRACK`
overrides the mirror target, and an empty value switches the mirror off, in a
local fastlane run only.

**Production promotion** (`promote_to_production`, run by `promote.yml`) takes
the chosen build from open testing when it is there and from internal testing
otherwise. Each track holds only its newest beta, so an older build that has
since been replaced on both cannot be promoted.

`release.yml`'s legacy `upload` lane (manually pushed tags only; promoted tags
skip it) puts a draft on the internal track. The next beta replaces it, since
supply sets a track's releases to the one it uploads.

**Rollout fraction:** `play-rollout` on `promote.yml` defaults to `1.0`,
every user at once, and that is deliberate. A staged rollout needs enough
installs for the crash rate to mean anything, and at this install base a
fraction would delay releases while telling you very little.

The lever is there if a release ever warrants it: dispatch with a smaller
fraction, then dispatch again at a higher one. `promote_to_production` is
re-entrant.

The second dispatch runs the whole promotion again, checks included, so it
works only while the beta is still among the 30 kept in beta-builds, the build
is still on a Play testing track, and no `beta-blocker` issue has been opened
since.

## TestFlight

Each platform's TestFlight job has two steps, so a retry never uploads twice:

- **Upload binary to TestFlight** sends the build once and does not wait for
  Apple to process it. A build Apple already has counts as uploaded.
- **Distribute to Public Beta group** sends the processed build to the
  external testers, with the beta notes as "What to Test". It tries three
  times, a minute apart.

Apple meters Public Beta review submissions: macOS refuses the seventh in any
24 hours. That is not treated as a failure. The step passes with a "TestFlight
submission limit" warning, the build stays uploaded but undistributed, and the
next beta after the limit clears goes to testers by itself. To send the held
build instead:

```bash
cd macos && bundle exec fastlane distribute_testflight_beta app_version:X.Y.Z build_number:N
```

The warning prints the same command with the values filled in.

## Fastlane toolchain

Each platform pins fastlane in a committed `Gemfile.lock` (`ios/`, `macos/`,
`android/`), and the workflows install exactly that, on Ruby 3.4. Dependabot's
monthly bundler update covers all three directories, and
`scripts/checks/check_dependabot_gemfiles.py` fails CI if a Gemfile it cannot parse
or one outside those directories appears.

`ios/Gemfile` and `macos/Gemfile` also force activesupport 8.0.5.2 or a later
8.0.5 patch, a security fix (CVE-2026-126080) that no 7.2 release carries.
cocoapods-core pulls activesupport in, and its latest release, 1.17.0, still
requires a version below 8, so the Gemfiles replace that requirement with
Bundler's `override`. That needs Bundler 4.1 or later. CI installs the version
under `BUNDLED WITH`; if a local `bundle` stops with "Undefined local variable
or method `override'", install that same version with `gem install bundler -v`.
Once a cocoapods-core release allows activesupport 8.0
([CocoaPods/Core#790](https://github.com/CocoaPods/Core/pull/790) is merged but
unreleased), swap the override for a plain `gem "activesupport", ">= 8.0.5.2"`
and re-lock both directories (#4783).

The lanes run only after merge: the build lanes in `build-all.yml`, the upload
and promotion lanes in `beta.yml`, `promote.yml` and `release.yml`. So a pull
request that changes a platform's `Gemfile`, `Gemfile.lock` or
`fastlane/` folder runs the `Fastlane bundle` jobs in `ci.yaml`: each installs
that platform's bundle frozen, on the Ruby the lanes use and the runner the
upload lanes use (macos-15 for iOS and macOS, ubuntu-latest for Android), and
loads its Fastfile with `fastlane lanes`. That catches a lockfile that will not
install and a Fastfile the locked fastlane cannot parse. It does not run a
lane, so an option the new fastlane rejects at run time still first surfaces in
a beta. `scripts/checks/check_ruby_versions.py` fails CI when the workflows' setup-ruby
steps disagree on the Ruby version, so the check and the lanes cannot drift
apart.

To move Android to a newer fastlane:

```bash
cd android && bundle lock --update fastlane
```

Resolve on Ruby 3.4 where you can. A newer Ruby can pick a dependency that
needs it, and the Linux runners will then fail to install the bundle. Keep
`PLATFORMS` at `arm64-darwin`, `ruby` and `x86_64-linux`.

## Hotfix escape hatch

The primary hotfix path is fix-on-main, beta, promote quickly. If `main`
genuinely cannot ship, the legacy tag-driven `release.yml` still exists.
Expected to be rare, and it leaves more to a human than promotion does:

1. Branch from the last stable tag and cherry-pick the fix. A tag push runs
   the workflow files of the tagged commit, so check that the branch's
   `release.yml` names the `release` environment. Older tags, such as
   `v1.8.9.10361`, do not: cherry-pick the change that added it (issue #6037)
   as well, or every signing and store secret is empty and the web deploy is
   skipped.
2. Set the build number on that branch, in `pubspec.yaml`
   (`version: X.Y.Z+N`), to an `N` above every build already shipped. The tag
   does not set it: `release.yml` passes `build-all.yml` no build number, so
   the binaries and the appcast both take the `+N` from `pubspec.yaml`. On
   `main` that number is not kept current, because the beta pipeline overrides
   it at build time, so an untouched branch builds binaries numbered far below
   those already shipped: Play refuses them and Sparkle treats them as older.
3. Push a 4-segment tag, `vX.Y.Z.N`, with the same `N`.

`release.yml` then builds every platform, publishes the GitHub release with
its appcast, and deploys the web app and the container image. The stores get
uploads only:

- **App Store:** the `upload_only` lanes upload the iOS and macOS builds with
  no "What's New" and no submission. Submit each for review in App Store
  Connect.
- **Google Play:** the `upload` lane leaves a draft on the internal track.
  Finish the release in the Play Console.

Nothing on this path checks `beta-blocker` issues or opens a version-bump PR.
Bump `pubspec.yaml` on `main` by hand (`scripts/release/bump_version.sh`)
before the next beta, or the train-closed guard stops it.

## Dataset intake

Two scheduled workflows feed releases from outside the code. On Mondays,
`site-catalogue-release.yml` and `equipment-catalogue-release.yml` each open a
PR when their catalogue's own repository has a release newer than the one in
`assets/data/`. Once merged, that PR is an ordinary change: it ships in the
next beta and the next promotion. A PR opened this way starts no CI until it
is closed and reopened. [Datasets](datasets/README.md) has the schedule and
the intake runbooks.

## Troubleshooting

| Symptom | Cause | Action |
|---|---|---|
| Beta run fails in seconds with "already has a stable release" | Bump PR from the last promotion has not landed | Merge it (check CI ran; close/reopen kicks it if needed) |
| Play upload: `Precondition check failed` | Track not set up in Play Console | Check the track exists. The pipeline uses `beta` and mirrors to `alpha`; `PLAY_BETA_TRACK` changes that in a local fastlane run only |
| Play upload: "package name must be registered to your verified developer identity", although the Console lists it as Registered | One of the three keys Play checks is unregistered on Android developer verification: app signing (App integrity), upload (`android/upload-keystore.jks`), or internal app sharing (Test and release > Internal app sharing). The error never says which | Start a manual release on Open testing; its dialog prints the missing fingerprint. Register that key under Package names (Google-held keys verify without an APK), then discard the draft. The lane prints this hint itself (#2597) |
| Play upload: "Version code N has already been used" | Play already holds a bundle with that version code, from an upload that went through or one added by hand in the Play Console (for example while diagnosing a rejection), and never takes a version code twice | A re-run of that build can never pass. Let the next merge ship a new build number |
| Play upload: "Changes cannot be sent for review automatically. Please set the query parameter changesNotSentForReview to true" | The Play Console holds a change that must be sent for review by hand (a release, declaration or listing edit), so Play will not send an API edit for review on its own. supply's default would commit the edit as "not sent for review" and report success; every lane now turns that off, so the job fails instead | Open Publishing overview in the Play Console and send the pending changes for review, then re-run the job (nothing was committed, so the version code is unused). If a copy to open or closed testing was refused, do not re-run: the internal upload already used the version code, and the next beta copies its own build. Stable-release drafts (the `upload` lane) keep supply's rescue, since a draft is never sent for review. The lane prints this hint itself |
| TestFlight job slow (~10+ min) | External distribution waits for Apple build processing. The wait is in the distribute step; the upload step does not wait | Normal; 45-minute job timeout absorbs it |
| Open testers not getting new Play betas, every Play job green | Normal for up to `PLAY_OPEN_TESTING_COOLDOWN_HOURS` (48 by default): the job's "Promote to Play open testing" step is skipped inside the cooldown, and its notice says when the last copy ran. Past that, the copy is in Google's review (Publishing overview, "Changes in review") | Wait for the review. Do not remove changes from review: it restarts the turnaround. Internal testers have the newest build already (#2887) |
| Testers not seeing a new TestFlight build | First build of a new version train awaits Beta App Review | Normal; once per train, internal testers unaffected |
| Mac testers missing one beta, TestFlight job green with a "TestFlight submission limit" warning | Apple's daily limit on Public Beta submissions | Nothing; the next beta goes out. [TestFlight](#testflight) has the command to send the held build |
| Play upload: "Foreground Service permissions" | The Play Console's Foreground Service declaration needs answering, and it is reachable only from a release | Attach a bundle to a track release, choose Preview and confirm, then follow Go to declaration. The lane prints this hint itself |
| No beta after a merge, and the Beta run shows as skipped | The CI/CD run did not succeed, or `precheck` found nothing shippable, a commit already published, or one behind the newest beta | Read the `precheck` log. For a docs-only or image-only change it is by design |
| Promotion: "pruned or never built" | The build aged out of the newest-30 window | Promote a retained build instead |
| Promotion: Play leg fails, build "is on neither the 'beta' nor the 'internal' track" | A newer beta replaced the build on both testing tracks | That build cannot reach Play production. The GitHub release and the App Store submission from the same run stand; the next promotion brings Play back in step |
| A promoted version never reaches the App Store, promotion green | Apple was still reviewing the previous version, so `submit_existing` skipped | Dispatch the same promotion again once that review has cleared |
| Store upload leg failed after release published | Legs are independent | Fix the cause, then dispatch the SAME promotion again - it is re-entrant (existing release is verified by checksum and left untouched; a merged or already-open bump PR is skipped). Avoid GitHub's "re-run failed jobs": it replays the workflow definition pinned at the original run, without any fixes merged since |

## Pointers

- How and when releases happen, for everyone:
  [How Releases Work](../user/how-releases-work.md)
- Secrets (App Store, Play, Sparkle, `BETA_BUILDS_TOKEN`,
  `RELEASE_BOT_TOKEN`): `docs/developer/release-secrets-setup.md`
- The web site and the container image, including `WEB_DEPLOY_TOKEN`,
  deploying by hand and rolling back: `docs/developer/web-site-setup.md`
- Google Play production access and the Data safety declaration to
  reaffirm on each update: `docs/developer/play-production-access.md`
- App Privacy answers for App Store Connect:
  `docs/developer/app-store-privacy.md`
- The catalogues and other datasets: `docs/developer/datasets/README.md`
- Workflows:
  `.github/workflows/{build-all,beta,promote,release,deploy-web,publish-web-image}.yml`
- Scripts: `scripts/release/`. A beta runs `beta_release_notes.sh`,
  `generate_appcast_beta.sh`, `distribute_testflight_beta.sh` and
  `play_beta_cooldown.py`. A promotion is started with `promote.sh` and runs
  `generate_changelog.sh` (which calls `contributors.sh`),
  `generate_release_notes_html.sh`, `generate_appcast.sh`,
  `sanitize_apple_store_notes.py` and `bump_version.sh`. `release.sh`,
  `create_release.sh`, `status.sh` and `delete_release.sh` belong to the
  legacy tag path; `status.sh` follows `release.yml` runs only, so it cannot
  show a promotion
- Beta artifact host: `github.com/submersion-app/beta-builds`
