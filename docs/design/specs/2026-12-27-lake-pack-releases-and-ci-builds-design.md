# Lake pack: real releases and builds that need no one's machine

Date: 2026-12-27. Status: approved 2026-12-27. Repository:
`submersion-app/submersion-bathymetry-pack`. Companion to
[the site catalogue browser design](2026-12-27-site-catalogue-browser-design.md),
which needs the first dated release from here.

## Intent

The lake pack (1,954 lake archives, 5.2 GB) is published from one
contributor's machine into three GitHub pre-releases. Its only manifest is
overwritten in place. There is no review, history, release note or way back,
no CI and no tests, and the app has to name the `v0` pre-release because
`releases/latest` skips pre-releases.

Eric asked for "actual releases" and then for the most comprehensive and
robust way to provide them, and asked whether the build can be recreated
without that contributor. This design makes the repository and its CI the
only things anyone needs.

## What was found

- Three pre-releases, `v0` (635 archives), `v0-b` (523) and `v0-c` (796),
  split only because a release holds at most 1,000 assets. The manifest and
  five outline files sit in `v0`.
- Archive files are already immutable: changed bytes get a new file name
  (`<id>-r<n>.pmtiles`).
- `make_manifest.py` lists only the lakes whose archive and level file are in
  the local `build/<release>` folder, so adding one lake needs the folder
  that holds all of them. That folder exists on one machine.
- A trial on 2026-12-27 built Rotsee on macOS with Python 3.14 in about a
  minute. All 329 tiles, the header and the metadata equal the published
  `ch-rotsee-r3.pmtiles` byte for byte. Two bytes of the 5,166,942 differ:
  the operating-system byte of the two gzip headers (directory and
  metadata), 10 in the published file and 255 in the trial. Whether the
  platform or the Python version causes it was not determined.
  `make_manifest.py` compares file checksums, so those two bytes would give
  every lake a new revision.
- Only the Swiss fetch path was tried. The other ten build scripts were not.

## Goals

1. Dated, full, immutable releases that the app reads through
   `releases/latest`, each with notes saying what changed.
2. The repository is the source of truth: the catalogue of lakes is
   committed, reviewed and assembled into the manifest by a script.
3. Any machine reproduces a published archive byte for byte, and CI proves
   it on every change.
4. A lake can be added or updated without anyone's local build folder.
5. A lake can be built on a GitHub runner, with a record of what it was
   built from.
6. Every source's fetch path is exercised regularly, and a newer edition of
   a source is noticed.

## Non-goals

- Snapshots of the source data, and a mirror of the archives on object
  storage. Both are written up as one issue (stage 3) and not built.
- Rebuilding the published lakes. Their archives stay as they are.
- New sources or lakes.
- Changes to the fetch and convert scripts (`build_*.py`, `fetch_*.py`,
  `build_water.py`) beyond the archive writer's gzip byte and what the
  record of a build needs.

## Anti-goals

- No release may be published from a laptop around the checks.
- No step may give a published file name to different bytes.
- No archive that any published manifest names may be deleted.
- The pack must not end up with two sources of truth (a committed catalogue
  and a manifest still produced from a local folder).

## Constraints

- A release holds at most 1,000 assets; an asset at most 2 GiB.
- The archives total 5.2 GB; the largest is 272 MB. Source data for one
  large lake can pass 1 GB. A GitHub-hosted runner has about 14 GB of disk
  and a six-hour limit.
- Test builds of the app in use read `releases/download/v0/manifest.json`.
- The Mecklenburg-Vorpommern archives are CC BY-SA 3.0; every source's
  credit, licence and links must reach the manifest unchanged.
- A pull request opened with the built-in workflow token does not start CI
  until it is closed and reopened (as in the site catalogue).
- alpheios-one maintains the pipeline today and will have to work the new
  way. Telling them is Eric's.

## Approaches

1. **Dated pack releases over archive stores (chosen).** Small dated
   releases hold the manifest; the big files stay in store releases that
   never change.
2. Promote `v0` in place to a full release. No history, notes or rollback.
3. Move the archives to object storage. Costs hosting; deferred to stage 3.

For scope, three levels were offered: the release layer alone; the release
layer plus independence from the local build folder; and, when Eric asked
for the most robust way, three stages. **Eric chose stages 1 and 2**, with
stage 3 as an issue.

## Stage 1: releases that can be trusted

### The committed catalogue

- `catalogue/waters/<id>.json`: one file per lake, holding that lake's
  manifest entry plus two fields the manifest does not need: `contentSha256`
  (below) and, when known, `build` (stage 2).
- `catalogue/outlines/<id>.geojson`: that lake's outline feature.
- `catalogue/sources.json`: the sources, as the manifest lists them.

One file per lake keeps a change to one lake a small diff and lets two pull
requests add different lakes without a conflict. The first content is the
live `v0` manifest and `outlines-r7.geojson`, split by a script; the script's
round trip (split, assemble, compare with the originals) is a test. Filling
in `contentSha256` for the 1,954 published lakes takes one pass over all
5.2 GB of archives, because the digests GitHub reports are of the files, not
their content; that pass runs once, as a workflow or by hand.

### Archive stores

`v0`, `v0-b` and `v0-c` are the first three stores and take no more files.
From here on every upload is a store of its own: a pre-release created as a
draft, filled with that upload's archives (one lake, or a batch), published,
and never touched again. No store is ever marked Latest. A store is
recognised by its tag, so revision counting and the checker look across all
of them.

Writing each store once means no release is ever edited after it is
published, apart from the `v0` manifest below. That makes the design work
the same with GitHub's immutable releases switched on or off, and removes
the question of which store is "current" and when it is full.

### Reproducible archives

- The archive writer sets the operating-system byte of every gzip header in
  the file (root directory, leaf directories, metadata) to 10, the value in
  all published files.
- `contentSha256` is a checksum over an archive's tiles, header fields and
  metadata, independent of the gzip wrapper. A lake gets a new revision only
  when its content checksum changes.
- CI builds Rotsee on every pull request and fails unless the result equals
  the published file byte for byte.

### Assembling and checking

- An assemble step writes `manifest.json` (schema version 1: version 0
  without `prototype`, `release` set to the tag, `waters` a list sorted by
  id) and one `outlines.geojson` (features sorted by id) from the catalogue.
  Neither is committed. The app reads named fields only and ignores the
  rest, so `contentSha256` and `build` may stay in or be left out; they are
  left out. The schema allows the optional `countries` field of open issue
  #21; the rest of that issue is not part of this work.
- The first assembled outlines file orders its features differently from
  `outlines-r7`, so its checksum differs and each device downloads the
  outlines once more (13.7 MB). That already happens whenever a lake is
  added.
- `docs/manifest.schema.json` describes the manifest. The checker validates
  against it; the app keeps a sample manifest from the first dated release
  as a test fixture.
- The checker also requires: ids unique and well formed, bounding boxes
  sane, every source complete with https links, every lake's sources
  present, every archive URL a release asset of this repository in a known
  store, and, with a flag that needs the network, every archive present with
  the stated checksum. That last check downloads nothing: the GitHub API
  reports a digest for every asset.

### Releasing

- `release.yml`, started by hand: check with the network flag, assemble,
  write notes by comparing with the previous dated release (lakes added,
  updated and removed by country, new sources, totals), create the release
  as a draft holding `manifest.json` and `outlines.geojson`, then publish it
  as a full release marked Latest.
- A release needs a change: a lake, an outline or a source. A corrected
  outline alone is one, and the notes list it. With nothing changed the
  workflow stops with "nothing to release". (Amended after pull request C:
  the notes first compared lakes and sources only.)
- Tags are `YYYY.MM.DD`, then `.2`, `.3` within a day.
- Rolling back is marking the previous dated release Latest; the docs say
  so, and that a lake updated since then shows as outdated on devices that
  downloaded the newer copy. While the `v0` mirror is on, that is half of
  it: `v0/manifest.json` has to go back too, or test builds keep the
  release that was withdrawn. The workflow's `mirror_only` input rewrites
  the mirror from the release marked Latest, without cutting a release.
  (Amended after pull request C.)
- While test builds that read `v0` are in use, each release also replaces
  `v0/manifest.json` with the same manifest in schema version 0 form (with
  `prototype` as today), so those builds keep working and keep receiving
  lakes. It must stay version 0: today's app accepts nothing else and
  forgets its lake coverage on any other version. A workflow input turns the
  mirror off. The mirror's `release` field carries the dated tag, no longer
  `v0`; the app only stores it with a downloaded lake.
- The mirror is written after the dated release is published, and replacing
  a release file leaves its address empty for a moment. So the step retries,
  compares the uploaded file's SHA-256 with what it sent, and never repeats
  an upload that is already right. A release whose mirror step failed is
  repaired by running the workflow with `mirror_only`; the dated release
  itself is sound and is not cut again. (Amended after pull request C: this
  document had no answer for a mirror that fails after publishing.)
- Two more inputs came with the workflow: `dry_run`, which runs every step
  through a read-only wrapper and uploads the files it would publish, and
  `mirror_only`, above. The script publishes only inside GitHub Actions.

### Adding or updating a lake by hand

Build the lake with its existing build script, then one command takes the
build's output (archive, level file, outline) and writes the lake's
catalogue files, choosing the revision from the content checksum and the
assets already in the stores, and publishes the archive as a new store. The
outline comes from that lake's own grid file, which is in the cache right
after its build; no other lake's files are needed.
The change then goes in as a pull request. This replaces the manifest and
publish steps of `make_manifest.py` and `publish.py`, which are retired once
it exists; their revision and credit rules move with it.

Until that command exists (pull request D), a lake added after the first
dated release has no command at all: the archive is published by hand as a
new store with `gh`, and the catalogue files go in as a pull request. That
is an upload from a laptop, which the anti-goals rule out for releases; it
is accepted for this interval because a store names nothing until a
catalogue pull request passes the checker with the network flag, which CI
runs on every pull request and which compares the archive's digest with the
checksum the catalogue states. (Amended after pull request
C: this document gave no way to add a lake in that interval.) Landing D
soon after the first release closes it.

### Protection

These are repository settings, switched on by Eric and not by the
implementer:

- Protection of `main`, with the CI checks required.
- A tag ruleset that lets only the release and build workflows create
  release tags. Without it, "no release from a laptop" is a convention:
  anyone with the Maintain role can create a release or replace a file with
  `gh`.

  **Open, Eric's to decide** (amended after pull request C). As written,
  this cannot be switched on. A ruleset's bypass list takes repository
  roles, teams and GitHub Apps; pull request C's author found no entry in
  GitHub's documentation for a workflow's own token, so "Restrict
  creations" would stop the release workflow as well. Confirm that in the
  ruleset form before choosing. The choices:

  1. **Restrict updates and deletions only**, on the patterns `20*`,
     `store-*` and `v0*`. Needs no bypass. A published tag can then be
     neither moved nor removed, but anyone with the Maintain role can still
     create a new one from a laptop. This is what the release steps in the
     pack's `docs/releases.md` set up first.
  2. **Also restrict creations, with a GitHub App** on the bypass list, and
     the workflows creating tags with that App's token. This is the rule as
     first written. It costs an App to register and a private key kept as a
     repository secret.
  3. **Also restrict creations, with the admin role** on the bypass list.
     No App, but the workflows cannot create tags either: Eric would create
     each tag by hand, and the release script would have to be changed to
     publish onto a tag that already exists.
- Optionally, GitHub's immutable releases. The design does not depend on it.
  Before switching it on, confirm that releases published earlier stay
  editable, or switch the `v0` mirror off first: the mirror is the one step
  that edits a published release.

Workflows ask for write access themselves: the repository's default token
is read-only. Python is pinned to 3.12 in the workflows, the version the
published archives were built with.

## Stage 2: builds that need no one's machine

- **`build-water.yml`**, started by hand with one or more lake ids: runs
  each lake's build script on a runner with pinned Python and packages, runs
  the add command, publishes the archives as a new store and opens the
  catalogue pull request. A store published for a pull request that is never
  merged is harmless: nothing names it, and revision counting sees it.
- **A record of the build** in the lake's catalogue file (`build`): the
  pipeline commit, the Python and package versions, and for each source file
  its URL, checksum and edition date. Optional: the 1,954 lakes published
  before this have none until they are next built.
- **Source trials**: a scheduled workflow, also run when the pipeline
  changes, builds the smallest lake of each of the eleven sources and
  compares its content checksum with the published one. A difference or a
  failed fetch fails the run.
- **Edition watch**: a scheduled workflow compares each source's
  machine-readable edition date, where the source has one, with the
  catalogue and keeps one issue listing the lakes with a newer edition.
  For a lake with no record of its build, the date its archive was uploaded
  stands in: `sourceDatetime` is a survey date for most sources and empty
  for 337 lakes, so it cannot be the baseline. Sources without an edition
  date are named in the docs as watched by hand.
- A lake too large for a runner is built on a machine with the same
  commands and added by hand as above; the docs say which lakes those are
  once the trials show it.

## Stage 3: one issue, not built

Snapshots of the source data, and a mirror of the archives on object
storage with the manifest naming both places. The issue records what each
would protect against and what it would cost.

## Pull requests, in order

| | Contains | The app needs it |
| --- | --- | --- |
| A | Gzip byte, content checksum, first tests, `ci.yml` with the Rotsee check | yes |
| B | Catalogue files split from the live manifest, assemble, schema, checker | yes |
| C | Release script and workflow, docs | yes |
| | **Eric starts the first dated release** | yes |
| D | The add command; the old manifest and publish steps retired | no |
| E | `build-water.yml` and the record of a build | no |
| F | Source trials, edition watch, the stage 3 issue | no |

Each pull request links the app's issue for this feature with `Refs`
(opened once these designs are approved). Publishing a release and
starting a build are Eric's to trigger.

## Calls made in this document, not decided by Eric

- One file per lake and per outline in git (about 15 MB in all), with the
  manifest and the outlines file assembled at release time.
- `outlines.geojson` is attached to the dated release, not kept in a store.
- The gzip byte is written as 10, to match what is published.
- Schema version 1 is version 0 without `prototype`.
- Each release keeps `v0/manifest.json` in step until that is switched off
  (an earlier message said that file would be frozen).
- Every upload is a store of its own, written once; the three existing
  stores take no more files.
- GitHub's immutable releases are optional hardening, not a requirement.
- A tag ruleset is recommended to Eric; no audit job checks for releases
  made around the workflow. How far it can go is open: see Protection.
- The edition watch uses an archive's upload date where a lake has no build
  record.
- The first dated release makes each device download the outlines once
  more.
- `make_manifest.py` and `publish.py` are retired in pull request D, not
  kept beside the new command.
- An archive is uploaded before its catalogue pull request merges.
- Between the first dated release and pull request D, an archive is
  uploaded by hand (see Adding or updating a lake by hand).

## Left to the builder

- The names of the scripts and how the catalogue commands are grouped.
- The exact definition of the content checksum.
- Which test framework, and how the Rotsee check caches its downloads.
- How a build script reports the source files it read.
- How stores are named.
- How a lake id is mapped to its build script and that script's own id for
  the lake (several scripts take the publisher's ids, and the Azores script
  takes none).
- How the Danube source, whose survey file is fetched by hand today, is
  handled in the source trials.

## Risks

- **Runner limits.** Whether the largest lakes build on a hosted runner is
  unproven; the fallback is the hand path.
- **Ten untried sources.** A source trial may show a script that only runs
  on Windows or a server that refuses a runner; each such finding is fixed
  or documented in pull request F.
- **The gzip byte.** If leaf directories or another wrapper byte also vary
  by platform, the Rotsee check will not show it (Rotsee has no leaf
  directories). The source trials cover larger lakes.
- **Two maintainers, one new process.** Until pull request D lands, the old
  publish path still works and could overwrite `v0/manifest.json` from a
  local folder. Between the first dated release and D, lakes are added only
  through the catalogue, with the archive uploaded by hand.
- **The write path has not run.** Pull requests A to C were checked with a
  dry run; creating the draft, publishing it and replacing the `v0` manifest
  run for the first time in the first dated release. A dry run comes first,
  and `mirror_only` repairs a mirror that fails.
