# Datasets Built Outside This Repository

Four datasets the app depends on are built and released by repositories of
their own. This section is the map: where each one is built, how a change
travels from its repository to a diver's device, what runs on a schedule,
and what a maintainer does when something needs attention.

Each repository documents its own pipeline. These pages do not repeat that;
they cover the chain between the repositories and the steps that happen in
this one, and link to the rest.

| Dataset | Repository | What it holds | Page |
| --- | --- | --- | --- |
| Firmware catalogue | [firmware-catalogue](https://github.com/submersion-app/firmware-catalogue) | The latest firmware of dive computers and other electronic gear | [Firmware catalogue](firmware-catalogue.md) |
| Site catalogue | [site-catalogue](https://github.com/submersion-app/site-catalogue) | The built-in dive sites, wrecks and reefs | [Site catalogue](site-catalogue.md) |
| Equipment catalogue | [equipment-catalogue](https://github.com/submersion-app/equipment-catalogue) | Gear models, their published specs and maker links | [Equipment catalogue](equipment-catalogue.md) |
| Bathymetry pack | [submersion-bathymetry-pack](https://github.com/submersion-app/submersion-bathymetry-pack) | Lake bed and shore elevation for the 3D lake map (the app calls it the lake pack) | [Bathymetry pack](bathymetry-pack.md) |

A fifth dataset, the marine life species pack, follows the same pattern and
is covered in [Species Identification](../species-identification.md).

## How a release reaches divers

There are two routes, and a dataset's route decides what its maintenance
looks like.

```text
Bundled       dataset repo release -> intake workflow opens a PR here
              -> review, merge -> next app release

Downloaded    dataset repo release -> each device fetches it, at most daily
```

| Dataset | Route | A release reaches divers |
| --- | --- | --- |
| Firmware catalogue | Downloaded only | Within about a day, with no app release |
| Site catalogue | Bundled only | With the next app release after its intake PR merges |
| Equipment catalogue | Both | Within about a day on devices that download; with the next app release everywhere else |
| Bathymetry pack | Downloaded only | Within about a day, with no app release |

Consequences worth keeping in mind:

- **On the bundled route, the intake PR is the review gate.** This
  repository's tests read the new file and fail a release the app cannot
  read, before it reaches a build.
- **On the downloaded route, a merge in the dataset's repository is the
  release to divers.** No app CI runs in between. The only checks are that
  repository's own, plus the app refusing a file it cannot read and keeping
  its last good copy.
- **The web build downloads nothing.** GitHub's release downloads send no
  CORS header, so the browser build has the bundled site and equipment
  catalogues and no firmware catalogue or bathymetry pack.
- **All downloads are plain GETs of public files**, with no query string and
  nothing about the diver. Releases are public, so no credential crosses
  repositories: neither the four dataset repositories nor the intake
  workflows here use a secret beyond GitHub's built-in token.

## What runs on a schedule

Times are UTC. GitHub starts scheduled runs late, sometimes by hours.

| When | Where | Workflow | What it does |
| --- | --- | --- | --- |
| Daily, 05:23 | firmware-catalogue | `watch.yml` | Reads maker pages; opens a PR for each new version, or an issue for a page it cannot read |
| 1st of the month, 06:00 | site-catalogue | `refresh.yml` | Fetches every source, publishes a snapshot set, rebuilds the catalogue and opens a PR |
| Mondays, 07:00 | this repository | `site-catalogue-release.yml` | Opens an intake PR when the site catalogue has a newer release |
| Mondays, 07:30 | this repository | `equipment-catalogue-release.yml` | Opens an intake PR when the equipment catalogue has a newer release |
| Mondays, 08:00 | this repository | `site-catalogue-source-watch.yml` | Opens or updates an issue when the OpenCaves list page changes |
| Mondays, 09:00 | this repository | `catalogue-contract-drift.yml` | Compares the files shared with the equipment and firmware catalogues, and keeps one issue open while they differ |

Nothing is scheduled for the bathymetry pack: its lakes are built on a
maintainer's machine and its releases are started by hand.

Releases themselves:

| Dataset | A release is published when |
| --- | --- |
| Firmware catalogue | A change to `data/` reaches `main` (automatic) |
| Equipment catalogue | A change to `data/` reaches `main` (automatic) |
| Site catalogue | Someone runs its **Release** workflow |
| Bathymetry pack | Someone runs its **Release** workflow |

All four tag releases by date: `YYYY.MM.DD`, then `.2`, `.3` for more on the
same day.

## What needs a person

| When this happens | Do this |
| --- | --- |
| The firmware watcher opens a PR | [Review a watcher PR](firmware-catalogue.md#reviewing-a-watcher-pr) |
| The firmware watcher opens an issue | [A maker page stops reading](firmware-catalogue.md#a-maker-page-stops-reading) |
| The monthly site refresh opens a PR or an issue | [The monthly refresh](site-catalogue.md#the-monthly-refresh) |
| Site catalogue changes are ready to ship | [Cut a site catalogue release](site-catalogue.md#cutting-a-release) |
| An intake PR appears here on a Monday | [Site intake](site-catalogue.md#taking-a-release-into-the-app) or [equipment intake](equipment-catalogue.md#taking-a-release-into-the-app) |
| An `opencaves-source-watch` issue opens here | [The OpenCaves watch](site-catalogue.md#the-opencaves-watch) |
| A `catalogue-contract-drift` issue opens here | [Shared contracts](#shared-contracts): make the copy it names |
| A diver suggests a gear model or a correction | [Suggestions from divers](equipment-catalogue.md#suggestions-from-divers) |
| An issue here asks for a brand's gear | [Adding gear](equipment-catalogue.md#adding-gear) |
| A lake is added, corrected or rebuilt | [Publishing lakes](bathymetry-pack.md#publishing-lakes) |
| A release turns out to be wrong | [Rolling back](#rolling-back) |
| The app gains an equipment type or a curated attribute | [Shared contracts](#shared-contracts) |

## PRs opened by a workflow start no CI

GitHub does not start workflows for a PR opened with the built-in token.
Every bot PR in these repositories is affected, and each handles it in its
own way:

- **Intake PRs here** (site and equipment): close the PR and reopen it. That
  starts CI. The PR body says so.
- **The firmware watcher** starts CI itself on each branch it pushes. If a
  watcher PR shows no finished run, start **CI** by hand on its branch from
  the Actions tab.
- **The site refresh** runs the tests and the catalogue checks inside the
  refresh job, before it opens the PR.

## Shared contracts

Each dataset has a format the app reads, and most share test files with the
app so that a change on either side fails a test. The copies are made by
hand, so the rule is: **the app changes first, and the same PR or the next
one carries the copy to the dataset's repository.**

A weekly job checks that the rule was followed.
`catalogue-contract-drift.yml` runs
`scripts/datasets/catalogue_contracts/catalogue_contract_drift.py`, which
compares the two samples, the attribute keys and the `EquipmentType` names
with the equipment and firmware catalogues' `main`. While anything differs
it keeps one issue open, labelled `catalogue-contract-drift`, that names
each difference and which side is ahead, and it closes the issue once the
files match. It is a schedule and not a PR check on purpose: an app PR is
rightly ahead until the catalogue copies it.

| Dataset | The app reads | Shared files | How they stay in step |
| --- | --- | --- | --- |
| Firmware | Format `1` (`FirmwareCatalogue.knownFormat`) | `test/fixtures/firmware_catalogue/sample.json` is the repository's `schema/sample.json`, byte for byte | The repository's tests pin the sample's hash. Its schema also lists the app's `EquipmentType` names |
| Equipment | Format `1` (`kSupportedEquipmentCatalogueFormat`) | `test/fixtures/equipment_catalogue/sample.json` and `attribute-keys.json` | Both sides pin the sample's SHA-256. The key list is exported from the app; see [the key round trip](equipment-catalogue.md#when-the-apps-attributes-change). Its schema lists the `EquipmentType` names too |
| Site | Format `2` or older (`kSupportedCatalogueFormat`) | `test/features/dive_sites/data/catalogue/contract/format.json` and `countries.json` | They arrive with each release, in the intake PR. `site_catalogue_contract_test.dart` fails a release the app cannot read |
| Bathymetry | Manifest schema `0` (`LakePackManifest.supportedSchemaVersions`) | None | The repository's `docs/format.md` is the contract; the app's tests use manifests written for them |

Two changes in the app always need a follow-up elsewhere:

- **A new `EquipmentType`:** add its name to `schema/format-1.schema.json`
  in both the firmware and the equipment catalogue. Until then neither
  catalogue can file a record under it.
- **A new or changed curated attribute:** run the key round trip for the
  equipment catalogue.

Every format follows the same compatibility rule: the app ignores keys it
does not know, so a new optional field needs no app release. A change that
older builds would misread needs a new format number, and builds that do not
know the number keep the copy they have.

## Rolling back

| Dataset | To take a release back | Reaches divers |
| --- | --- | --- |
| Firmware | Revert the data change (a new release publishes), or mark the earlier release Latest | Within about a day |
| Equipment | Revert the data change. Forward is the only direction that works; see [why](equipment-catalogue.md#rolling-back) | Within about a day |
| Site | Do not merge the intake PR. If it merged, take the earlier release with `allow_older` | Only an app release ever carried it |
| Bathymetry | Mark the earlier release Latest, then repeat the mirror | Within about a day |

Details are on each dataset's page.

## Trying a dataset before it is published

A development build can read a dataset from another address:

| Dataset | Build flag |
| --- | --- |
| Firmware | `--dart-define=FIRMWARE_CATALOGUE_URL=<url>` |
| Bathymetry | `--dart-define=LAKE_PACK_MANIFEST_URL=<url>` |
| Species pack | `--dart-define=SPECIES_PACK_MANIFEST_URL=<url>` |

The equipment catalogue has no such flag: put the file at
`assets/data/equipment_catalogue.json` in a working copy instead. The site
catalogue is bundled only, so the same applies to
`assets/data/site_catalogue.json` and its `.version`.

## Conventions the repositories share

- **Sources are the publisher's own.** A maker's page, an official register,
  an agency's data set. Never a retailer, a forum or a derived product, and
  never a guessed value.
- **Terms of use are the maintainer's decision**, made per source and
  recorded in the PR that adds it. A CAPTCHA, challenge page or login wall
  is never got around.
- **Licensed data keeps its credit and licence**, and the app shows them on
  its licence page or beside the data.
- **Python 3.14, standard library only**, in the three catalogues. The
  bathymetry pack uses Python 3.12 with pinned packages.
- **No dash used as punctuation** and **no mention of AI tooling** in any
  file, commit or PR of the three catalogues. Each one's `AGENTS.md` says
  so, and each has a `no_dashes` check.
- **Design records live here**, under `docs/design/specs/`, including the
  ones that describe the other repositories.
