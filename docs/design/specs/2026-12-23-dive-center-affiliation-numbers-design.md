# Dive center affiliation numbers

Issue: [#5661](https://github.com/submersion-app/submersion/issues/5661)

## Intent

Agencies give each affiliated dive center its own number, such as "SSI Dive
Center #810100". Today a diver can keep one only in the center's notes, and
SNSI cannot be chosen as an affiliation at all. A diver should be able to
record a number for each affiliation and see it on the center's page.

## Goals

- An optional number for each affiliation.
- Any agency the app knows, or a custom one, can be an affiliation.

## Non-goals

- The number does not appear in the list, table columns, map, filters or
  search, and nothing checks it against an agency.
- No change to the online import: none of its centers has a number.
- Existing affiliations are not rewritten. "SDI/TDI" stays one choice.

## Approaches

**Storage.** Chosen: a new nullable column on `dive_centers`. The existing
`affiliations` text stays as it is, so everything that reads it is untouched.
Rejected: a synced child table (sync, conflict and export work out of
proportion to a value that is only displayed), and packing the number into
`affiliations` (it would leak into the list, map and search, and older app
versions would show it as an unknown agency).

**Editor.** Chosen: keep the chips, add "More agencies", and show a number
field for each selected agency. Rejected: one row per affiliation, which
takes more taps for the common agencies.

**Center's page.** Chosen: the number inside the existing chip. Rejected: a
line per affiliation, which takes more space.

## What the diver sees

**Editor** (the header card's affiliations block):

- The 11 chips stay, in their order. Any other selected affiliation follows
  them as a selected chip, so an imported "TDI" can now be seen and removed.
- A last chip, "More agencies", opens the certification agency picker,
  including its "add custom agency" entry. "Other" is not offered, since it
  names no agency. Picking an agency already selected changes nothing.
- Under the chips, one optional text field per selected affiliation, labelled
  "SSI center number", up to 40 characters.
- Deselecting an agency hides its field. Selecting it again before saving
  brings the number back; saving without it drops the number.
- A number being typed keeps its agency chosen if a sync removes that agency
  from the center meanwhile.

**Center's page:** the chip reads "SSI #810100". An affiliation without a
number reads "SSI", as today. A label too long for one line wraps, so the
number at its end is never cut off.

## Data

- `dive_centers.affiliation_numbers`, nullable text: a JSON object from the
  affiliation, spelled as in `affiliations`, to its number. Null when there
  are none. Text that is not such an object reads as no numbers.
- One helper cleans the numbers on every save: trims, drops a leading `#`,
  and drops blanks and any number whose affiliation is gone. It runs in the
  repository, so every way of saving a center follows the same rule.
- An affiliation is stored as the agency's name, as today. A comma in a
  custom agency's name becomes a space, because `affiliations` is comma
  separated. Renaming or deleting the custom agency later does not change
  centers that already use its name.
- Migration: one additive rung plus its `beforeOpen` backstop, no backfill.
  The sync floor rises to the same version: an older app drops the numbers,
  and after it updates, its next edit of the center would send them as none
  and erase them on every device.
  The version is the first one free of `main` and open PRs, 550 on 2026-12-23,
  checked again before the PR opens.

## Everywhere a center is copied or listed

- Sync carries the column with the row. The conflict screen gets a label for it.
- The table editor rebuilds the whole center when a cell changes, so it must
  pass the numbers through.
- UDDF export and import carry the numbers beside the affiliations.
- Agent access includes the numbers when it reads a center. Writing them that
  way is not part of this change.
- New text is translated in every language the app ships.
- The user guide's dive center section describes the field.

## Testing

Tests first for: the cleaning helper, the migration and its backstop, the
repository round trip, a table edit keeping the numbers, the UDDF round trip,
the editor (extra chips, the picker, number fields, deselect and reselect)
and the center's page chips. The editor and page are also checked at phone
width with one affiliation and with many.

## Left to the builder

File layout, key names and exact field spacing, following
`docs/developer/ui-conventions.md`.
