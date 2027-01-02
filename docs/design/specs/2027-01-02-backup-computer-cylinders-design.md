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

An unmatched cylinder is left out on its own only if every computer that lists
it counts as a backup **and** it holds nothing beyond its mix, size and role:

| It holds | Left out by the setting | Bulk removal |
| --- | --- | --- |
| Nothing | yes | yes |
| A pressure, a pressure series, a usage time, a gas switch or an event | no | only when ticked |
| A value or name the diver set, linked gear, a tagged cylinder, a trip cylinder or a fill card | no | never |
| Nothing but the gear link or name the transmitter registry gave its channel | yes | yes |
| Nothing, but it is the gas a computer that lists it was set to | no | never |

`cylinderHolds` reads what a cylinder holds, and `soleGasOf` picks the gas a
computer was set to, for both the merge and the bulk removal. Each cylinder is
judged by the computers that list it, its own and those sharing it, not by the
dive's: a dive merged earlier can hold several. A merge stamps its dive's
computer on every cylinder it copies but leaves each with its source, so the
computer that source names decides whose a cylinder is, and the row's own
computer only where the source names none. The gas any of them was set to
stays. One the diver added by hand belongs to no computer. Before a merge it
is told apart by having no computer, source index, source or transmitter: a
file import names the computer on the dive only, and the source on its
cylinders. After a merge every cylinder carries the computer, so the bulk
removal takes only those with a source index, which leaves file imports alone.

An edit is read from the hand-set marks and, for edits older than the marks and
for the working pressure, material and preset, which have none, from the change
log. `cylindersEditedInLog` takes these changes for the diver's:

- a save on the dive page, a bulk edit, the dive table and a connected agent;
- a change no operation claims, and a working pressure, material or preset that
  arrived by sync, unless the cylinder holds just what its transmitter's
  registry entry says, which **Apply to existing dives** writes unclaimed;
- any of these made before a merge, on the cylinder the merge copied from.

An edit that is in neither cannot be recognized, nor can one to the last three
values whose dive was then merged on another device: the log here does not say
which cylinder became which.

A dive never loses its last cylinder to breathe from. If the primary dive has
none (a suit inflation bottle and an untouched starter cylinder do not count),
nothing is left out.

## Decisions

- **The primary recording's cylinders always count.** When the backup computer
  is the only or the primary source of a dive, its cylinders are treated like
  any other computer's, in the merge and in the bulk removal. Alternative:
  drop them in favor of the other computer's. Rejected, because the diver
  chose that recording as the primary one. Cylinders entered by hand count as
  the primary's in the same way: a backup merged into a dive logged by hand
  with a cylinder adds no extras, even if it was the only computer worn.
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
- **A computer keeps the gas it was set to**, also when others of its
  cylinders matched: the diluent, else the first back gas, else the first one
  breathed from, which is the order the analysis looks in. The
  analysis of a single computer's recording uses only the cylinders of that
  computer and falls back to air without one, which would show wrong ppO2, CNS
  and decompression. The diver can still untick it in **Combine dives**.
- **A cylinder with readings is kept, not asked about, during a download.** A
  download can merge dozens of dives, and a question per dive would stall it.
  Keeping is the choice that loses nothing. **Combine dives** shows it, with a
  note that it has readings.
- **The bulk removal judges each dive again** inside the transaction that
  removes from it, so a cylinder edited or read since the count was shown, here
  or by a sync, stays. It drops the dive's safety review, which was graded on
  the removed cylinders.
- **An unrecorded sharing counts as possible.** A merge records the computers
  that share a cylinder, but not a recording that names none. When such a
  recording was merged into the backup's dive, the backup's cylinders stay.
- **The bulk removal is a separate action** and does not run when the switch is
  turned on. Turning on a setting should not change past dives.
- **The import switch is offered only where one dive computer is the source.**
  A file can mix several computers, so those imports follow the setting of
  each computer.
- **Merging two records of one computer keeps the mark** if either has it. The
  lists that name computers by id, the ones sharing a cylinder and the ones
  whose cylinders were removed, move to the kept record with the cylinders.
- **The import switch belongs to the computer it was set for.** When the next
  download in the same wizard comes from another one, that computer's setting
  applies again.
- **The minimum sync version is unchanged.** An older version that does not
  know the column merges as it does today.

## Out of scope

- Finding the same dive when a clock is wrong (#6392).
- Changing the gas list on the dive computer.
