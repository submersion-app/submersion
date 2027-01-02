# Release Process Documentation: Design

Date: 2026-12-31

## Intent

Anyone should be able to learn how a change becomes a release and when to
expect one, without reading the workflows. Today the maintainer runbook
(`docs/developer/release-process.md`) answers "how do I operate the pipeline"
and the user guide's Update Channels page answers "how do I join the beta".
Nothing answers "how and when do releases happen" for a contributor, a tester
or a curious diver, and the runbook has drifted from the workflows in places.

## Goals

- A short page for everyone that explains the journey of a change, how long
  each platform takes, how often stable ships and what decides it.
- A runbook that matches what `beta.yml`, `promote.yml`, `release.yml` and the
  release scripts do today.
- Each page links to the other, and the existing indexes lead to both.

## Non-goals

- Changing any workflow, script or app code. Stale comments and help text
  found in scripts are listed for follow-up, not fixed here.
- Restructuring the runbook into several pages. It stays one page.
- Documenting secrets, Play production access or the web site setup again.
  Those pages exist; the runbook links to them.

## Anti-goals

- A public promise of a release schedule. The page describes what has
  happened, not a commitment.
- An overview that repeats the runbook. A reader who only wants "how and
  when" must never meet fastlane troubleshooting.
- Numbers that no code or history supports. Every duration on either page
  traces to a workflow timeout, a script default, a comment that records an
  observation, or the tag history.

## Approaches considered

1. **Overview plus runbook (chosen).** A new page for everyone, the runbook
   refreshed and the two linked. Readers get the level of detail they came
   for; the cost is two pages to keep in step, held down by keeping every
   operational fact in the runbook only.
2. **Extend the runbook.** One page with a new opening section. Least work
   and one source of truth, but casual readers land in a long operational
   document that lives outside the published guide.
3. **Split the runbook into topic pages.** Most work, and the runbook is
   well under the 800-line limit, so the split solves no present problem.

## Decisions (made by the maintainer)

- **Location:** the overview is `docs/user/how-releases-work.md`, published
  at submersion.app/guide, in the sidebar beside Update Channels.
- **Cadence:** describe, do not promise. No fixed schedule; stable follows a
  beta that proved itself; recent stable releases have come one to three
  weeks apart (the ten 1.8.x releases: 1 to 19 days, about 11 on average).
  Update Channels' "every few weeks" is aligned to the same wording.
- **Promotion criteria:** maintainer judgement. Enough has accumulated, the
  newest beta has been with testers without a serious report, and no
  `beta-blocker` issue is open. No minimum soak time.
- **Microsoft Store and Snap Store:** neither is built or published. The
  sentence in Update Channels that mentions them is removed and the overview
  lists only what the workflows publish. The `msstore` and `snapstore` values
  of the `UpdateChannel` enum stay as they are; this change touches no code.

## The overview page

`docs/user/how-releases-work.md`, titled "How Releases Work", in the guide's
plain second-person voice, about 120 to 160 lines. Sections:

1. **Two channels, one build.** Every stable release is a beta build that
   proved itself: the identical files, never a rebuild.
2. **The journey of a change.** Numbered steps from a merged pull request
   to a stable release: automated checks, the beta build for every platform,
   publication to each beta channel, time with testers, promotion, store
   review, stable.
3. **When a beta reaches you.** A table by platform (GitHub downloads for
   macOS, Windows, Linux and the Android APK; TestFlight; Google Play; the
   beta web app) with what happens and roughly how long it takes, including
   the 48-hour Play open-testing cooldown and the app's 4-hour update check.
4. **When a stable release reaches you.** The same table for stable: GitHub
   downloads and the web app at promotion, Google Play and the App Store
   after each store's review.
5. **How often.** Betas follow merges, so several a week and often several
   a day; merges that land close together ship as one beta, and changes to
   documentation alone ship nothing. Stable as decided above.
6. **What decides a stable release.** As decided above, with the
   `beta-blocker` label explained.
7. **Reading a version number.** `1.8.9.10361` is the version plus the build
   number, and a build keeps the same number from beta to stable.
8. **Where to read what changed.** The GitHub release page, the update
   dialog, the store listing, and the announcements in `docs/releases/`.
9. **Where to watch.** Stable releases, beta builds and the open
   `beta-blocker` issues.
10. **When something goes wrong.** Fixes go to `main`, ship as a beta and
    are promoted quickly; a released version is never replaced in place.
11. **For maintainers.** A link to the runbook on GitHub.

## Runbook changes

Each item was reported by a read of the workflows and is checked against the
code again as it is written.

- Open with a link to the overview.
- Pipeline diagram: add the beta and stable web deploys and the container
  image, list `.deb`, `.rpm` and `Web.zip` among the artifacts, and drop
  "staged rollout" (the default is every user at once).
- "Every green merge becomes a beta": say that merges landing close together
  ship as one beta, and document the manual dispatch with its `skip-publish`
  input and the two hazards of dispatching from a branch.
- Guards table: two guards fail the run and two skip it quietly; define
  "nothing shippable" by the actual path filter, including that an
  image-only change ships nothing.
- State that the build is all or nothing: one failed platform publishes
  nothing anywhere.
- Promotion: the tag targets the beta's source commit; only a build still on
  a Play testing track can be promoted to production; the App Store leg
  skips with a green job when Apple still holds an earlier submission, which
  needs a later re-dispatch; resolve the contradiction between "re-run the
  failed leg" and "dispatch the same promotion again" in favour of the
  second, and note the web legs can run alone.
- New section, "Release notes": what is generated and what is written by
  hand (the GitHub release body, the App Store "What's New", the Play notes,
  the beta notes, the announcement in `docs/releases/`), and that
  `CHANGELOG.md` has not been written since 1.7.1 because only the legacy
  path writes it.
- Announcement format: correct the list of standard headings and which
  section ends the file.
- New section, "How an update reaches an install": which feed each platform
  reads and how often.
- Play: `PLAY_BETA_TRACK` and `PLAY_BETA_MIRROR_TRACK` reach only a local
  fastlane run, because `beta.yml` passes neither.
- TestFlight: upload and distribution are separate steps, and Apple's daily
  Public Beta submission limit leaves a build undistributed with a green job.
- Hotfix path: a hand-pushed tag does not set the build number, so the
  hotfix branch must set it in `pubspec.yaml`; list the store work that path
  leaves to a human.
- New short section on the weekly catalogue intake pull requests.
- Pointers: add `deploy-web.yml`, `publish-web-image.yml`, the scripts
  promotion runs, and `web-site-setup.md`.

## Other files

- `docs/user/_sidebar.md`: add the page after Update Channels.
- `docs/user/update-channels.md`: align the cadence wording, remove the
  store sentence, link to the new page.
- `docs/developer/README.md`: point the Release Process entry at both pages.

## Constraints

- `docs/user/` is flat and rendered by docsify; `check_docs_links.py` checks
  its links and anchors. Links out of the guide to repository files use full
  GitHub URLs.
- No emojis and no em-dashes in either page. The emoji headings the runbook
  quotes from the announcement format are existing text and stay.

## Left to the builder

- Exact wording, and whether the two timing tables are tables or lists once
  the content is in front of them.
- Whether `README.md`'s beta section gains a one-line link to the overview.

## Follow-ups outside this change

- `CHANGELOG.md` is frozen at 1.7.1: retire it, or have promotion write it.
- Stale text in `scripts/README.md` (`release.sh`), `bump_version.sh`'s
  printed next steps, `promote.sh --help` and the header of `release.yml`.
- The inert-path filters in `beta.yml` and `ci.yaml` have drifted apart.
