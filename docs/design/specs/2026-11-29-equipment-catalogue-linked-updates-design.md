# Updates to linked catalogue records, for gear and sites

Date: 2026-11-29
Status: approach and decisions approved by the maintainer in the design
conversation, 2026-11-29; this document awaits approval
Program: `docs/design/specs/2026-11-27-equipment-catalogue-program.md`,
phase 4 (issue #5118)
Release: v1.8.7

## Why

The program's second rule: a value the diver holds is never overwritten
silently. Phases 1 to 3 honour it by offering catalogue values only for
fields the diver left empty (and, in the gear review sheet, by showing a
differing value unticked). What they cannot do is notice that the
catalogue itself changed. When a catalogue release corrects a record (a
wrong weight, a renamed model, a fixed depth for a site), a diver linked to
that record never hears of it unless the field happens to be empty.

Phase 4 tells the diver when a linked record's value changes where they
already hold one, shows the new value beside theirs, and lets them take it
or keep their own. It covers gear (equipment catalogue) and dive sites
(site catalogue).

How often: rarely. A catalogue release corrects a handful of records, so
the work reuses the review lists and sheets that already exist rather than
adding new screens.

## Goals

- Notice that a linked record's value changed since the diver last saw it,
  for gear and for sites.
- Offer the new value beside the diver's, with what the catalogue said
  before, in the review sheets that already exist.
- Tell a value the diver took from the catalogue (offer the correction
  ticked) from one they typed themselves (offer it unticked).
- Remember the diver's answer, so a kept value is not offered again until
  the catalogue changes it again.

## Non-goals and anti-goals

- No value is ever replaced without the diver ticking it and pressing
  Apply. Anti-goal: any path that writes a catalogue value over the
  diver's without a review.
- No flood at upgrade. Differences that exist today (a weight the diver
  measured, a site depth they logged) are not offered as "updates": only a
  change the catalogue makes after this release is.
- No offer when the catalogue merely stops stating a value: a record that
  drops a field never clears the diver's.
- A site's position is never offered to a site that has one, as today; an
  update to a record's position is not offered. Place fields keep following
  the place rule (offered only while the site is at the record's place).
- No new screen and no schema change.

## Approaches

1. **Remember the catalogue's values in the answers each item and site
   already carries (chosen).** Gear (`equipment.catalogue_answers`) and
   sites (`dive_sites.catalogue_answers`) each hold a synced JSON record of
   what the diver settled about catalogue records. It gains, per record,
   the value of each field the diver last saw. No schema change; it syncs
   and merges as the answers do. It gives the "was" line and the
   ticked-or-unticked rule directly.
2. **Remember only when the record was last seen.** Tells that something
   changed, not which value or what it was before: no "was", and no way to
   tell a taken value from a typed one. Rejected.
3. **A separate synced table of remembered values.** A schema change and a
   new sync table for no gain over the answers record. Rejected.

## Decisions (the maintainer's)

- **A: remember what the catalogue said.** Offer only when a later
  catalogue moves away from the remembered value. A diver value that still
  equals the old catalogue value arrives ticked; one the diver typed
  arrives unticked.
- **Existing site links: a one-time silent catch-up (1).** Site links
  shipped in earlier releases and remember nothing. After the upgrade, once
  the site catalogue is read, the app records the current catalogue values
  for every linked site: one write per site, synced, and kept out of the
  change history. Corrections after that are offered; differences that
  exist today are left alone. Gear links exist only in unreleased builds
  (phases 1 to 3 also ship in v1.8.7), so the same catch-up covers them
  with no separate path.
- **Updates get their own section (option 1).** In the gear review list
  ("Catalogue details for your gear") and in the site list ("Fill gaps"), a
  section "Updated in the catalogue (n)" sits between the sure section
  (Same model / Same site) and Check these.

## What is remembered

Each answers record gains `seen`: for a record id, the record's value of
each field it stated when the diver last saw it, in a canonical form:

- **Gear:** `brand`, `model` and each curated attribute key, as the offer
  compares them (`catalogueComparableText`, `catalogueComparableValue`:
  numbers in canonical units, text trimmed).
- **Sites:** each `CatalogueGapField` except `position`, as the fill writes
  it: depth as the min and max pair, lists (entry methods, site types)
  sorted, text trimmed, website as `catalogueWebsiteText` gives it, body of
  water as the record holds it (see Left to the builder).

`seen` follows the answers' existing rules: unknown keys survive a rewrite,
equal answers encode alike, and a reader that does not know `seen` keeps it
untouched.

**Each `seen[R]` carries the catalogue's date** (my call, from the builder
check). Devices can hold different catalogues: gear downloads newer
releases per device (and the web build has only the bundled copy), and
devices on different app releases bundle different site catalogues. With
`seen` synced but the catalogue not, a device with an older catalogue would
offer the old value back as an "update", and each Apply would rewrite
`seen` from its own copy, so two devices would undo each other. So
`seen[R]` stores the `generated_at` of the catalogue its values came from
(the equipment catalogue file's `generatedAt`; the site catalogue file's
`metadata.generated_at`, kept on import in the catalogue's meta row beside
its version). A device whose catalogue is older than the stored date
neither offers an update for R nor rewrites `seen[R]`; one whose catalogue
is the same date or newer behaves as described here.

**When it is written** (always for the record the item or site is linked
to, after the write; every field the record states now):

- the item or site is linked or relinked (any path: the gear editor's
  review, the gear review list, Fill gaps, the site editor);
- the diver answers a review of its record: Apply (ticked fields taken,
  unticked ones kept) or No thanks;
- the one-time catch-up (below).

**When it is dropped:** Not this model drops `seen` for that record; an
unlink drops it for the old record. A later relink starts afresh.

## When an update is offered

For an item or site linked to record R (for gear, only while its names
still name R, as phase 3's `catalogueNamesRecord` decides), field F is an
**update** when all of these hold:

- R states F now, with value N;
- `seen[R][F]` exists, with value O, and N differs from O;
- the diver's value V is not empty (an empty or estimated value is a gap,
  offered by the existing rules) and differs from N.

The update row starts **ticked when V equals O** (the diver's value came
from, or agrees with, the old catalogue value) and **unticked otherwise**.

Not updates: a field R newly states that `seen` lacks (no baseline: shown
in the review sheet as a differing value, as today, but not listed); a
field R no longer states; a value that already equals N.

## Answers

An update is settled only by a choice the diver made while seeing it (my
call, from the builder check):

- **In the review sheet, Apply** with the update ticked: the field takes N
  (only while it still holds V, as phases 1 and 3 check), and `seen[R][F]`
  becomes N. With it unticked ("keep mine"): the field keeps V and
  `seen[R][F]` becomes N, so it is not offered again until R changes F
  again.
- **In the review sheet, No thanks** on a linked item or site: every
  offered update is kept (`seen[R][F]` becomes N for each) and gaps are
  declined as today.
- **From the list's Apply** (a ticked row): only the row's ticked-by-default
  fields are applied and settled. An update that starts unticked is
  neither taken nor kept: it stays offered, and the row stays in the
  section, until the diver answers it in the sheet.
- Gaps and updates of the same record appear in the same row and the same
  sheet.
- `seen` is rewritten only for the fields settled, never wholesale from a
  record the device holds in an older version (see the catalogue's date
  above).

## Where it shows

Gear:

- **Review list** (phase 3 page): a linked item with at least one update
  goes to "Updated in the catalogue (n)", whatever gaps it also has. A row
  names the item (name, brand and model, type) and its changes ("Changed:
  Dry weight 0.25 kg (yours 0.20 kg)", in the diver's units), and its
  section tick ticks every row. A row starts ticked when at least one of
  its fields starts ticked; its tick applies those fields only (see
  Answers); the sheet lets the diver choose field by field.
- **Review sheet:** an update row shows Yours and Catalogue, with the old
  value under the catalogue's ("was 0.20 kg").
- **Editor line:** the gear editor's catalogue line shows for a linked item
  with updates, with Review.
- **Notice:** the gear list notice counts pairs with updates as it counts
  others, and a new update makes a new pair key, so a dismissed notice
  returns.

Sites:

- **Fill gaps:** the same "Updated in the catalogue (n)" section for linked
  sites with updates. As today for sites, a row starts ticked only when its
  record is verified (`CatalogueTrust.verified`); a researched record's
  updates arrive unticked (my call, keeping `preTicked`'s rule).
- **Site types** (my call, from the builder check): types live beside the
  site, and the diver may add their own. For this field V is the site's
  types that the record ever stated (those in O or N), not all of them, so
  a type the diver added never makes the row start unticked. Taking N adds
  N's types the site lacks and removes only types that were in O, are gone
  from N, and the site still has. A type the diver added is never
  removed.
- **Comparison sheet:** update rows show the site's value beside the
  record's, with the old value.
- **Site page line** and the **Sites notice** behave as they do for gaps.

## The one-time catch-up

- For each item or site linked to R whose answers hold no `seen[R]`, write
  `seen[R]` from R's current values. Records already in `seen` are not
  touched; nothing else in the answers changes.
- Gear runs once the equipment catalogue is read (bundled or fetched);
  sites once the site catalogue is read. It runs again on each launch but
  finds nothing to do once every link is seeded, and it seeds links that
  arrive by sync from a device that has not run it yet.
- The writes are marked for sync like any edit and are kept out of the
  change history: they are not something the diver did.
- **It must not lose an answer the diver gave on another device.** The
  answers column syncs as one value. A catch-up write made from answers
  this device read before a sync pull could overwrite a newer answer (a
  Not this model, a decline) made elsewhere. When sync is set up, the
  catch-up writes only after a sync pull has completed in this session; if
  none happens (sync on launch is off, the device is offline, a pull
  fails), it waits, and runs after the next successful pull, manual or
  automatic (my call, from the builder check). When sync is not set up it
  runs at once. It reads the answers inside the same transaction it writes
  them in. Waiting costs nothing: a catalogue downloaded in the meantime is
  recorded with its own date, and only a newer one offers updates.
- A shared library site this profile may not edit is skipped, as Fill gaps
  skips it.

## Constraints

- No schema change; `seen` lives in the existing answers JSON.
- Every value shown in the diver's units; every string in all 12 ARBs; no
  em or en dashes; spacing and colours from the UI conventions.
- Build for the whole range: a diver with 300 linked items or sites and a
  release that corrects one record; a diver with none.
- Works on the web build (bundled catalogues only).

## Calls made in the design (open to the maintainer)

- A pair with both gaps and updates goes to the updates section.
- A field without a remembered value is never listed as an update, even
  when it differs (it would be a pre-existing difference).
- Unticked at Apply means "keep mine" and moves the remembered value, so
  the same change is not offered twice.
- Position updates are not offered for sites (the existing rule that a
  site's own position is never offered over).
- The catch-up waits for a completed sync pull when sync is set up, however
  long that takes.
- `seen[R]` carries the catalogue's date; an older catalogue neither offers
  nor rewrites.
- The list's Apply settles only ticked-by-default fields; an unticked update
  stays offered until answered in the sheet.
- Site updates from a researched (unverified) record arrive unticked.
- Site types compare and change only the types the record stated; a type
  the diver added is never removed.

## Left to the builder

- The exact canonical forms and their encoding in `seen`, and a test that
  each field's form round-trips through the answers JSON.
- Body of water: the fill writes a localised sea name in place of the
  record's English one. Compare the diver's value with the old remembered
  value in the form the fill wrote, so a taken value is recognised.
- How the catch-up is kept out of the change history (the change-log
  scope's existing mechanism for writes the diver did not make).
- Where the catch-up is triggered from (a provider listening for the
  catalogue and the sync state), and its tests.
- Copy for the new strings, in all 12 languages.
