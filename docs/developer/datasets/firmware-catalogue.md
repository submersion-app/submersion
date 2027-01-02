# Firmware Catalogue

The list of the latest firmware release for each dive computer and other
electronic gear, built by
[submersion-app/firmware-catalogue](https://github.com/submersion-app/firmware-catalogue).
The app compares it with the firmware each of a diver's items reports and
says when the maker has published something newer. It never downloads or
installs firmware.

Part of [Datasets Built Outside This Repository](README.md).

| | |
| --- | --- |
| Published as | `firmware-catalogue.json`, the one asset of each release |
| The app reads | `https://github.com/submersion-app/firmware-catalogue/releases/latest/download/firmware-catalogue.json` |
| Route | Downloaded only. Nothing is bundled, and no workflow in this repository is involved |
| Format | `1` (`FirmwareCatalogue.knownFormat` in `lib/features/firmware/domain/firmware_catalogue.dart`) |
| Its own docs | The repository's `README.md` (format, adding an entry, the watcher), `docs/reported-as.md` (how a device reports its version) |

## How it is built

The data is one JSON file per maker in `data/`. Releases are listed newest
first, and that order, not any parsing of version numbers, decides which is
newer.

A daily watcher (`watch.yml`) reads each maker page that has a parser. A
version the catalogue does not know becomes a PR that adds it at the top of
its model's releases. The watcher never commits to `main`. Garmin is the
exception: its entries are added by hand, because its announcements are
forum threads that it edits after posting.

When a change to `data/` reaches `main`, `release.yml` runs the tests and the
validator, builds the file, and publishes a dated release unless the models
match the last release's. Several PRs merged close together may come out as
one release that carries all of them.

## How it reaches divers

On native builds, `FirmwareCatalogueNotifier.refreshIfDue` (called from
`lib/app.dart`) fetches the file at most once every 24 hours, counted from
the last attempt whether or not it worked. A good file replaces the copy in
`<app support>/firmware/firmware_catalogue.json`. Offline, a 404, a server
error or a file in a format the build does not know all keep the last good
copy, and the diver sees nothing.

Nothing is fetched while the diver's "Check for firmware updates" setting is
off, or on the web build.

So a merged PR in the catalogue's repository is live for divers within about
a day, with no app release and no app CI in between.

## Routine tasks

### Reviewing a watcher PR

1. Open the page the PR names as `source` and confirm the version is there,
   for that model. A maker's notes can cover several models and give the
   version to only one of them.
2. Complete the entry: a one-line `summary` in your own words, and `safety`
   set to true only when the maker calls the release a safety or critical
   fix. The repository's README asks for both before merging.
3. Check that the PR shows a passed CI run. The watcher starts one on the
   branch; if none finished, start **CI** by hand on that branch.
4. Merge. The release publishes by itself.

To reject a version, close the PR without merging. The watcher will not
propose that model and version again: it skips any version whose branch has
ever had a PR, open or closed.

### Adding a release or a model by hand

Follow "Adding or updating an entry" in the repository's README. In short:
read the version on the maker's own page, put the release at the top of the
model's list with that page as its `source`, then run:

```bash
python3.14 -m fwcat.format
python3.14 -m fwcat.validate
python3.14 -m fwcat.no_dashes
python3.14 tests/run_tests.py
```

A new model needs an `id` that will never change. If the equipment catalogue
has the same model, give its record this `id` as `firmwareId`, in a PR
there.

### A maker page stops reading

When a page cannot be fetched, no longer parses, or shows a date more than
60 days ahead, the watcher opens or updates an issue and the run turns red.
It closes the issue itself after the next clean read, so a passing outage
needs nothing.

When the maker has redesigned the page: save it again with
`python3.14 -m fwcat.capture <maker>`, then fix the parser in
`fwcat/parsers/` until its test passes.

## Rolling back

A wrong version makes the app tell divers an update exists when it does not.
There are two ways to take one back:

- **Revert the data change** in a PR. The models now differ from the last
  release, so a new release publishes. This is the normal way, and it leaves
  the history clear.
- **Mark the earlier release Latest**, when waiting for a PR is too slow:

  ```bash
  gh release edit <earlier tag> --latest --repo submersion-app/firmware-catalogue
  ```

  The app keeps whatever the latest address serves, so this works for every
  device. Revert the data as well, or the next release brings the mistake
  back.

Either way, each device picks the correction up at its next daily fetch.

## Changing the format

- **A new optional key** needs no app release: the app ignores keys it does
  not know. The repository's own data is checked strictly, so add the key to
  `schema/format-1.schema.json` first.
- **A change older builds would misread** needs format `2`. Builds that only
  know format `1` ignore such a file and keep their last good copy, so they
  stop receiving new firmware. Ship app support well before the catalogue
  switches.
- **The shared sample:** `schema/sample.json` there and
  `test/fixtures/firmware_catalogue/sample.json` here are the same file,
  byte for byte. Change both, and the hash pinned in the repository's
  `tests/test_validate.py`.
- **A new `EquipmentType` in the app:** add its name to the schema's
  `equipmentType` list, or no model can be filed under it.

## Trying a catalogue before it is published

```bash
flutter run -d macos --dart-define=FIRMWARE_CATALOGUE_URL=http://localhost:8000/firmware-catalogue.json
```

Build the file with `python3.14 -m fwcat.build --out build/firmware-catalogue.json`
in the catalogue's repository and serve that folder.

## Where it lives in the app

| File | Role |
| --- | --- |
| `lib/features/firmware/data/firmware_catalogue_client.dart` | The address and the fetch |
| `lib/features/firmware/data/firmware_catalogue_store.dart` | The last good copy and the attempt times |
| `lib/features/firmware/presentation/providers/firmware_catalogue_providers.dart` | The daily limit |
| `lib/features/firmware/domain/firmware_catalogue.dart` | The format and the parser |
| `test/features/firmware/domain/firmware_catalogue_test.dart` | Parses the shared sample |

## Design records

- [Firmware tracking design](../../design/specs/2026-11-27-firmware-tracking-design.md)
