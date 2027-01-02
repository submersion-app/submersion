# Site Catalogue

The built-in dive sites, wrecks and artificial reefs, built by
[submersion-app/site-catalogue](https://github.com/submersion-app/site-catalogue)
from OpenStreetMap, open wreck and reef registers, Wikidata, and sites
researched from published pages. The user guide describes what divers see in
[Dive Sites](../../user/dive-sites.md).

Part of [Datasets Built Outside This Repository](README.md).

| | |
| --- | --- |
| Published as | A dated release carrying `site_catalogue.json`, its `.version`, an open-only build, two metadata files and the format contract |
| The app ships | `assets/data/site_catalogue.json`, `site_catalogue.version`, `site_catalogue_njdep_metadata.xml`, `site_catalogue_md_dnr_metadata.xml` |
| Route | Bundled only. The app never downloads the catalogue |
| Format | `2` or older (`kSupportedCatalogueFormat` in `lib/features/dive_sites/data/catalogue/site_catalogue_parser.dart`) |
| Its own docs | The repository's `README.md` (building, licences), `LICENSE-DATA.md`, `research/README.md` (researched sites), `.agents/skills/research-sites/` (a research run) |
| Tracking issue | #4514 |

## How it is built

The pipeline fetches each source into a cache, merges them, and writes
`catalogue/`, which is committed. `catalogue/SNAPSHOTS` names the snapshot
set the committed catalogue was built from: a release tagged
`snapshots-YYYY-MM-DD` that holds every fetched source's raw download beside
its terms. Restoring that set and running the merge gives the committed
files byte for byte, and CI checks that on every PR.

Three kinds of change reach `catalogue/`:

- **The monthly refresh** fetches the registers again.
- **Research runs** add sites the registers do not list, each fact citing
  the pages behind it.
- **Curated and committed sources** (`curated/`, `sources/opencaves.json`)
  change by PR.

Five sources allow reuse only on their own terms and are kept apart from the
ODbL database. The release's open-only build leaves them out; the app ships
the full catalogue.

## How it reaches divers

```text
PR merged in site-catalogue
  -> someone runs its Release workflow        (dated release)
  -> this repository's intake workflow        (Mondays, or by hand)
  -> intake PR: close and reopen, review, merge
  -> next app release
  -> each device imports the new catalogue after it updates
```

`site_catalogue.version` is the SHA-256 of the JSON, not a tag. The importer
(`lib/features/dive_sites/data/catalogue/site_catalogue_importer.dart`)
stores it with `kSiteCatalogueImportRevision` and imports again when either
changes. If an import fails, the previous catalogue stays.

## Routine tasks

### The monthly refresh

`refresh.yml` runs on the 1st of each month and takes well over an hour. It
fetches every source, publishes the snapshot set, rebuilds the catalogue and
opens a PR on a `refresh/snapshots-<date>` branch.

1. Read the PR body. A source that failed, or returned fewer than half its
   usual rows, is reused from the previous set and named there. Decide
   whether that is a passing outage or a source that has changed.
2. The PR starts no CI of its own. The refresh job already ran the tests,
   the research checker and the rebuild check before opening it.
3. Merge it.

If the merge step stops because a researched or curated record would leave
the catalogue without a withdrawal, the job opens an issue titled
"Register refresh stopped" instead of a PR. Resolve it by withdrawing the
record properly (`research/README.md`, "Withdrawing a record") or by fixing
what removed it, then run the workflow again.

### Research runs

Follow the `research-sites` skill in the repository and the rules in
`research/README.md`. Researched sites ship marked "Not verified" and are
never picked for a diver by GPS.

### Cutting a release

Releases are started by hand, once the changes that should ship are on
`main`:

```bash
gh workflow run release.yml --repo submersion-app/site-catalogue --ref main
```

The workflow restores the snapshot set, runs the tests and the checker,
rebuilds the catalogue and stops unless the rebuild matches the committed
files byte for byte.

### Taking a release into the app

`site-catalogue-release.yml` runs here on Mondays. When the newest catalogue
release differs from the shipped one, it runs
`scripts/datasets/site_catalogue/site_catalogue_intake.py` and opens a PR on
a `site-catalogue/<tag>` branch.

1. Close the PR and reopen it, so CI starts.
2. Read the release notes in the PR body.
3. If CI fails, see [When the intake PR fails](#when-the-intake-pr-fails).
4. Merge.

To take a release without waiting for Monday, or to take a particular one:

```bash
gh workflow run site-catalogue-release.yml
gh workflow run site-catalogue-release.yml -f tag=2026.12.29
```

The workflow does nothing when a `site-catalogue/<tag>` branch already
exists, so an intake PR that was closed unmerged is not opened again. Delete
the branch to retry that release:

```bash
git push origin --delete site-catalogue/<tag>
```

### When the intake PR fails

| Failing test | Cause | Fix |
| --- | --- | --- |
| `site_catalogue_attribution_test.dart` | The release declares a source the licence text does not credit | Add the credit to `lib/features/dive_sites/data/catalogue/site_catalogue_attribution.dart` in the intake PR |
| `site_catalogue_contract_test.dart` | The release uses a format, field or vocabulary this build does not know | Land app support in its own PR first, then reopen the intake PR. Format changes always reach the app before the release that uses them |
| `site_catalogue_asset_test.dart` | The shipped files are inconsistent, or the sea table changed without the import revision | Compare the `.version` with the JSON's hash; see [Changing how the app imports](#changing-how-the-app-imports) |

### The OpenCaves watch

OpenCaves is a committed source, not a fetched one, so the refresh does not
notice when it changes. `site-catalogue-source-watch.yml` fingerprints its
public list page each Monday and opens an issue here, labelled
`opencaves-source-watch` and titled "Review OpenCaves catalogue changes".
While that issue is open, a further change adds a comment to it.

The watch sees names and counts on the list page only, not a cave's access,
position or depth. Treat the issue as a prompt to review
`sources/opencaves.json` in the catalogue's repository under its evidence
and licence rules. Close the issue when the review is done; the next change
opens a new one.

## Rolling back

Because the catalogue is bundled only, a wrong release reaches divers only
through an app release.

- **Not merged yet:** close the intake PR, fix the catalogue, cut a new
  release.
- **Merged, not yet in an app release:** take the earlier release back in.
  The intake refuses a release built before the shipped one unless told the
  rollback is meant:

  ```bash
  gh workflow run site-catalogue-release.yml -f tag=<earlier tag> -f allow_older=true
  ```

- **Already in an app release:** the same, followed by an app release. The
  importer replaces the catalogue on each device when the hash changes.

## Changing how the app imports

`kSiteCatalogueImportRevision` makes a build import the catalogue again even
though the file did not change. Raise it when the importer derives something
new from the same file: a change to parsing, to the search text, or to
`assets/data/sea_areas.json`, which names each site's sea.
`site_catalogue_asset_test.dart` pins the sea table and the revision
together and fails until the revision goes up. Add a line to the revision's
doc comment saying what changed.

## Reports from divers

There is no issue form for site corrections. A report arrives as an ordinary
issue here. The fix is a change in the catalogue's repository: a correction
or withdrawal of a researched or curated record
(`research/README.md`), or an edit at the source for a register or
OpenStreetMap record, which the next refresh picks up.

## Where it lives in the app

| File | Role |
| --- | --- |
| `scripts/datasets/site_catalogue/site_catalogue_intake.py` | Copies a release's files into place |
| `scripts/datasets/site_catalogue/site_catalogue_source_watch.py` | The OpenCaves fingerprint |
| `lib/features/dive_sites/data/catalogue/site_catalogue_parser.dart` | The format this build reads |
| `lib/features/dive_sites/data/catalogue/site_catalogue_importer.dart` | The import and its revision |
| `lib/features/dive_sites/data/catalogue/site_catalogue_attribution.dart` | The credits on the licence page |
| `test/features/dive_sites/data/catalogue/contract/` | The format contract and country table from the shipped release |

## Design records

- [Site catalogue program](../../design/specs/2026-11-13-site-catalogue-program.md)
- [Researched sites](../../design/specs/2026-11-15-site-catalogue-researched-sites-design.md)
- [The catalogue's own repository](../../design/specs/2026-11-17-site-catalogue-own-repository-design.md)
