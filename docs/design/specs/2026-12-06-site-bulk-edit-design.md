# Site bulk edit (issue #1973)

## Intent

Divers who log many sites want to tidy them in one go, the way they already
can with dives: put twenty sites in the same country and region, tag a batch
of shore sites, set the entry method on every site of a trip. Today the site
list's selection mode offers Merge, Add to library, Share and Rules, but no
Edit. The issue names tags, site types, country, region, city, and entry and
exit methods.

## Goals

- An **Edit** action in the site list's selection mode that opens a site bulk
  edit page for the selected sites.
- The page edits these fields across every selected site:
  - Location: country, region, city, island, body of water
  - Water type, difficulty
  - Site types and tags
  - Entry methods and exit methods
- One Save writes the whole edit in one transaction, and a SnackBar offers
  Undo, which restores every touched site to how it was.

## Non-goals

- Depth, rating, hazards, notes, coordinates, contact details, opening hours,
  features, species and photos. These are per-site facts; the table editor
  (Settings > Data tools > Table editor) already fills any of the scalar ones
  down a column.
- A generic bulk edit framework shared with dives (approach B, rejected).
- Changing the dive bulk edit page or the table editor.

## Anti-goals

- Touching a field the diver did not switch on. A site's other columns, and
  the tags or types the diver left as is, must come out unchanged.
- Silently writing a library site the profile may not edit, or reporting it as
  saved when it was not.
- Marking a site pending for sync because of a tag or type change: site tags and
  types are clockless children (#1769) and keep that property here.

## Constraints

- **Library sites.** A site in a shared site library is edited only when
  `LibraryEditStamper.mayEdit(siteId, actingDiverId:)` says so, the same rule
  the table editor and the classification repository apply. Sites the profile
  may not edit are skipped: they are left out of the write, and the page says
  how many before Save ("3 library sites you can't edit are skipped"). If every
  selected site is skipped, Save is not offered and the page says why. A library
  site the profile may edit is written and then stamped through
  `SiteRepository.stampLibraryEdit` (and `stamp` for tags and types, as the
  classification repository's single-site writers do), after the transaction
  commits, because the stamp goes to the shared library store, which a rollback
  would not undo.
- **Other profiles' shared sites** (#2151, #2594) are editable, as on the site
  detail page; only library membership gates editing.
- **Country code.** A changed country gets its stored code from
  `countryCodeOnSave` (issue #4426), exactly as the site editor and the table
  editor do. A cleared country clears the code.
- **Sync.** Each site whose columns changed is marked pending once
  (`SyncRepository.markRecordPending`, entity `diveSites`). Tag and type
  changes go through `SiteClassificationRepository.addTagsToSites`,
  `removeTagsFromSites`, `addTypesToSites` and `removeTypesFromSites`, which
  mark only the junction rows and tombstone removed ones. One
  `SyncEventBus.notifyLocalChange()` after the transaction.
- **Change log.** The apply and the undo each run in
  `ChangeLogScope.bulk(label: ChangeLogLabels.bulkEdit)`, as the dive bulk edit
  does, so the change history shows one entry per edit.
- **Units.** No field on the page carries a unit.
- **Scale.** Works for 2 sites and for 2,000: reads and link writes are chunked
  (the classification repository already chunks at 500); the page never lists
  the selected sites one row each.
- **Files.** Repo rules: 200 to 400 lines typical, 800 max; tables in
  `lib/core/database/tables/`, none needed here (no schema change).
- **Localisation.** Every string goes through the ARB files with translations
  for every locale the app ships, as other features do.

## Approaches

| | Approach | Trade-off |
| --- | --- | --- |
| **A (picked)** | A dedicated `SiteBulkEditPage` and `BulkSiteEditService`, modeled on the dive bulk edit: gated rows, a request object, one transaction, a prior-state snapshot for Undo. | New code (about 4 to 6 source files plus tests), but every piece follows a pattern the codebase already has, and dive code is not touched. |
| B | Generalise the dive bulk edit into a framework sites plug into. | Most reuse on paper; in practice the dive page is entangled with tanks, gear, buddies and trips, so it is a large refactor with regression risk to dives. Rejected. |
| C | Build the page over the table editor's draft and save path. | Library locks for free, but no Undo, no tags or types, and site-by-site saves rather than one transaction. Rejected. |

The maintainer picked A: it matches how dives work, keeps Undo and the single
transaction, and leaves dive code alone.

## Decided

### Entry point

A `BulkAction(id: 'edit', icon: Icons.edit, ...)` in
`SiteListContent._bulkActions`, enabled for one or more selected sites, opening
the page with the selected site ids. It sits beside Merge, Add to library,
Share and Rules, so both the full-width selection bar and the pane shell get
it.

### Page

A full page titled "Edit N sites" with a Save action, in three sections:

- **Location:** country, region, city, island, body of water. Each is a gated
  row: a switch turns the field on, then a text field takes the value.
- **Classification:** site types and tags. Each opens the shared
  `BulkMembershipEditor` (on all / off all / leave as is), which starts from
  each item's presence across the selection (all, some, none).
- **Access:** entry methods and exit methods, each a gated row with an
  add / remove / replace mode and a multi-select of `EntryMethod` values, as
  dive types work on the dive bulk edit page.

Water type and difficulty are gated single-choice rows (an enum picker plus a
"none" choice that clears them); they sit in whichever section reads best (the
builder's call, see below).

A switched-on text field left blank clears that field on every edited site.
A switched-on enum row set to "none" clears it. Replace with nothing picked
clears entry or exit methods.

Below the sections, a line names the skipped library sites, if any.

### Save, confirmation and Undo

Save first shows a change summary (the shared `bulk_change_summary`), naming
each field being set or cleared and the sites it applies to, then applies the
edit. On success the page closes, the selection mode exits, and a SnackBar
says how many sites were edited with an Undo action. Undo restores the prior
scalar columns of every edited site and the prior tag and type membership, in
one transaction. A failure shows an error SnackBar and leaves the page open
with the diver's choices intact.

### Service

`BulkSiteEditService.apply(SiteBulkEditRequest)` returns a
`SiteBulkEditSnapshot`; `undo(snapshot)` reverses it.

- `SiteBulkEditRequest`: the site ids to write (already filtered to editable
  ones), a partial `DiveSitesCompanion` holding only the switched-on columns
  (with `countryCode` computed per site where the country changes, since it
  depends on each site's known country and code), the entry and exit method
  ops (mode plus values), and the tag and type deltas (add ids, remove ids).
- The snapshot holds each edited site's prior row (for its scalar columns) and
  each site's prior tag ids and type ids, read before any write.
- Entry and exit methods are stored as lists on the site row, so add and
  remove are computed per site from its current list (order kept, duplicates
  dropped), then written with the other columns in that site's single update.
- A site whose columns would not change is not written or marked pending.
- Undo restores only the columns the edit wrote (plus `countryCode` when the
  country was written), not the whole prior row, so a sync change to another
  column that lands while the Undo SnackBar is showing survives. Tags and
  types are restored per site to their prior membership for the ids the edit
  touched. (Builder's call, from the review: it follows the anti-goal against
  touching fields the diver did not switch on.)
- `updatedAt` is set on every written site row.

## Left to the builder

- File split between page, rows and save helper, within the size limits.
- Where water type and difficulty sit among the three sections.
- How the scalar write is shaped: a per-site companion update inside one
  transaction is expected; whether country code is computed in the service or
  the page.
- Undo's restore mechanics for library sites the profile could edit (restore
  and re-stamp, as a normal write does).
- Widget, service and request tests, TDD first, per the repo rules.
