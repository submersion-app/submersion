# Equipment catalogue, phase 2: coverage

Date: 2026-11-28
Status: approved by the maintainer, 2026-11-28
Program: `2026-11-27-equipment-catalogue-program.md`
Builds on: `2026-11-27-equipment-catalogue-foundation-design.md` (phase 1, PR #5125)
Release: v1.8.7
Issue: #5145

## Intent

Phase 1 built the catalogue and filled it with dive computers. A diver adding
a regulator, a wing, a drysuit or a light still types everything by hand.
This phase fills the catalogue with the rest of a diver's gear, from the
makers divers actually buy from, so the suggestions, the review and the
manufacturer card from phase 1 work for most of an inventory. It also adds
four spec facts makers publish that the app cannot hold today, so the
records can offer them.

## What was decided

Chosen by the maintainer on 2026-11-28.

1. **Breadth: every gear type the app has,** from the main makers of each,
   not a few types in depth.
2. **New spec keys, all four proposed:**
   - Light: burn time at full power and rated depth.
   - First stage: environmentally sealed, low-pressure ports, high-pressure
     ports.
   - BCD: integrated weight capacity.
   - Mask: internal volume.
3. **Upkeep: hand-curated.** Records are researched in batches and land by
   reviewed PRs in the catalogue repository. No new-model watcher.
4. **Release:** v1.8.7, with phase 1.

## Goals

1. Catalogue records for the gear types below from the makers listed, with
   the maker's product, manual and support links and the spec values the
   app's keys hold, each fact cited to the page it was read from.
2. The four new keys in the app: editable on the item, shown on its page in
   the diver's units, and offerable by a catalogue record.
3. The data arrives in the app through phase 1's intake PR, with no further
   app change per batch.

## Non-goals

- Pairing a diver's existing inventory with records (phase 3).
- Offering changed values of linked records (phase 4).
- A watcher that proposes new models (decided against).
- Discontinued models older than about ten years, unless a maker still
  publishes their manual: divers mostly own current and recent gear, and a
  record with no reachable page has nothing to cite.
- Camera bodies from general camera makers (Sony, Canon, Olympus and so on):
  the catalogue covers dive-specific gear; their underwater housings are in.
- Consumables and generic parts: O2 cells, batteries, weights, tank bands,
  pockets, knives, tools, bags, socks, tray handles, arm clamps, float arms,
  and the `other` type.
- Size variants as records. A wetsuit, a fin or a BCD sold in sizes is one
  record; size stays the diver's (a per-item key, phase 1).

## Anti-goals

- A value no source states. An unpublished spec is left out, never inferred.
- A third-party value where the maker publishes the same fact.
- A record that copies a maker's prose or images.
- Two records that could match one item (the validator refuses them).
- A new key that changes or rereads values divers already stored.

## Constraints

- **Stacked on phase 1.** The app part builds on PR #5125's branch, which
  holds the catalogue code, the attribute-key contract and the intake. It is
  opened against main once #5125 merges, or stacked on it until then.
- **No schema change.** Attributes are rows in `equipment_attributes`; a new
  curated key is a catalogue entry and labels, no migration.
- **The contract moves with the keys.** The new keys change
  `test/fixtures/equipment_catalogue/attribute-keys.json`; the catalogue
  repository's `schema/attribute-keys.json` takes the same file, in its own
  PR, before any record uses a new key.
- **Units.** Burn time is a duration (hours), depth uses the depth unit,
  weight capacity the weight unit, mask volume is millilitres everywhere
  (makers publish it in mL or cc only).
- **Localisation.** Every new label and helper text in all 12 ARB files.
- **Sourcing rules from phase 1 stand:** the maker's own page first; a page
  whose terms forbid reuse is not used; values restated, never copied;
  every field cited; ids permanent.

## Approaches

**How to research several hundred models.**

| Approach | For | Against | Outcome |
|---|---|---|---|
| Research agents per maker and type, each record cited, then the validator and a spot-check of a sample of records against their pages before each batch PR | Scales; each batch is reviewable on its own; the same rules phase 1's links met | A batch takes a research pass per maker | Chosen (my proposal) |
| Scrapers per maker site that extract specs | Repeatable | Brittle, and a watcher-like upkeep the maintainer declined | Rejected |
| Third-party spec aggregators | Fast | Unverified data, against program rule 4, and terms usually forbid reuse | Rejected |

**The new keys.**

| Approach | For | Against | Outcome |
|---|---|---|---|
| Reuse existing keys where the meaning matches (`burn_time_h`, `depth_rating_m`, `pocket_capacity_kg`), add new ones only for new facts | No duplicate meanings; DPV and weight-pocket labels and units already exist | A key's helper text must read right on every type | Chosen (my proposal) |
| New keys per type (`light_burn_time_h` and so on) | Independent wording | Two keys meaning one thing; filters and reports split | Rejected |

## Design

### 1. New attribute keys (app)

In `equipment_attribute_catalog.dart`, all `AttributeGroup.spec`:

| Type(s) | Key | Kind | Dimension | Notes |
|---|---|---|---|---|
| `light`, `videoLight` | `burn_time_h` (existing key) | number | `durationH` | at full power, as makers state it |
| `light`, `videoLight` | `depth_rating_m` (existing key) | number | `depthM` | |
| `firstStage`, `regulator` | `environmentally_sealed` (new) | flag | none | |
| `firstStage`, `regulator` | `lp_ports` (new) | number | none | whole number |
| `firstStage`, `regulator` | `hp_ports` (new) | number | none | whole number |
| `bcd` | `pocket_capacity_kg` (existing key) | number | `massKg` | integrated weight capacity |
| `mask` | `internal_volume_ml` (new) | number | none | label carries "mL" |

`regulator` gets the first-stage keys too (my call): many divers log a
regulator set as one item, and its first stage is what the facts describe.

Each new key needs its label and helper text in the 12 ARB files, the
choice of display (number formatting, the duration and depth units through
`formatAttributeValue`), and the attribute-key contract fixture regenerated
(`UPDATE_EQUIPMENT_CATALOGUE_KEYS=1`). Port counts are whole numbers: the
editor accepts integers only (builder: the number field's integer mode if
it has one, else validation).

### 2. Coverage (catalogue repository)

Types and the makers each batch covers (current lines plus models still
supported with a published manual):

| Batch | Types | Makers |
|---|---|---|
| A | regulator, firstStage, secondStage, instrument, compass | Apeks, Scubapro, Aqua Lung, Mares, Atomic Aquatics, Hollis, Poseidon, Halcyon, Dive Rite, Cressi, Oceanic, XS Scuba, Suunto (instruments, compasses) |
| B | bcd, wing, backplate, harness | Scubapro, Aqua Lung, Mares, Cressi, Hollis, Halcyon, Dive Rite, XDeep, OMS, Apeks, Zeagle, DSS |
| C | wetsuit, drysuit, undersuit, hood, gloves, boots, rashGuard, vest | Fourth Element, Waterproof, Bare, Santi, DUI, Scubapro, Mares, Aqua Lung, O'Three, Otter, Kubi (gloves), Si Tech |
| D | fins, mask, snorkel | Scubapro, Mares, Cressi, Atomic Aquatics, Apeks, Hollis, Fourth Element, Aqua Lung, Tusa, OMS |
| E | light, videoLight, strobe, camera housing, port, lens | Light Monkey, Halcyon, Dive Rite, Bigblue, Kraken, Scubapro, Mares, OrcaTorch, Light & Motion, Sea & Sea, Inon, Nauticam, Ikelite, Isotta, Aquatica, Divevolk |
| F | rebreather, dpv, transmitter, smb, reel, tank | rebreathers: JJ-CCR, rEvo, Divesoft, Shearwater (SWIFT), AP Diving, Poseidon, Hollis, Mares (Horizon), KISS, Fathom; DPVs: Suex, Seacraft, Bonex, Dive-Xtras, Yamaha, Seabob; transmitters: Shearwater, Scubapro, Ratio, Garmin, Mares, Suunto; SMB and reels: Halcyon, Dive Rite, Apeks, Scubapro, Mares; tanks: Luxfer, Faber, Catalina, Worthington, Vítkovice |

The maker list is a starting set, not a promise: a maker whose site gives
too little to cite is dropped from the batch with a note in its PR. Batch
order is A to F (my call: regulators and BCDs are what most divers log
first).

Per record, as phase 1: `manufacturer` (the maker's spelling), aliases for
spellings divers use, `model`, `equipmentType`, `attributes` limited to the
type's curated keys, `links` (product, manual, support), `sources` naming
every field. A model sold as two types (a regulator set and its first
stage) is two records only when the maker sells both under that name.

### 3. Process per batch

1. Update `schema/attribute-keys.json` from the app fixture (once, before
   batch A).
2. Research per maker: a pass per maker and batch reads the maker's own
   pages and returns records with every URL loaded and every value quoted
   from its page; nothing inferred.
3. Assemble into `data/<maker>.json`; run the validator (it enforces keys,
   kinds, choices, https, cited fields, manufacturer-first and no two
   records matching one item).
4. Spot-check: about one record in ten, chosen at random, is re-read
   against its pages by a fresh pass before the PR opens; a batch with any
   wrong value is fixed and re-checked in full for that maker.
5. One PR per batch in the catalogue repository, listing makers covered and
   dropped. Merge publishes a release; the weekly intake brings it to the
   app.

### 4. App PR

The four keys, their labels and helper texts, the regenerated contract
fixture, and an intake of the first catalogue release that carries phase 2
records. The PR shows the new fields in the editor and on the gear page,
and a review sheet offering them.

## Testing

- App: the attribute-key contract test (fixture regenerated, and a test
  that each new key is curated for its types); the parser accepts the new
  keys for their types and drops them elsewhere; the editor shows the new
  fields; `formatAttributeValue` shows burn time and depth in the diver's
  units; integer port counts.
- Catalogue: the validator over each batch; the spot-check record per
  batch PR.

## Left to the builder

- Exact label and helper wording, and translations.
- Integer handling for port counts in the number field.
- Which records the spot-check samples.
- Dropping a maker whose pages cannot support a cited record.
