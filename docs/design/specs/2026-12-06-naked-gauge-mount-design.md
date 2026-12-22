# Naked gauge mount (issue #1808)

## Intent

A diver who runs an SPG "naked" (bare on the high-pressure hose, no boot, no
console) has no honest Mount value today: the choices are Wrist, Console and
HUD, so they leave Mount blank or pick Console, and neither describes the gear.
Add a Mount choice, **Naked**, for that case.

## Goals

- Instruments (SPG, depth gauge, bottom timer and the rest of the instrument
  family) offer Mount = Naked in the Details editor, the equipment filter, the
  gear query language and agent writes.
- A naked instrument draws on the diver figure and the trim view where a
  console hangs, with no new artwork.

## Non-goals

- Dive computers and compasses do not get the option: a wrist computer cannot
  be naked, and a hose-mounted air-integrated computer is already "Console".
  (Decided by Eric, 2026-12-06.)
- No new figure or trim artwork for a bare gauge.
- No data migration: choice values are stored as text, old records are
  unaffected, and nothing is rewritten.

## Approaches

- **A. Instruments only (picked).** The instrument type gets its own Mount
  definition with the same key, `mount`, and the choices
  `wrist, console, hud, naked`. Computer and compass keep the shared
  three-choice definition. One key, one set of translations.
- **B. Every type with Mount.** Append `naked` to the shared list. Simplest,
  but offers a meaningless choice on computers and compasses.

## Design

- **Catalog.** A second `EquipmentAttributeDef` for instruments, key `mount`,
  choices `['wrist', 'console', 'hud', 'naked']`, kept an in-order superset of
  the shared list (the precedent set by Weights and Weight pocket).
- **Key-only lookups.** `EquipmentAttributeCatalog.defFor('mount')` must
  resolve to the four-choice superset, so the active-filter label and the CSV
  and catalogue paths know `naked`. Today the last type declaring a key wins
  (the compass), so the catalog pins `mount` to the superset explicitly.
- **Type-scoped validation.** The agent-access equipment write validator checks
  a choice against the item type's own definition, not the key-only one, so
  `naked` is accepted on an instrument and refused on a computer or compass.
- **Labels.** New string `attrChoice_mount_naked`, "Naked" in English, translated
  into every locale; `attributeChoiceLabel` maps `mount_naked` to it.
- **Figure and trim.** `FigurePlacement` already places any non-wrist instrument
  at the console zone first; `naked` joins that path. Add it to
  `variantAttributeSets` so the variant tests cover it.
- **Equipment catalogue contract.** The exported `attribute-keys.json` fixture
  gains `naked` under the instrument's Mount choices; regenerate it.

## Left to the builder

- Translations of "Naked" per locale (the sense is "bare, without a boot or
  console", not the personal sense).
- Test placement, following the existing catalog, l10n, figure and
  agent-write tests.
