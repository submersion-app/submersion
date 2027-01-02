# Extra cylinders of a backup computer: design

Date: 2027-01-02. Issue: #6410.

## Why

Merging the recording of a second computer adds every cylinder of it that
matches none of the primary computer's. A backup computer often has gases
programmed that were never on the dive, so each such gas becomes a cylinder
with no pressure, no gas switch and no use. On a CCR logbook with a backup
computer this affects most dives, and the cylinders can only be removed dive
by dive.

## What changes

1. **A computer can be marked as a backup** (`dive_computers.is_backup`,
   schema 840, synced, off by default). The switch sits on the computer's page.
2. **Merging leaves out** the cylinders only a backup computer lists.
   This covers the dive computer download, the cloud imports that merge
   through the same service, and **Combine dives**.
3. **Combine dives** lists the unmatched cylinders with a tick each. The
   ticks start as the setting would decide, and the diver has the last word.
4. **The import options** of a dive computer download have a switch, preset
   from the computer, that changes the choice for that import only.
5. **Past dives:** the computer's page removes the extra cylinders of dives
   merged earlier. It shows how many cylinders on how many dives first, and
   the run is one History entry with one Undo.

Without the mark, merging works as before.

## Rules

A cylinder is *unmatched* when `DiveConsolidationBuilder` found no cylinder
of the primary dive for it. Matching itself does not change, so a matched
cylinder still contributes its pressure series.

An unmatched cylinder is left out on its own only if its computer counts as a
backup **and** it holds nothing beyond its mix, size and role:

| It holds | Left out by the setting | Bulk removal |
| --- | --- | --- |
| Nothing | yes | yes |
| A pressure, a pressure series, a usage time, a gas switch or an event | no | only when ticked |
| A value or name the diver set, linked gear, a tagged cylinder, a trip cylinder or a fill card | no | never |
| Nothing, but no cylinder of its computer matched and it is the gas that computer was set to | no | never |

`cylinderHolds` reads what a cylinder holds, and `soleGasOf` picks the gas a
computer was set to, for both the merge and the bulk removal. Each cylinder is
judged by its own computer, not by the dive's: a dive merged earlier can hold
several. One the diver added by hand belongs to no computer.

A dive never loses its last cylinder to breathe from. If the primary dive has
none (a suit inflation bottle does not count), nothing is left out.

## Decisions

- **The primary recording's cylinders always count.** When the backup computer
  is the only or the primary source of a dive, its cylinders are treated like
  any other computer's, in the merge and in the bulk removal. Alternative:
  drop them in favor of the other computer's. Rejected, because the diver
  chose that recording as the primary one.
- **"Combine dives" does not preselect a backup as primary.** The dialog
  defaults to the earliest dive. A backup that starts a few seconds before the
  main computer would then keep all its cylinders, so the earliest dive of
  another computer is preselected instead. The diver can still pick the
  backup. Alternative: leave the default and rely on the diver to notice.
  Rejected, because the setting would then have no effect by chance.
- **A left-out cylinder is recorded as removed** (`removed_cylinders`), as a
  cylinder removed by hand is, so a re-parse does not add it back. It does not
  come back by itself when the backup's source is split off later. Undoing the
  merge restores it. Alternative: keep left-out cylinders with the data
  source. Rejected as a second store for data that is a gas list entry with no
  reading.
- **A computer keeps one gas.** If none of a backup's cylinders matched, the
  one it was set to stays: the diluent, else the first one breathed from. The
  analysis of a single computer's recording uses only the cylinders of that
  computer and falls back to air without one, which would show wrong ppO2, CNS
  and decompression. The diver can still untick it in **Combine dives**.
- **A cylinder with readings is kept, not asked about, during a download.** A
  download can merge dozens of dives, and a question per dive would stall it.
  Keeping is the choice that loses nothing. **Combine dives** shows it, with a
  note that it has readings.
- **The bulk removal is a separate action** and does not run when the switch is
  turned on. Turning on a setting should not change past dives.
- **The import switch is offered only where one dive computer is the source.**
  A file can mix several computers, so those imports follow the setting of
  each computer.
- **Merging two records of one computer keeps the mark** if either has it.
- **The minimum sync version is unchanged.** An older version that does not
  know the column merges as it does today.

## Out of scope

- Finding the same dive when a clock is wrong (#6392).
- Changing the gas list on the dive computer.
