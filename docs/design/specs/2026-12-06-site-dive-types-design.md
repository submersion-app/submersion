# Dive types from the site: an editable mapping and per-site lists

Issue: #2026 (and #4411, which asks for the same outcome through rules).

## Intent

A site says a lot about the dive done there. A wreck site usually means a
wreck dive, a quarry a training dive, and one particular cenote a cave dive
while the cenote next to it is a cavern dive. Since #2070, assigning a site to
a dive adds the dive types that share a name with one of the site's types
(wreck, cave, cavern, and custom types named alike on both sides). Two gaps
remain:

1. The link between site types and dive types is fixed to name matches. A
   diver cannot say "Quarry adds Training" or "Cenote adds Cavern", nor switch
   a match off.
2. A link can only follow a site's types. Two sites of the same type cannot
   bring different dive types.

This feature closes both. It stays a default: the diver changes the types on
the dive as before.

## Goals

- An editable mapping per site type, for built-in and custom types on both
  sides, where name matches show as ordinary links that can be unticked.
- A per-site list of dive types that, once set, replaces what the site's
  types bring for that site.
- Every path that applies a site's dive types today uses both: the dive
  editor's site assignment, the data layer's site link (bulk site relink,
  imports that link sites) and the MCP dive write.

## Non-goals

- No change to saved dives. Nothing is backfilled; dive types change only
  when a site is assigned, as today.
- No change to the snap rules of #2070: additive, a later site takes back
  only what the previous site added, a type the diver touched is theirs, a
  dive never ends with no type.
- No rules-engine trigger. Rules run after import or creation, not on site
  assignment in the editor, so they cannot take back what a previous site
  added.

## Anti-goals

- An existing logbook behaving differently after the upgrade before the
  diver edits anything. With no mapping rows and no site lists, behaviour is
  exactly #2070's.
- A mapping that says one thing and does another: what the mapping screen
  shows ticked is exactly what a site of that type adds.

## Decisions (made with Eric)

- **Both pieces in one PR.**
- **Name matches are untickable (option B).** The mapping screen opens with
  the name matches ticked; unticking one is stored so it stays off on every
  device. Only differences from the name match are stored.
- **A site's own list replaces its types' dive types (option B).** A site
  never set follows its types' mapping; once set, its list is exactly what it
  adds, and "Use site type defaults" returns it to following.
- **The per-site list is one nullable column on `dive_sites` (option 1).**
  Null means "follow my site types"; a JSON list means "exactly these".

## Approaches considered

- **Mapping storage.** A column on `site_types` was ruled out: built-in site
  types are seeded by slug on every device and never synced, so an edit to
  built-in "Cenote" would stay on one device. The mapping is its own synced
  table.
- **Per-site storage.** (1) A nullable JSON column on `dive_sites`, chosen:
  it rides the site row through sync, the shared site library, exports and
  MCP records, and its null/list split is the follow/replace rule itself.
  (2) A `site_dive_types` junction plus an "own list" flag, rejected: a new
  sync arm, change-log entry, uniqueness backstop and export writers for a
  list set once per site, and a flag that could disagree with the rows.
- **Rules engine (#4411).** Rejected as the vehicle, above. This feature
  closes #4411's need without it.

## Data model

### `site_type_dive_types` (new synced table)

| Column | Type | Notes |
| --- | --- | --- |
| `id` | text PK | random id |
| `diver_id` | text, FK `divers` | the mapping is per diver, like custom types |
| `site_type_id` | text | built-in slug or custom site type id; no FK (built-ins are by slug, as in `site_site_types`) |
| `dive_type_id` | text | built-in slug or custom dive type id |
| `linked` | bool | true adds a link the name match lacks; false switches a name match off |
| `created_at`, `updated_at` | int | ms |
| `hlc` | text nullable | sync clock |

One row per (diver, site type, dive type): a uniqueness backstop in
`beforeOpen`, and sync applies by that natural key so two devices that made
the same link do not end with two rows (last writer by hlc wins on `linked`).

A row is first written when the diver changes a pair from the name match.
Once written it is updated, never deleted, even when the diver changes the
pair back to agreeing with the name match: sync settles two devices' copies
of a pair by its natural key and clock, and a tombstone of one device's row
id could not reach the other device's copy (found in review of PR #5467).

Deleting a site type or a dive type deletes its mapping rows. Deleting a
diver deletes theirs (`diver_delete_steps`).

### `dive_sites.dive_type_ids` (new nullable column)

Text, a JSON array of dive type ids, or null. Null: follow the site types.
An empty array is allowed and means "this site adds no dive types". Ids that
no longer name a dive type the reading diver has (a deleted custom type, or
another diver's custom type on a shared library site) are dropped when read.

Schema: one rung, v422 (main held 421 when the branch last merged it),
creating the table and the column, both re-asserted
in `beforeOpen`. No backfill, so the compatibility floor does not move. The
column belongs to the site row, so it travels wherever the site row does;
the builder checks each site serializer, document bridge and conflict field
list that enumerates columns.

## Resolution: the dive types a site adds

One function used by every path, replacing today's two callers of
`diveTypeIdsForSiteTypes` (`readDiveSiteAssigner` in the editor and
`diveTypeIdsForSite` in `dive_site_snap.dart`):

1. If the site's `dive_type_ids` is not null: those ids, filtered to the
   diver's dive types, in dive type order.
2. Otherwise, for each of the site's types: the dive types it name-matches
   (today's rule), plus the pairs with a `linked = true` row, minus the pairs
   with a `linked = false` row; the union over the site's types, in dive
   type order.

The result feeds `diveTypesAfterSiteAssign` unchanged.

The pure part (step 2's set arithmetic given the site types, dive types and
mapping rows) lives beside `diveTypeIdsForSiteTypes` and is unit tested
there.

## Screens

### Settings > Site types (the mapping)

Each site type row gains a subtitle naming the dive types it adds ("Adds
Wreck", "Adds no dive types"), and a way to edit it (tapping the row, or a
button beside rename and delete: builder's call, consistent with the page).
Editing opens a sheet titled with the site type: every dive type the diver
can pick (hidden built-ins excluded, as in the dive editor) as a checkbox or
filter chip, the current effective mapping ticked. A name-matched pair may
carry a small "Matches by name" hint. Saving writes only the differences.

### Site editor (the per-site list)

Below the Site types chips, a "Dive types here" field (the mockup is
described under "Calls made after the builder check"):

- **Following** (null): a muted line naming what the site's types add now
  ("From site types: Cavern", or "None from site types"), with an action to
  choose for this site. That action starts the chips from what the types
  add.
- **Own list**: dive type chips, the chosen ones selected, and a "Use site
  type defaults" action that sets the column back to null.

The field follows the site types live: changing the site's types in the same
sitting updates the "From site types" line.

### Site detail page

Where the site's types are shown, the dive types it adds appear too when the
site has its own list, so a diver can see why a dive got its types. Builder's
call on exact placement, following the page's existing rows.

## Other paths

- **MCP / agent access:** the site record exposes `diveTypeIds` (null or
  list) and site writes accept it; the mapping table gets a record family and
  write family, or whatever `agent_write_coverage` requires.
- **Exports:** the full UDDF export and import carry both, following how site
  classification (`site_site_types`, site types) is written today. Interop
  formats that know nothing of them are unchanged.
- **Sync:** the new table gets the usual serializer arms, change-log policy
  entry and parent references; the column rides the site row.
- **Demo data:** a couple of sites with their own lists and one mapping edit.
- **Localisation:** every new string in the ARB files for all locales the
  project keeps.

## Edge cases

- A dive type in a site's list is later deleted: dropped on read; the site
  editor shows the remaining ones.
- A site type is deleted: its mapping rows go; sites lose that type as today.
- Shared library site read by another diver: their own dive types filter the
  list; built-in ids work for everyone.
- A site with its own list of zero types: assigning it adds nothing and
  takes back the previous site's additions, as a site with no matching types
  does today.
- Many site types or dive types: the sheet and chips wrap and scroll; long
  custom names truncate as elsewhere.

## Calls made after the builder check

These settle questions a builder raised; each keeps both anti-goals.

- **Hidden built-in dive types.** The resolver does not change: a hidden
  built-in a site's types link (Wreck, say) is still added, as today, so no
  logbook changes on upgrade. To keep the mapping honest, the mapping sheet
  and the site's own-list chips show a hidden dive type when it is currently
  linked or selected, marked as hidden, so it can be unticked; hidden types
  that are not linked stay out of the pickers.
- **Shared library sites.** The list belongs to the site's owner. A library
  reader's sitting treats "Dive types here" as a library card
  (`siteReaderLibraryCards`): shown, not editable, never part of a
  suggestion. Only the owner writes the column, so no merge on save is
  needed. A reader applying the site gets the ids they also have (the
  built-ins, in practice).
- **Renames.** Mapping rows key on ids, so a `linked = true` row survives
  any rename. The name match is recomputed from current names, so renaming
  a custom type can make a new match appear or an old one lapse; a
  `linked = false` row for a pair that no longer matches is inert, and
  applies again if the names match again, which is what the diver asked for
  when they unticked it. Renames do no mapping maintenance; the sheet always
  shows the effective mapping.
- **The site editor mockup** shown in the design conversation: under the
  Site types chips, "Dive types here". Following: a muted line "From site
  types: Cavern" (or "None from site types") and an action to choose for
  this site. Own list: the dive type chips with the chosen ones selected,
  and a "Use site type defaults" action under them. An own list of zero
  types reads "No dive types from this site", distinct from "None from site
  types".

## Left to the builder

Exact widget layout within the conventions in
`docs/developer/ui-conventions.md`, the rung number, the sync natural-key
details, and the export element names, each following the precedent named
above.
