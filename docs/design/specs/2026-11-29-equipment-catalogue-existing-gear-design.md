# Equipment catalogue phase 3: existing gear (design)

Program: `docs/design/specs/2026-11-27-equipment-catalogue-program.md`,
phase 3. Release: v1.8.7. Issue: opened from this design.

## Why

Phase 1 links one gear item at a time, from the editor's catalogue line.
A diver who brought an inventory in (an import from another logbook, or
years of logging before the catalogue existed) has many items that were
never linked, and reaching each through its editor is the typing the
program set out to remove. The phase 2 catalogue (2273 records) is now
broad enough to match most of what divers own.

A sample: the maintainer's own log holds 51 items, 46 with brand and model.
18 match a catalogue record exactly, 8 are near misses (a model name with
extra words), and 25 have nothing to match (hoses and knives are not
catalogue types; some makers are not in the catalogue yet).

## Goals

- One list of the diver's gear items that a catalogue record matches, with
  what each record would add, to apply in bulk or one by one.
- Matches the app is sure of arrive ticked; near misses are listed for the
  diver to confirm.
- Nothing changes until the diver applies, and applying never replaces a
  value the diver holds.

## Non-goals and anti-goals

- No fuzzy spelling matches ("Perdx 2"): a wrong pairing costs a check
  every time, a missed one only stays manual. (Maintainer's call.)
- No matching across types, and never a change to an item's type.
- Not phase 4: a linked record's *changed* value where the diver already
  holds one is not offered here.
- Anti-goal: a pre-ticked row that is wrong. Only an exact match is ticked.

## Approaches

| Approach | Trade-off | Picked |
|---|---|---|
| A gear twin of the site check ("Check sites against built-in catalogue", #4549): a gear pairing service, a review page laid out like the site one, rows using phase 1's offer rules, review sheet and answers | Sites untouched; the two pages look and behave alike; the page layout (about 230 lines) is written twice | **Yes** (maintainer's choice) |
| One shared review list for sites and gear, refactoring the site page into a generic list with adapters | Less duplicated UI, but reworks shipped, tested site code, and the rows share little (positions and distances against brand, model and type) | No |
| No list page: a mark on gear rows and one "link all exact matches" action | Lighter, but near misses have nowhere to be reviewed together | No |

## Matching (maintainer's rules 1 and 2)

An item takes part when it is not linked (`catalogueId` null). A linked
item takes part only while its brand and model still name its record (the
widened test below) and the record now offers a value for a field the item
has empty and has not declined (the catalogue learned more since it was
linked), like a linked site; it always sits in **Same model**. A linked
item whose names no longer name its record (renamed by an import or an
agent write, which keep links) is left off the list, so the old model's
values are never offered ticked to what is now a different product. Items
of every status take part.

For an unlinked item of type T:

- **Same model (ticked):** `EquipmentCatalogue.resolve(T, brand, model)`
  finds one record (maker by name or alias, model by name or alias, as
  phase 1's offer line does).
- **Check these (unticked):**
  - **Rule 1, extra words.** Same maker (by name or alias) and type, and
    every word of the shorter model name appears as a whole word in the
    longer one ("MTX-R" in "MTX-R 2nd stage"; "Mk 2" does not match "Mk 25").
    Words are the runs of letters and digits after the catalogue's name
    normalisation (case folded, "+" read as "plus").
  - **Rule 2, no brand.** The item has no brand, and its model (or its name,
    when it has no model) equals exactly one record's model or alias of
    type T, across makers.
  - When rule 1 finds several records, the one sharing the most words wins;
    a tie offers nothing (the diver links it in the editor).
- A record the diver said is not this item (`catalogueAnswers.notSame`) is
  never offered for it. A pairing whose offer is empty (nothing to add and
  the item already linked) is not listed.
- Several items may link to one record (two identical first stages). No
  record is "claimed" by an item, unlike sites.

## A near-miss link stays live (maintainer's call)

Phase 1 treats a link as live only while the item's brand and model name
its record exactly (`catalogueIdAfterRename`); the manufacturer card, the
editor's linked line and the save-time check all use it. A rule 1 match
("MTX-R 2nd stage" against "MTX-R") never passes that, so a link made from
**Check these** would be hidden everywhere. The test is widened: brand and
model name a record when they resolve to it exactly, **or** the maker
matches (name or alias), the type matches, and the rule 1 extra-words test
holds between the item's model and the record's model or an alias. The
diver's model text is kept. All three phase 1 callers take the widened
test through `catalogueIdAfterRename`, so a near-miss link shows its
manufacturer pages, its linked line and Unlink, and survives a save that
leaves brand and model naming it. A rule 2 link already passes (the empty
brand is filled from the record and the model equals the record's).

## The list

- **Entry:** **Check gear against equipment catalogue** in the Gear page's
  overflow menu.
- **Notice:** a line above the gear list, "Catalogue details are available
  for your gear", with **Review**, shown when the list holds a pairing the
  diver has not seen since last dismissing the notice (per diver,
  remembered on the device, as the site notice is). Dismissing hides it
  until a new pairing appears, such as after a catalogue update.
- **Page "Catalogue details for your gear":** two sections, **Same model
  (n)** and **Check these (n)**. A row names the item (its name, brand and
  model), the record (maker and model) when it differs, the type, and what
  applying would add ("adds: links, sealed, 4 LP ports"). A tick per row; a
  select-all per section.
- **Apply** acts on the ticked rows: each item is linked and its empty
  fields that the row offers are filled; nothing the diver holds is
  replaced, and the name and notes are never touched. One bulk change-log
  operation for the batch, as the site list uses. A snackbar says how many
  items were linked and filled. A row left unticked stays for next time.
- **Tapping a row** opens phase 1's review sheet for that pairing
  (`showGearCatalogueReview`): differing values can be ticked on purpose
  there. Its **Apply** applies that row alone; **Not this model** records
  the answer and removes the row; a sheet closed without a choice keeps the
  row. For an already linked item the sheet offers **No thanks**, which
  declines the offered fields for that record (phase 1's `declined`
  answer) and removes the row.
- **Empty states:** with no pairings, the page says the catalogue has
  nothing for the diver's gear yet and that new models arrive with
  catalogue updates. While the catalogue loads, a progress indicator.
- Answers and links already sync (phase 1's `catalogue_id` and
  `catalogue_answers`); no schema change.
- Works on every platform, web included (the bundled catalogue).

## Scale

A diver with 300 items: pairing reads the indexed catalogue once per item
and type, in memory; the list is lazy. A diver with 5 items and no matches
sees the empty state; the notice never shows for them.

## Calls made in the design (open to the maintainer)

- Linked items take part only for new empty-field values, and only while
  their names still name the record.
- Items of every status take part (retired, sold and wanted gear too).
- Several items may link to one record.
- A tie between near-miss candidates offers nothing.
- A record in `notSame` is excluded before the tie-break.
- An estimated weight or buoyancy (phase 2) counts as empty, so a record's
  real figure is offered over it, as in the editor.
- Shared items take part as the site list's shared sites do: those the
  diver may edit.

## Left to the builder

- Copy for the strings, in all 12 languages.
- Where the pairing lives (a domain service next to phase 1's
  `gear_value_estimate.dart` and offer code) and its provider wiring.
- The per-row "adds" summary wording, reusing phase 1's offer rows.
