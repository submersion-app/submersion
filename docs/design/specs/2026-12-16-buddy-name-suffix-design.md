# Buddy name suffix (issue #5795)

## Intent

Divers often have several buddies with the same or similar names: two
"Ahmed"s from different trips, a guide met once in Dahab. Today the only way
to tell them apart is to write a hint into the name, such as
`Test Buddy (Egypt)`. That breaks the avatar badge (`Buddy.initialsOf` gives
`T(` instead of `TB`), and the hint leaks into every place that uses the name
as the person's name: signatures, certificates, exports, and matching against
imported buddy names.

A buddy gets an optional free-text **suffix**, stored apart from the name. It
is shown beside the name wherever a buddy is displayed or picked, and nowhere
that needs the person's real name.

## Goals

- An optional suffix per buddy, edited in the buddy editor under the name.
- Shown on every screen that displays or picks a buddy, as the name followed
  by the suffix in muted brackets: **Test Buddy** (Egypt).
- Avatar initials come from the name only (`TB`).
- Search finds a buddy by its suffix.
- A one-tap offer in the editor moves a trailing `(...)` from the name into
  the suffix.
- The field travels through sync, backup and the agent-access API as
  `name_suffix`.

## Non-goals

- No migration that rewrites existing names. Existing buddies are unchanged
  until the diver uses the editor offer or edits them by hand.
- No separate suffix column in the buddy table view and no query-language
  field for it; the Name column and text search cover it.
- The buddy card (swap) does not carry a suffix: a card describes a diver's
  own profile, and the suffix is the receiving diver's private label.

## Anti-goals

- The suffix must never reach a place that stores or sends the person's real
  name: a signature's signer name, a certificate's instructor name, a planner
  mission member, an equipment location name, UDDF/CSV/Excel/PDF exports, or
  any matching of buddies by name (imports, dive mirroring, card matching,
  legacy conversion, the query-language name index).
- Editing a buddy must never drop its suffix (the editor rebuilds the whole
  `Buddy`; see Constraints).

## Constraints

- Schema version 446 today; the column is added at v447 as a nullable
  `TEXT name_suffix` on `buddies`, with a `beforeOpen` backstop like
  `buddies.country`'s (every buddy read selects the whole row). Additive
  nullable column: the compatibility floor does not move.
- Sync serializes rows through Drift `toJson`/`fromJson`, so the column syncs
  without serializer changes; an older peer that omits the key keeps the
  value (overlay merge). An old-peer test like
  `sync_buddy_country_old_peer_test.dart` proves it.
- The conflict catalogue (`people_planning_fields.dart`) must name the new
  column, or `conflict_field_catalogue_coverage_test.dart` fails.
- `buddy_edit_fields.dart` `_with()` rebuilds the whole `Buddy`; the new
  field must be carried there, and the merge page's `_merged()`, the merge
  repository's row mapping/undo re-insert/update, and `dive_mirror_service`'s
  buddy copy must carry it too.
- `resolvedBuddyNames` feeds both the dive list's Buddy column and the CSV,
  Excel and PDF exports. It is split so the list shows suffixes and the
  exports stay name-only.
- New UI text goes through l10n in every locale; styling comes from the APIs
  in `docs/developer/ui-conventions.md`.

## Approaches

1. **Entity field plus one shared label (chosen).** `Buddy.nameSuffix`, a
   `BuddyName` widget that draws the name with a muted ` (suffix)` span, and a
   plain-string `labelWithSuffix` for places that only take a string. Each
   display site moves to one of the two; SQL-backed lists also select the
   suffix. Real-name sites keep reading `name` and are untouched.
2. **String-only label.** Same field, but every site shows
   `labelWithSuffix` as plain text. Simpler, but the suffix loses its muted
   style and reads as part of the name, which is the confusion the issue is
   about.
3. **Composed column.** Store a precomputed display name in SQL. Duplicates
   data sync must keep consistent; rejected.

Chosen by Eric: approach 1, shown on every display surface (not only the
core screens), brackets rather than a middle dot, and an editor offer rather
than a migration for existing bracketed names.

## Design

### Data

- `buddies.name_suffix TEXT NULL` (v447). Blank input is stored as null; the
  value is trimmed. Maximum 60 characters (editor and agent API).
- `Buddy.nameSuffix` (`String?`) in the constructor, `copyWith` (with a
  `clearNameSuffix` flag, since `copyWith` keeps a field on null), `props`,
  `clearPhoto`, `clearLinkedDiver`.
- `Buddy.labelWithSuffix`: `name` when the suffix is null or blank, otherwise
  `'$name ($suffix)'`. `initials` stays on `name`.

### Display

- `BuddyName` widget (in `lib/features/buddies/presentation/widgets/`): takes
  the name and suffix (or a `Buddy`), a base style, `maxLines`/overflow, and
  draws `Text.rich` with the suffix span in the secondary text colour at
  regular weight. Its semantics label is `labelWithSuffix`.
- Sites that show the buddy as styled text use `BuddyName`: buddy list tile
  (the title `Text.rich`, keeping the country flag span after the suffix),
  compact and dense tiles, global search rows, buddy summary widget, picker
  rows and selected chips, pick sheet, person picker sheet, dive detail
  buddies section, bulk-edit chips, media people chips and tag editor, the
  buddy detail header and embedded pane header, buddy gear section, merge
  page candidates.
- Sites that need a string use `labelWithSuffix` (or the same format built
  from SQL columns): semantics labels, dialog titles (role picker, delete
  confirmation), dropdown/autocomplete option labels for display only, the
  table view Name column (`BuddyField.buddyName` extractValue), insights
  rankings and the regular-buddy observation, connections graph node label,
  document owner label, equipment seller/location pickers' display text,
  the dive list Buddy and Dive Master columns and their cell-filter option
  labels, the active filter chip. `resolvedBuddyNames` and its sibling
  `resolvedDiveMasterNames` are both split the same way: a labelled variant
  for the dive list, the name-only one kept for exports (builder's call,
  following the approved rule).
- The per-buddy signature card in a dive's signatures section uses
  `BuddyName`, so the diver can tell which Ahmed a signature belongs to
  (builder's call, following the approved rule); what is stored and what the
  signer sees stays the bare name.
- Detail header: name as the title, suffix as a muted subtitle line under it.
  The app bar title uses `labelWithSuffix`.
- SQL-backed lists (`insights_repository.getTopBuddies`,
  `observation_inputs_queries`, `media_people_repository`,
  `connections_node_sql`, `document_repository`, `buddy_conversion_repository`
  candidate list) select `name_suffix` alongside `name`; their item classes
  carry it or a ready label.

### Real name only (unchanged)

Exports (UDDF `<name>`, CSV, Excel, PDF templates), signatures (the stored
signer name, and the name shown to the person signing on the request sheet),
certificates and instructors (instructor
picker writes `buddy.name`), credential rules, import and name matching
(`resolveByName`, duplicate checker, Suunto/MacDive mappers, name matcher,
legacy conversion planner, profile link, dive mirror match, card matcher),
stored snapshots (equipment location name, planner mission member, query
name index), and the refine-people autocomplete that feeds a name filter.

A picker whose pick stores the name (instructor field, mission buddy picker,
equipment location) still *shows* the suffix in its options, so the diver can
tell the two Ahmeds apart, but stores `name`.

### Search

`search_fold(name_suffix) LIKE ?` is added to `searchBuddies`,
`getAllBuddiesWithDiveCount`'s search, `buddy_query_entity.textSearchSql`
(list query and global search), and the dive text search over buddy names.
Client-side filters (`buddy_pick_sheet`, `person_picker_sheet`, the candidate
picker) also match the suffix.

### Editor

- A "Suffix" text field directly under Name on the header card, with a short
  hint ("Tells buddies with the same name apart"), capped at 60 characters,
  carried through `buddy_edit_fields.dart` as its own `EditField`.
- **Move-to-suffix offer:** when the name ends in a bracketed part
  (`^(.*\S)\s*\(([^()]+)\)\s*$`) and the suffix is empty, a text button under
  the name reads `Move "Egypt" to suffix`. Tapping it sets the name to the
  part before the brackets and the suffix to the bracketed text, as an
  ordinary edit the diver then saves. It is not shown when the part before
  the brackets would be empty.

### Merge

Each candidate shows its suffix. The merged buddy has a suffix field like the
other text fields (pre-filled from the first candidate that has one), and the
avatar initials still come from the name field.

### UDDF owner-restore export

The untrimmed (owner-restore) UDDF export writes `name_suffix` in
Submersion's own application-data block for each buddy, beside the email,
phone, notes and country it already carries there, and the UDDF importer
reads it back onto the created buddy. The `<name>` element stays the real
name, and the trimmed (share-with-others) export never carries the suffix.
Round-trip tests cover both modes. Chosen by Eric.

### Agent API

`name_suffix` in the buddy document and in each dive document's buddy entry;
writable on buddy create and update as nullable text (max 60). The SQL column
notes are regenerated from the table's doc comment.

## Left to the builder

- File layout for the widget and helper, the exact l10n key names, and test
  structure.
- How each SQL-backed list carries the suffix (a field on the item class or a
  preformatted label), as long as the format matches `labelWithSuffix`.
- Whether a site with a long name truncates the name or the suffix first,
  provided neither overflows.
