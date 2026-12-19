# Air and water temperature in bulk edit (#5888)

## Why

A diver who imported estimated air temperatures (Martin, from Diving Log)
finds the Open-Meteo values better, but Fetch Conditions only fills an empty
air temperature and bulk edit has no air temperature row. The only way to
replace the estimates today is editing the SQLite database by hand. This is
a one-time cleanup for divers whose logbook came from another app.

## Approaches

1. **Air temperature in bulk edit (chosen).** One gated row; switched on and
   left blank it clears the value. The diver selects the dives, clears air
   temperature, then runs Fetch Conditions on the selection, which fills the
   now empty column. Reuses two existing flows, and bulk edit already has
   undo. Trade-off: a cleared dive the archive has nothing for (no location,
   or a gap) is left with no air temperature.
2. **"Replace existing air temperatures" on fetch.** A checkbox in the fetch
   confirm dialog, off by default. Keeps a dive's value when the archive has
   nothing, but needs a new repository write, a different candidate count and
   an undo for a fetch run, which does not exist today. Not chosen: about
   three times the work for a rare, one-time cleanup.
3. **Both.** Not chosen, for the same reason.

## Design

- **Air temperature** joins bulk edit as a gated number row at the top of the
  Weather group, where the single-dive editor puts it.
- **Water temperature** joins as a gated number row in the Conditions group,
  after water type (agreed in design: added beside air temperature).
- Both follow the established gated-row behaviour: off leaves every dive's
  value untouched; on with a number writes it to every selected dive; on and
  blank clears it.
- Both are entered and shown in the active diver's temperature unit
  (`UnitFormatter.temperatureSymbol`, `temperatureToCelsius`) and stored in
  Celsius. Negative values are allowed (ice and altitude diving).
- The mixed-values hint and prefill follow whatever the other numeric rows do
  when the selected dives disagree.
- Undo comes from the existing bulk edit snapshot, which restores each dive's
  whole row.

## Non-goals

- No change to Fetch Conditions: it still only fills empty values.
- No provenance for air temperature (computer reading versus typed or
  imported); nothing records it today.
- Surface pressure is already in bulk edit; nothing to add.

## Builder's calls

- **Rules:** neither temperature becomes a field a dive rule can set. Adding
  a `BulkField` makes it rule-settable by default, so both are excluded from
  `kRuleSettableDiveFields`, as notes and site are. (Decided for air
  temperature in design; water temperature follows the same choice.)
- The table editor's `DiveField` to `BulkField` map needs no entry unless the
  table editor already edits these columns through bulk edit.
- Any other exhaustive switch over `BulkField` (labels, agent writes) gets an
  entry as the compiler requires.
