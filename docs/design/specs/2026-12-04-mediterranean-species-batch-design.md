# Mediterranean species batch and reusable catalog generator

Issue: #5274 (also #4330, and #4334, which was closed without the species
landing in the catalog)

## Intent

Divers in the Mediterranean asked, through the in-app suggestion flow, for
three species the bundled catalog lacks: the red scorpionfish (*Scorpaena
scrofa*, #5274), the Mediterranean parrotfish (*Sparisoma cretense*, #4330) and
the two-banded seabream (*Diplodus vulgaris*, #4334). Adding them lets those
divers log the fish without a custom species, in every app language, and lets
"Recorded nearby" suggest them.

Adding them also exposed that the documented "Adding species" workflow only
worked once: `tool/generate_freshwater_species.dart` reads only the freshwater
seed, throws "already in the catalog" for every freshwater row now present, and
rewrites `assets/data/species.json` without the `retired` map that catalog
version 3 introduced (#4969). Run as documented, it would either fail or undo
the twin-species fold.

## Goals

- Catalog version 4 adds the three species, with names and one-sentence
  descriptions in all 12 app locales, lookup switches, ARB keys and GBIF keys.
- The generator becomes reusable: each batch of suggestions is a seed file, and
  adding the next suggestion is "write a seed, run the documented commands".

## Non-goals

- No change to the suggestion form or any screen. The upgrade pass gains one
  step, added after review: it folds a diver's custom species into the
  catalog row with the same scientific name (any case), so an animal logged
  before the catalog carried it is not listed twice.
- No species-pack (on-device identification) change: the pack's label set lives
  in `submersion-app/species-pack` and is released separately.
- No rewrite of the historical freshwater spec and plan; they stay as records.

## Anti-goals

- Losing or reordering the `retired` map, or touching existing rows.
- Quietly skipping duplicates: a seed row whose id or scientific name is
  already in the catalog stays a hard error.
- Copying the suggestion's pasted Wikipedia text: it carries encoding damage
  and overstates the sting (it says it can kill a person).

## Approaches

- **A. Batch seed files (chosen).** Generalize the generator to take a seed
  path, append only that batch's rows, keep `retired`, and write the batch's
  localized-names file beside its seed.
- B. Hand-edit the outputs. Quickest today, but the next suggestion meets the
  same broken tool, and hand-written names skip the iNaturalist lookup every
  other row went through.
- C. Patch the freshwater tool to skip what exists. Smallest tool diff, but
  marine fish would sit in a "freshwater" seed and silent skips would hide
  real collisions the tools catch today.

## Design

**Layout.** `tool/data/species_batches/` holds one set of files per batch:
`<batch>_seed.json`, `<batch>_name_overrides.json` (optional) and
`<batch>_localized.json` (generated). The three freshwater files move there as
`freshwater_*` with `git mv`, and this batch is `mediterranean_2026_12_*`.

**Generator.** `tool/generate_freshwater_species.dart` becomes
`tool/generate_catalog_species.dart <seed path>`. It derives the overrides and
localized paths from the seed's name, validates as today (unique ids, no id or
scientific name already in the catalog, a description in every locale), looks
names up on iNaturalist, and writes the catalog as `{version + 1, retired,
species: existing + added}`, keeping `retired` exactly as it was. The pure
part (validation and building the new catalog map) moves into
`tool/src/species_tool_support.dart`, where `test/tool/species_tool_support_test.dart`
covers it, including a test that `retired` survives.

**ARB tool.** `generate_species_arb_keys.dart` requires the localized path
argument instead of defaulting to the freshwater file, so a batch is never
applied twice by accident.

**The three species.** All `category: fish`, `taxonomyClass: Actinopterygii`.

| id | English name (seed) | Scientific name |
| --- | --- | --- |
| `sp_red_scorpionfish` | Red Scorpionfish | *Scorpaena scrofa* |
| `sp_mediterranean_parrotfish` | Mediterranean Parrotfish | *Sparisoma cretense* |
| `sp_two_banded_seabream` | Two-banded Seabream | *Diplodus vulgaris* |

Other locale names come from iNaturalist, with overrides only where it has
none. Descriptions are hand-written in the catalog's style, one sentence a
diver can use to recognize the fish, in all 12 locales.

**Docs.** `docs/developer/species-catalog.md` "Adding species" describes the
batch workflow, and `scripts/README.md` names the renamed tool.

**PR.** `Closes #5274, closes #4330`, and `Refs #4334` (already closed).

## Left to the builder

- Wording of the descriptions in each locale, checked against the existing
  rows for tone and length.
- Whether iNaturalist names need any overrides, judged from the generator's
  output.
