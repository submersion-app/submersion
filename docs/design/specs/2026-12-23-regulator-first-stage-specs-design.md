# A regulator set shows its first stage's specs (issue #5807)

## Problem

A regulator and a first stage offer the same spec fields. A regulator
assembled from parts still shows and stores its own copies, so a fact typed on
the set never reaches the first stage it describes, stays behind when the
stage moves to another set, and can contradict the stage.

## Goal

- For a set with a first stage, these facts live on the first stage only.
- The set shows them, and its filters and catalogue review use them.
- Values already typed on a set can be moved, and none disappear unseen.

Not in scope: rolling up other shared facts (a BCD's lift from its wing, a
camera's depth rating from its housing), and any change to a regulator without
a first stage part, which keeps its own fields as today.

## Terms

- **Set**: an item of type `regulator` with at least one direct part of type
  `firstStage`. Its status does not matter: a retired stage still counts while
  it is a part. A stage inside a part of the set does not count.
- **First-stage keys**: `connection`, `din_thread`, `cold_water_rated`,
  `environmentally_sealed`, `lp_ports`, `hp_ports`. DIN thread (#5808) came
  after the issue was written. Defined once, beside the attribute catalogue.

## Approaches

1. **Work it out on read (chosen).** The set stores none of these values; one
   shared rule supplies the stage's.
2. Keep copies on the set and update them. Rejected: they can still disagree,
   above all after a sync.
3. Only hide the set's fields. Rejected: filtering regulators by DIN would
   miss sets, and catalogue facts would still land on the set.

No schema change and no migration.

## Decided with the maintainer

- Values already on a set get a notice with a Move action.
- Cold-water rating follows the first stage, like the other keys. A second
  stage keeps its own rating on its own page.

## Design

### Detail page

The set's Details card shows a block per first stage, in part order: a heading
"From first stage: <name>" that opens the stage's page, then the stage's
values, read-only. A stage with none reads "No details entered yet". The
Details editor shows the same blocks in place of the six inputs. Both follow
the parts as the sitting has them, so a stage added while editing counts at
once.

### Values still on the set

While a set holds a value of its own for any of these keys, the Details card
shows a notice listing them, with **Move to first stage**. This is a standing
rule rather than a one-time step: the values can also arrive from an import,
from a device on an older version, or when a stage is added to a regulator
that had none.

- The page changes nothing while locked. Move starts editing, opens Details
  and holds the change until Save; Cancel discards it.
- One stage, and no value that differs from it: moved without a question.
- Otherwise a sheet shows a block per stage, each with a tick when there are
  several. Under a stage it lists only the fields that differ, with both
  values to choose from; the stage's value starts chosen.
- Save writes the stage or stages and removes the set's six values, in one
  transaction and one History entry, which reverts as one.
- The held change names its stage by id, so it is still written if that stage
  is taken off the set later in the same sitting.

Values not moved stay stored, unused by the page, filters or catalogue. They
show again if the set loses its first stage.

### Catalogue

With **one** first stage, the offer is built from the set with the stage's
values in place of its own, so the ticks, declines and updates follow today's
rules. Applying splits the ticked rows: brand, model and other attributes go
to the set, the first-stage keys to the stage. The link and the answers stay
on the set. As today, a field is written only while it still holds the value
the review showed.

- Editor: the stage's part is held until Save.
- Bulk review list: the stage is read again before writing, and both items are
  written in the existing transaction.

With **several** first stages the set's offer leaves these keys out, since the
record does not say which stage it describes. Each stage can take a catalogue
record of its own. What the diver last saw of these keys is kept as it was,
so a change to them is still offered once the set has one stage again.

**Suggest a model** lists the specs the page shows: the stage's values with
one stage, and none of these keys with several.

### Filters

The equipment query's `attributes` relation yields, for a first-stage key on a
set, the rows of its first stages, and otherwise the item's own rows. The
equipment list, the dive filter, Explore and typed queries all read this
relation, so one change covers them. A set with several stages matches when any
of them does.

- The compiler appends further conditions to a relation's join, so the join is
  parenthesised.
- The relation also declares `equipment_components` and `equipment`, so a part
  added, removed or retyped refreshes the lists.
- A past dive matches through the set's parts as they are now, as its other
  gear attributes already do. The first stage's own row on the dive is
  unaffected.

### Other readers and writers

- Agent writes: setting a first-stage key on a set is refused, naming the
  stage to write to. Repeating a value the set already stores, or leaving it
  out to clear it, is allowed.
- CSV, UDDF, sync and agent reads keep describing what each item stores.
- Cloning a set copies what the set itself stores, as today.

## Testing

- Rule: no stage, one, several; retired stage; nested stage; other types.
- Query: DIN and thread filters match a set through its stage and ignore the
  set's leftover value; list and dive filter; a parts change refreshes.
- Move: empty stage, equal values, differing values, several stages, Cancel,
  one History entry and its revert.
- Catalogue: editor and bulk, one and several stages, a value changed since
  the review, declines and updates.
- Agent: refusal, repeat, clear.
- Widgets: the locked card, editor and notice, at phone and desktop widths.

All new text goes through the l10n files in every supported language.
