# Bathymetry Pack

Lake bed and shore elevation for inland waters, built by
[submersion-app/submersion-bathymetry-pack](https://github.com/submersion-app/submersion-bathymetry-pack)
from open, official sources and streamed by the app for its 3D lake map. The
app's code calls it the **lake pack**. The user guide describes what divers
see in [Dive Sites](../../user/dive-sites.md).

Part of [Datasets Built Outside This Repository](README.md).

| | |
| --- | --- |
| Published as | One PMTiles archive per lake, plus a `manifest.json` and an `outlines.geojson` that list them |
| The app reads | `https://github.com/submersion-app/submersion-bathymetry-pack/releases/download/v0/manifest.json` |
| Route | Downloaded only. Nothing is bundled, and no workflow in this repository is involved |
| Format | Manifest schema `0` (`LakePackManifest.supportedSchemaVersions` in `lib/features/lake_map/domain/entities/lake_pack_manifest.dart`) |
| Its own docs | The repository's `docs/pipeline.md` (sources, building, licences, maintainer handbook), `docs/releases.md` (the release runbook), `docs/format.md` (the contract with the app), `catalogue/README.md` |

## Where things stand

As of 2026-12-31 the pack is between two ways of publishing:

- **What is live:** the pre-release `v0`, published the old way. The app
  reads its manifest by name, because GitHub's `releases/latest` skips a
  pre-release, and accepts schema `0` only.
- **What is built and waiting:** dated releases cut from a committed
  catalogue by a **Release** workflow, with the manifest in schema `1` at
  `releases/latest`. The workflow and its runbook are merged; no dated
  release has been cut yet.
- **What keeps current builds working afterwards:** each dated release also
  rewrites `v0/manifest.json` in schema `0` form (the mirror). App builds
  that read the `v0` address go on working without an update.
- **What is left in the app:** reading `releases/latest` and accepting
  schema `1`. Until that ships and older builds have aged out, the mirror
  stays on.

The plan is in
[Lake pack releases and CI builds](../../design/specs/2026-12-27-lake-pack-releases-and-ci-builds-design.md).
Update this section when the first dated release is cut and again when the
app switches address.

## How it is built

Each national source arrives as large per-lake archives in its own raster
format, coordinate system and vertical reference. A regional script
(`pipeline/build_*.py`) fetches and converts one source, and all of them end
in `build_water.py`, which writes one archive per lake: elevation tiles in
Web Mercator, with a ring of shore terrain where shore data exists. Depth is
the lake's water level minus the elevation.

Lakes are built on a maintainer's machine, with Python 3.12 and the pinned
packages in `requirements.txt`. No workflow builds lakes for publication.

The pieces of a release:

- **The catalogue** (`catalogue/`, committed) is the source of truth: the
  sources, and one file per lake and per outline.
- **Archive stores** are pre-releases that hold the archives. A published
  archive is never changed. One whose content changes gets the next revision
  (`<id>-r<n>.pmtiles`) in a new store, and the old file stays.
- **A dated release** is small: the manifest and the outlines, assembled
  from the catalogue.

## How it reaches divers

The app fetches the manifest and the outlines only where bathymetry is in
use, so a diver who never opens terrain sends no request. After an answer it
asks again a day later; after a failure, ten minutes later. Both files are
kept on the device, so coverage is known offline.

The manifest and the outlines are each refused above 32 MiB. The outlines
are checked against the size and SHA-256 the manifest gives. A manifest in a
schema the build does not know is refused.

A lake's tiles are read from its archive by HTTP range request and cached. A
diver can also take a lake offline.

The web build never offers the lake map (`lakeMapOffered`): GitHub's release
downloads send no CORS header.

A new source needs no app change. The manifest carries each source's credit,
licence and links, and the app shows them from there
(`lake_map_attribution.dart`, `lake_source_sheet.dart`).

## Routine tasks

### Publishing lakes

The repository's `docs/pipeline.md` covers fetching and converting each
source, and its "Maintainer handbook" covers adding one. In outline, once
dated releases are in use:

1. Build the lake's archive locally.
2. Test it in the app before publishing; see
   [Trying a pack before it is published](#trying-a-pack-before-it-is-published).
3. Publish the archive in a new `store-*` pre-release.
4. Add the lake's two catalogue files in a PR. CI checks that every archive
   the catalogue names is published with the stated size and SHA-256.
5. Cut a release.

Before the first dated release, read "Before the first dated release" in
`docs/releases.md`: a lake published the old way after the catalogue was
split has to be added to the catalogue first, or the mirror would drop it.
After the first dated release, the old publishing scripts
(`make_manifest.py`, `publish.py`) must not be used again.

### Cutting a release

Follow `docs/releases.md`. It is started by hand from `main`, and a dry run
is worth doing first:

```bash
gh workflow run release.yml --repo submersion-app/submersion-bathymetry-pack --ref main -f dry_run=true
gh workflow run release.yml --repo submersion-app/submersion-bathymetry-pack --ref main
```

The workflow checks the catalogue, assembles the manifest and outlines,
publishes them as a draft, verifies what GitHub received, marks the release
Latest, and then updates the mirror. To try again after a failure, start a
new run; **Re-run jobs** uses the old commit. The runbook has a table of
every message a failed run can give and what to do about each.

### Adding a source

A source is accepted only with an open licence that allows redistribution:
its credit, licence, licence link and data set link all go into
`catalogue/sources.json`. Non-commercial, no-derivatives and unlicensed data
are refused. Share-alike data needs the maintainer's decision first, because
the archives derived from it carry the same licence.

## Rolling back

From `docs/releases.md`:

1. Mark the previous dated release Latest (on its page: **Edit**, **Set as
   the latest release**).
2. Run **Release** with `mirror_only` ticked, so `v0/manifest.json` follows.
3. Revert the catalogue PR and cut a new release.

Never delete the release that was rolled back, or any archive: published
manifests name them.

What divers see: a lake updated in the rolled-back release shows as outdated
on devices that already downloaded the newer copy, until the next release
names it again. A lake that was added disappears from the list at the next
refresh; a copy taken offline stays.

## Changing the format

`docs/format.md` in the repository is the contract. The app reads the
manifest's `schemaVersion` and refuses one it does not know.

- **A new optional field** needs no app release.
- **A new schema version** needs app support first. Add the number to
  `LakePackManifest.supportedSchemaVersions`, ship it, and only then publish
  manifests that older builds cannot read at the address they use.
- **The app's tests use manifests written for them**, not a file shared with
  the repository, so no test fails here when the format moves. Read
  `docs/format.md` against `lake_pack_manifest.dart` when either changes.

## Trying a pack before it is published

The repository's `pipeline/serve_local.py` serves a local build, and
`docs/pipeline.md` ("Before publishing: test in the app") has the checklist.
Point a development build at it:

```bash
flutter run -d macos --dart-define=LAKE_PACK_MANIFEST_URL=http://localhost:8765/manifest.json
```

## Where it lives in the app

| File | Role |
| --- | --- |
| `lib/features/lake_map/data/lake_pack_client.dart` | The address, the size limits and the fetch |
| `lib/features/lake_map/domain/entities/lake_pack_manifest.dart` | The manifest and the schema versions this build reads |
| `lib/features/lake_map/application/lake_pack_providers.dart` | When the pack is fetched again |
| `lib/features/lake_map/data/lake_pack_coverage_store.dart` | The copy kept on the device |
| `test/features/lake_map/data/lake_pack_client_test.dart` | The client's tests |

## Design records

- [Lake map integration](../../design/specs/2026-12-13-lake-map-integration.md)
- [Lake pack releases and CI builds](../../design/specs/2026-12-27-lake-pack-releases-and-ci-builds-design.md)
