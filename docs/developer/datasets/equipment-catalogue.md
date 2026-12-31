# Equipment Catalogue

The curated list of dive gear models, built by
[submersion-app/equipment-catalogue](https://github.com/submersion-app/equipment-catalogue):
what each model is, the facts its maker publishes, and the maker's product,
manual and support pages. The gear editor suggests brand and model names
from it and offers a model's details for review. The user guide describes
what divers see in [Equipment](../../user/equipment.md).

Part of [Datasets Built Outside This Repository](README.md).

| | |
| --- | --- |
| Published as | `equipment-catalogue.json`, the one asset of each release |
| The app ships | `assets/data/equipment_catalogue.json` and `equipment_catalogue.version` (the release tag) |
| The app also reads | `https://github.com/submersion-app/equipment-catalogue/releases/latest/download/equipment-catalogue.json` |
| Route | Both: bundled, and downloaded at most daily |
| Format | `1` (`kSupportedEquipmentCatalogueFormat` in `lib/features/equipment/data/catalogue/equipment_catalogue_parser.dart`) |
| Its own docs | The repository's `README.md` (format, sourcing rules, suggestions), `docs/capturing-records.md` (adding gear, step by step) |

Never edit `assets/data/equipment_catalogue.json` by hand. Each intake PR
overwrites it. A record changes in the catalogue's repository.

## How it is built

The data is one JSON file per maker in `data/`. Dive computer names, types
and connectivity come from libdivecomputer's descriptor table
(`python3.14 -m ecat.seed_libdc`). Everything else is captured by hand from
the maker's own pages or documents: a capture file gives each value with a
quote naming where it was read, and `python3.14 -m ecat.assemble` turns
capture files into records. Capture files are not committed.

When a change to `data/` reaches `main`, `release.yml` runs the tests and the
validator, builds the file, and publishes a dated release unless the records
match the last release's. The build stamps the file's `generatedAt` with the
time it ran.

## How it reaches divers

Two copies can be on a device, and the app uses the newer one by
`generatedAt`, the bundled one on a tie
(`chooseEquipmentCatalogue` in
`lib/features/equipment/data/catalogue/equipment_catalogue_refresher.dart`).

- **Downloaded:** on native builds, at launch and on resume, at most once
  every 24 hours counted from the last attempt. A file that does not parse,
  has no records, or is dated more than two days ahead of the device's clock
  is refused and the copy in hand kept. Nothing is downloaded on the web
  build or while the diver's download setting is off.
- **Bundled:** the copy the intake PR put in `assets/data/`. It serves the
  web build, first launch, devices that are offline, and divers who turned
  the download off.

So a merged PR in the catalogue's repository is live for most divers within
about a day. The intake PR keeps the bundled copy from falling far behind.

## Routine tasks

### Adding gear

Follow `docs/capturing-records.md` in the repository. In outline:

1. Read the maker's terms before fetching anything else from its site. A
   maker whose terms restrict automated access or linking is included only
   on the maintainer's decision, recorded in the PR.
2. Write a capture file, then `python3.14 -m ecat.assemble capture.json`.
   The assembler drops any value without a quote, skips models that are
   already there, and writes the files already formatted.
3. Run the checks:

   ```bash
   python3.14 -m ecat.validate
   python3.14 -m ecat.no_dashes
   python3.14 tests/run_tests.py
   ```

4. Spot-check one record in ten against the maker's page. One wrong value
   means checking that maker in full. Put the result in the PR body.
5. Open the PR. Merging it publishes the release.

When the request came as an issue in this repository, the fix is still a
records PR there, with no PR here. Close the issue from that PR's
description:

```text
Closes submersion-app/submersion#<number>
```

### Correcting a record

The assembler never changes an existing record, so a corrected value, a new
alias or a `firmwareId` is a hand edit to `data/<maker>.json`, followed by
`python3.14 -m ecat.format` and the same checks. Name the maker's page in
the record's `sources`.

A record's `id` is permanent once published. Do not rename or reuse one.

### Suggestions from divers

The app opens a prefilled issue in the catalogue's repository, in the
diver's browser; it sends nothing itself.

| In the app | Form there | Label |
| --- | --- | --- |
| "Suggest a correction" on a model page | `catalogue-correction.yml` | `correction` |
| "Suggest a model" | `new-model.yml` | `new-model` |

What a diver reports is a lead to the maker's page, never a source. A
suggestion becomes a record only under the sourcing rules.

The forms' field ids are the query keys the app writes
(`lib/features/equipment/domain/catalogue/catalogue_suggestion_url.dart`).
Rename one on both sides together.

The **Equipment category suggestion** form in this repository
(`.github/ISSUE_TEMPLATE/equipment-suggestion.yml`) is a different thing: it
asks for a new equipment type, which is an app change.

### Taking a release into the app

`equipment-catalogue-release.yml` runs here on Mondays. When the newest
release's tag differs from `assets/data/equipment_catalogue.version`, it
runs `scripts/datasets/equipment_catalogue/equipment_catalogue_intake.py`
and opens a PR on an `equipment-catalogue/<tag>` branch.

1. Close the PR and reopen it, so CI starts.
2. Read the release notes in the PR body.
3. Merge.

To take a release without waiting for Monday, or to take a particular one:

```bash
gh workflow run equipment-catalogue-release.yml
gh workflow run equipment-catalogue-release.yml -f tag=2026.12.30
```

The workflow does nothing when an `equipment-catalogue/<tag>` branch already
exists. Delete the branch to retry that release:

```bash
git push origin --delete equipment-catalogue/<tag>
```

### A maker's site blocks reading

Stop. A challenge page, CAPTCHA or login wall is never got around. The
options are to wait and try once more later, to have the maintainer save the
pages as documents and capture from those, or to leave the issue open until
a maker source turns up.

## Rolling back

Forward is the only direction that works. Devices keep whichever copy has
the later `generatedAt`, so an earlier release can never displace a later
one that a device already downloaded, and taking an older release into the
app with `allow_older` changes only the bundled copy.

To take a change back:

1. Revert the data change in the catalogue's repository. The records now
   differ from the last release, so a new release publishes, stamped later
   than the wrong one.
2. Devices that download pick it up within about a day.
3. The bundled copy follows at the next intake PR. Run the intake by hand if
   the wrong release was already bundled.

## When the app's attributes change

The catalogue's validator checks every record's attributes against
`schema/attribute-keys.json`, which is a copy of what the app exports. When
a curated attribute is added, renamed or given new choices in the app:

1. Regenerate the app's fixture:

   ```bash
   UPDATE_EQUIPMENT_CATALOGUE_KEYS=1 flutter test test/features/equipment/data/catalogue/equipment_catalogue_contract_test.dart
   ```

2. Commit `test/fixtures/equipment_catalogue/attribute-keys.json` with the
   app change.
3. Copy that file to `schema/attribute-keys.json` in the catalogue's
   repository, in a PR there.

The contract test fails in the app PR until step 1 is done, which is the
reminder. Step 3 has no test, so do it in the same sitting; the weekly
[contract drift check](README.md#shared-contracts) opens an issue if it is
missed. Until it is done the catalogue cannot carry the new attribute.

A new `EquipmentType` needs its name added to the `equipmentType` list in
the catalogue's `schema/format-1.schema.json` as well.

## Changing the format

- **A new optional key** needs no app release: the app ignores keys it does
  not know.
- **A change older builds would misread** needs format `2`. Builds that only
  know format `1` refuse such a download and keep the copy they have.
- **The shared sample:** `schema/sample.json` there and
  `test/fixtures/equipment_catalogue/sample.json` here are the same file.
  Both sides pin its SHA-256 (`_sampleSha256` in the contract test), so
  change the file and both pins together.

## Links to the firmware catalogue

A record's `firmwareId` is the `id` of the same model in the
[firmware catalogue](firmware-catalogue.md). The validator downloads the
latest firmware release to check that each one exists, and only warns when
it cannot reach it.

## Where it lives in the app

| File | Role |
| --- | --- |
| `scripts/datasets/equipment_catalogue/equipment_catalogue_intake.py` | Copies a release into `assets/data/` |
| `lib/features/equipment/data/catalogue/equipment_catalogue_client.dart` | The address and the fetch |
| `lib/features/equipment/data/catalogue/equipment_catalogue_refresher.dart` | The daily limit, and which copy wins |
| `lib/features/equipment/data/catalogue/equipment_catalogue_parser.dart` | The format this build reads |
| `lib/features/equipment/data/catalogue/equipment_catalogue_attribution.dart` | The credit on the licence page |
| `test/features/equipment/data/catalogue/equipment_catalogue_contract_test.dart` | The shared sample and key list |

## Design records

- [Equipment catalogue program](../../design/specs/2026-11-27-equipment-catalogue-program.md)
- [Foundation: the repository, validator and release](../../design/specs/2026-11-27-equipment-catalogue-foundation-design.md)
- [Coverage: how gear is captured in batches](../../design/specs/2026-11-28-equipment-catalogue-coverage-design.md)
