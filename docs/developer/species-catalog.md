# Species Catalog

The bundled species catalog is `assets/data/species.json` (685 species at
version 5). Its `version` gates a one-time upgrade pass on each device that
rewrites the catalog rows a diver never edited, so a release can add or correct
species without touching a diver's own changes. Its `retired` map names the
built-in ids a release dropped and the row that replaces each one. The same
pass folds a diver's custom species into the catalog row with the same
scientific name (any case), so an animal logged before the catalog carried it
is not listed twice; its sightings, photo tags and site entries move across.
Each sync apply repeats that fold, because a device still on an older
catalog goes on sending the custom row.
The
user-facing side is described in the user guide's
[Marine Life and Photos](../user/marine-life-and-photos.md) page.

## Adding species

Species arrive in batches. Each batch is a set of files in
`tool/data/species_batches/`, named after the batch:

| File | Written by | Holds |
| --- | --- | --- |
| `<batch>_seed.json` | hand | id, scientific name, category, taxonomy class, English name, and a description in every app locale |
| `<batch>_name_overrides.json` | hand, optional | names iNaturalist lacks or gets wrong, by id and locale |
| `<batch>_localized.json` | the generator | the names and descriptions the ARB tool inserts |

`freshwater_*` is the first batch (catalog version 2),
`mediterranean_2026_12_*` the second (version 4) and `bowmouth_2026_12_*`
the third (version 5).

1. Write `tool/data/species_batches/<batch>_seed.json`, with descriptions in
   all 12 locales, and an overrides file if a name needs one.
2. Run `dart run tool/generate_catalog_species.dart tool/data/species_batches/<batch>_seed.json`
   (needs the network). It appends the batch's rows, keeps the `retired` map,
   bumps the version and writes `<batch>_localized.json`. A seed row whose id
   or scientific name is already in the catalog stops the run, so a batch
   cannot be applied twice. To rerun after fixing names, restore the asset
   first (`git checkout assets/data/species.json`).
3. Run, in order:
   - `dart run tool/generate_species_arb_keys.dart tool/data/species_batches/<batch>_localized.json`
   - `flutter gen-l10n`
   - `dart run tool/generate_species_lookups.dart`
   - `dart run tool/generate_species_gbif_keys.dart` (needs the network)
4. Run `flutter test` on
   `test/features/marine_life/presentation/species_lookup_coverage_test.dart`,
   `test/features/marine_life/data/species_catalog_asset_test.dart` and
   `test/l10n/translation_meaning_fixes_test.dart` (no two species may share a
   name in any locale).

## Suggestions from divers

The in-app **Suggest for the catalog** action opens the
`.github/ISSUE_TEMPLATE/species-suggestion.yml` issue form with its fields
filled in (`lib/features/marine_life/domain/services/species_suggestion_url.dart`).
The form applies the `species-suggestion` label for every reporter, so filter
by that label. A field id renamed in the form must be renamed in the builder
too; `species_suggestion_url_test.dart` fails when they disagree. Suggestions
filed before the form (such as #4330 and #4334) carry no label: their titles
start with `Species suggestion:`.
Accepted species go into a new batch the same way as above.
