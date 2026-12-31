# Surface Supply tank role

Issue: #5753

## Intent

Some dives are breathed from a hose rather than a cylinder: a compressor or
bank on the surface feeds a long hose that ends in a second stage. Cage
diving with sharks, hookah diving, sponge diving and commercial
surface-supplied diving all work this way. The requester logged a cage dive
off South Australia and found no way to say where the gas came from. Diving
Log offers "Surface supply" (German "Oberflaechenversorgung") for this, and
Submersion's Diving Log importer currently turns it into a note line.

The feature adds a **Surface Supply** classification that a diver can put on
one of a dive's gas rows, beside ordinary cylinders. A commercial diver's
bailout bottle, or a hookah diver's pony, stays its own row on the same dive.

## Goals

1. A **Surface Supply** tank role (`TankRole.surfaceSupply`, display name
   "Surface Supply"), offered in the dive's tank editor, the bulk tank-slot
   role editor and cylinder configurations.
2. The role's behaviour flags:
   - `isBreathingGas`: **true**. Deco, ceiling, TTS, NDL, CNS, OTU, ppO2,
     MOD, gas switches, gas statistics and the profile gas segments all keep
     it, exactly as for a back gas cylinder.
   - `isBottomGas`: **true**. A dive breathed from a hose is named after the
     hose's gas.
   - `pressureMeasuresGasUse`: **false**. No pressure on the row is gas used,
     so SAC, RMV, gas used, gas time remaining and every total built on them
     leave it out. A dive that breathes one has no whole-dive or range rate,
     as for an Avelo Hydrotank, since the gas breathed from the hose is
     unknown.
3. A **hose-aware editor row** (approach A, chosen). With the role set to
   Surface Supply, the dive's tank editor shows only what a hose has: the
   header (number, gas name, remove), the role, the regulator pickers (the
   second stage on the hose), the gas mix (O2, He, MND) and the MOD line. It
   hides the preset dropdown, volume, material, working pressure, "Save as
   preset", the trip cylinder picker, the "My cylinders" and scan-tag header
   actions, start and end pressure, and the surface breathing field.
4. A **hose-aware row on the dive page's cylinders card**: the role's icon,
   the title "Surface Supply" (no size line), the gas chip, MOD and MND, and
   one muted note: "Fed from the surface, so it has no gas used figure." No
   tank figure is drawn; the figure column stays blank so the card's columns
   stay aligned.
5. **Diving Log import**: a cylinder whose System code is 5 (surface) imports
   with the Surface Supply role, and the "Cylinder N system: Surface" note is
   no longer written for it.
6. A new glyph, `SubmersionIcons.tankSurfaceSupply`, in the equipment icon
   font: a hose coil ending in a second stage, drawn in the same stroke
   weight and grid as the other tank glyphs. It is the role's icon wherever
   `TankRole.icon` is read (role picker options, the cylinders card).

## Non-goals

- **Surface gas accounting**: compressor output, hose length, umbilical
  pressure, a hose "SAC". None of it is asked for.
- **A dive mode** for surface supply. The hose is open circuit; the role
  describes one gas source, and a dive mode would lose the bailout row.
- **Planning on a hose.** A plan never holds a Surface Supply row (see
  Planner below).
- **Transmitters.** A hose has no transmitter, so the transmitter registry
  does not offer the role.
- **Gear records for the hose.** It is not a cylinder: no equipment item, no
  passport, no fills, no service clocks other than the regulator's.
- **Fixing older app builds.** An older peer that syncs a dive with this role
  reads it as Back Gas (its own `TankRole.fromName` fallback) and, if the
  diver edits that dive there, saves Back Gas back. As with Suit Inflation
  (#4243) and Hydrotank (#4657), nothing in this build can prevent that; the
  release notes say so.

## Anti-goals

- A Surface Supply row must never produce a gas used, SAC, RMV or gas
  remaining figure, nor be the SAC reference cylinder, even when an old
  volume or pressure is still stored on it.
- It must never be drawn or weighed as a cylinder on the diver: not in the
  trim tool, not in the gear figure, not matched to or offered as a gear
  cylinder.
- It must never lose its breathing gas status. Dropping it from deco or
  oxygen exposure would understate both, which is the unsafe direction.

## Approaches considered

- **A. Hose-aware row (chosen).** A new role whose flags carry the behaviour,
  plus an editor and card that hide what a hose does not have. No schema
  change: `DiveTank.volume`, `workingPressure`, `startPressure`,
  `endPressure` and `material` are already nullable.
- **B. Plain role, nothing hidden.** Same role, unchanged editor and card.
  Cheapest, but the row reads as a cylinder with missing data: the card
  draws an empty tank and the diver is asked for a size that does not exist.
- **C. A separate gas source record.** Rejected: every gas calculation reads
  tank rows, so a parallel record would need wiring into all of them.
- **Dive mode instead of a role.** Rejected in conversation: a commercial
  diver always carries a bailout bottle, so the hose has to sit beside
  cylinders.

## Design

### The enum

`TankRole.surfaceSupply('Surface Supply')` is added to
`lib/core/constants/app_enums.dart`, after `suitInflation` (stored by name, so
position only orders pickers; it sits last so the common roles stay first).
`pressureMeasuresGasUse` becomes false for it. A new getter,
`TankRole.isCylinder`, is false only for `surfaceSupply`: it is the single
question every "is there a physical cylinder here" site asks (editor fields,
card figure, trim, gear figure, gear matching, transmitters). Its doc comment
names this issue.

`isUnmeasuredBreathingGas` (breathed, pressure is not gas use) becomes true
for both Hydrotank and Surface Supply. Some of its current readers mean
"Avelo water figure" rather than "unmeasured": the cylinders card's
`waterDriven` and Hydrotank note, `cylinders_card_figures.dart`'s
`waterDriven`, and anything else that reads water. Each reader of
`isUnmeasuredBreathingGas`, `pressureMeasuresGasUse` and
`TankRole.hydrotank` is audited; the ones about water test
`role == TankRole.hydrotank` explicitly, and the ones about measurability
keep the getter. The PR lists each site and which it is. (Builder's call per
site, under that rule.)

### Storage rule: a hose row stores no cylinder data

Decided in review: whatever path sets the role, a row saved as Surface Supply
stores no cylinder-only data. The rule lives once, at the repository write
for dive tanks (beside the `roleSource` clearing in
`DiveRepository.updateDive`, and on every insert path that writes
`dive_tanks`), not in each caller. On write, a Surface Supply row has
`presetName`, `volume`, `workingPressure`, `material`, `startPressure`,
`endPressure`, `surfaceBreathingDuration`, `tripCylinderId`, `passportId`,
`twinPassportId` and `equipmentId` stored as null, and its
`transmitterSerial` and `hasPressureSeries` cleared too. That covers the
tank editor, the bulk tank-slot role editor, applying a cylinder
configuration or dive set, the Diving Log import (a code 5 row that carried a
size), agent-access tank writes and the sync apply of a peer's row (a peer on
this build sends nulls already; an older peer cannot send the role).

The same rule applies to a cylinder configuration item saved with the role.

The cost is accepted: a bulk change or import that sets Surface Supply throws
that data away, and switching the role back later does not restore it. Only
the single-row tank editor keeps hidden values in its state for the rest of
an edit, so a role picked by mistake can be undone before saving.

A pressure series recorded for the row's former transmitter stays in the
profile tables (it is the computer's record), but the profile chart draws no
pressure line for a row whose role is not a cylinder, and the transmitter
registry never assigns or re-links a serial to such a row. A re-download or
re-parse keeps the diver's role and does not restore a cleared volume or
pressures; a test confirms it, with a guard added in the re-parse path if it
does not hold. (My call.)

### Main supply

`mainSupplyRoles` (`cylinder_configs/domain/services/main_supply.dart`)
includes Surface Supply: the hose is the gas the diver breathes, so applying a
"Hookah" configuration (hose plus pony) to a new dive replaces its untouched
starter cylinder rather than leaving a phantom Back Gas row beside the hose.
On a plan, where the hose is dropped, the plan keeps its starter tank and the
existing left-out SnackBar names the hose. (My call.)

### Exhaustive switches

Every exhaustive `switch` on `TankRole` gets an arm, so the build fails until
each is decided:

| Site | Surface Supply arm |
| --- | --- |
| `tank_enum_display.dart` `localizedName` | new l10n key `enum_tankRole_surfaceSupply` |
| `tank_enum_display.dart` `icon` | `SubmersionIcons.tankSurfaceSupply` |
| `trim_placement.dart` | unreachable in practice (see Trim); grouped with back tank so the switch stays total |
| `figure_composer.dart` `_zonesForTankRole` | `const []`, no artwork |
| `role_consumption.dart` | `null`, no consumption group |
| `tank_mod.dart` `usesDecoLimit` | `false` (bottom ppO2 limit) |
| query labels, conflict enum labels | the localized name |

Any other exhaustive switch the compiler finds follows the same rule: gas and
physiology treat it as back gas; cylinder and consumption sites leave it out.

### Tank editor (`tank_editor.dart`)

- A Surface Supply row hides the fields listed in Goal 3, gated on
  `_role.isCylinder`. `showPressures` is still honoured for other roles.
- Switching the role to Surface Supply keeps the hidden values in the
  editor's state for the rest of the edit, so switching back restores them.
  `_currentTank()` emits the hidden fields as null while the role is Surface
  Supply, so the dive form's unsaved state matches what the storage rule
  will write. (My call.)
- The gas mix is left as it was (air for a new row). A hose usually carries
  air but can carry nitrox from banks, so the mix stays editable.
- Choosing a preset or a cylinder cannot happen on this row (those controls
  are hidden), so the twin set and suit inflation auto-role paths are not
  reachable from it.
- The bulk tank specs editor hosts `TankEditor` too and gets the same
  behaviour for free.

### Cylinder configurations (`cylinder_config_item_editor.dart`)

The role picker offers Surface Supply (a "Hookah" configuration of hose plus
pony is a real setup). An item with the role hides preset and size fields the
same way and stores them as null. Applying such a configuration to a dive
gives a Surface Supply row. (My call.)

### Cylinders card (`cylinders_card.dart`, `cylinders_card_figures.dart`)

Per Goal 4. The row's title comes from the existing namer; with no volume and
no preset its size label is null, so only the role shows. The figure slot is
an empty box of the card's shared figure width. The gas used, loop use and
consumption items are already gated on `pressureMeasuresGasUse`-style checks;
they stay hidden because the flag is false. The new note uses a new l10n key
`diveLog_cylinders_surfaceSupplyNote`.

### Trim (`trim_scene_builder.dart`)

`_tanks` skips rows whose role is not a cylinder, so a hose never becomes a
trim element, whatever is stored on it.

### Gear

- `figure_composer.dart`: no zones, so a Surface Supply item draws nothing.
- `tank_cylinder_matching.dart`: rows whose role is not a cylinder are left
  out, so no gear cylinder is suggested or matched from a hose.
- The tank editor hides "My cylinders" and scan tag for the row (Goal 3).

### Transmitters (`transmitter_edit_page.dart`, transmitter writes)

The role picker and the agent-access transmitter write codec offer only
cylinder roles (`TankRole.values.where((r) => r.isCylinder)`). A stored
transmitter role of `surfaceSupply` cannot arise.

### Planner

A plan never holds a Surface Supply row: the plan engine sizes gas from
cylinder volumes, and a hose has none. Every way into a plan drops it, as
every way drops a suit inflation cylinder today: the What-if conversion, a
saved cylinder or configuration added to a plan, and a plan file import. The
agent-access plan field codec offers only breathing cylinder roles. When a
configuration with a hose is applied to a plan, the SnackBar that already
reports a left-out suit cylinder reports the hose too. If the converted dive
then has no cylinder, the What-if conversion behaves as for a dive with no
tanks. (My call.)

### Dive Lab

A Surface Supply row is not a candidate for the "lose a tank" intervention's
gas arithmetic (it has no volume); losing the hose is not modelled.
(Builder's call on how the sheet excludes it.)

### Insights

- `role_consumption.dart`: no group (switch arm above).
- Tank configuration: a dive with a Surface Supply row and no rebreather
  role or mode classifies as a new base, `TankBaseConfiguration.surfaceSupply`
  ("Surface supply"), checked after rebreather and before sidemount. Its
  other rows still add extras (stages, deco gas, multi gas). The Insights
  tank configuration card and any label map gain the value. (My call.)

### Data quality

Detectors that flag a missing size, a missing start or end pressure, or a
pressure anomaly skip rows whose role is not a cylinder. (Builder audits
`lib/features/data_quality/domain/detectors/`.)

### Import and export

- Diving Log (`divinglog_cylinder_systems.dart`): code 5 maps to
  `TankRole.surfaceSupply` in `_role`, and `_unmapped` returns null for it.
  A Logbook-level code 5 that no cylinder carries still writes its note, as
  the other roles do.
- UDDF round trip already stores the role by name and parses it with
  `TankRole.values`, so it needs no change beyond a test.
- Subsurface XML export writes a Surface Supply cylinder as ordinary open
  circuit gas (its default `use`).
- CSV, Excel and PDF exports print `displayName`, "Surface Supply".

### Downloads and re-parse

A dive computer never reports a hose, so the role is only ever set by the
diver (or a Diving Log import). A re-download or re-parse keeps a
diver-chosen role today; a test confirms a Surface Supply role and its null
volume survive a re-parse of the same dive. (Builder verifies the existing
role preservation path covers it.)

### Localization

New keys `enum_tankRole_surfaceSupply` and
`diveLog_cylinders_surfaceSupplyNote` are added to every ARB locale, following
the repo's existing process for new keys, and the generated localizations
are regenerated.

## Testing

TDD per the repo. At minimum:

- `TankRole` flag tests for the new value (breathing, bottom gas, no
  pressure use, not a cylinder, unmeasured).
- Consumption: a dive whose hose row carries a stale volume and pressure
  drop gets no SAC, gas used or reference cylinder from it; a hose plus a
  bailout cylinder still gets the bailout's per-cylinder figures.
- Deco and oxygen exposure: a hose on EAN32 changes CNS and NDL exactly as a
  back gas cylinder on EAN32 does.
- Tank editor widget tests: fields hidden for the role, restored on switching
  back within an edit, nulls written on save.
- Storage rule: the repository stores no cylinder data for a Surface Supply
  row written by the editor, the bulk role editor, a configuration apply, the
  Diving Log import and an agent write; a re-parse leaves the role and the
  nulls in place; the profile chart draws no pressure line for the row.
- Main supply: applying a hose plus pony configuration to a new dive replaces
  the starter cylinder.
- Cylinders card widget test: no figure, note shown, MOD and MND shown, no
  gas used.
- Trim and gear figure: a hose row adds no element.
- Tank configuration classifier: hose only, hose plus bailout, hose on a CCR
  dive.
- Diving Log import: code 5 gives the role and no note.
- Planner: the What-if conversion and configuration apply drop the hose.

## Left to the builder

- The glyph's exact drawing, within the existing glyph grid.
- The per-site audit of `isUnmeasuredBreathingGas` and data quality
  detectors, under the rules above.
- How the Dive Lab sheet excludes the row.
- Test file placement and names.
