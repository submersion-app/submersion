# One photo or document, many owners

Issue: #5272 ("Link document to many"), plus the Sidemount Forum request in
topic 9049, post 195. Release: v1.8.8.

## Intent

A diver keeps one file and attaches it everywhere it applies, without filing
copies.

- A forum user has an overview map of a lake with every dive site marked on
  it. It belongs on each of those sites (and on dives there), and they do not
  want to upload it once per site.
- The #5272 reporter has an invoice that covers several pieces of gear, a
  regulator service report that covers the first and second stage, and one
  permit that several dive sites need.

Today each photo, video and document has at most one owner, so the only way
to show it in two places is two items: two captions, two sets of tags, two
things to keep in step.

## Goals

- A photo or video (`media` row) can belong to any number of dives, sites,
  trips, gear items and dive centers.
- A document (Documents library row) can belong to any number of dives,
  sites, trips, gear items, courses, buddies and dive centers.
- It stays one item: one caption, one set of tags and people, one file, one
  set of document pages. An edit shows everywhere it is attached.
- The item shows on every owner's page, and every owner's page behaves as it
  does today (galleries, counts, site and trip fan-out).
- Importing a file that is already in the library onto another owner links
  the existing item instead of creating a copy, and says so.

## Non-goals

- No "Add existing from library" action on owner pages and no bulk
  "Attach to..." action in the library selection bars. The owner chose the
  item-level list only.
- No change to "gear shown in this photo" (`media_equipment`, #5046). That
  says what a photo depicts; this says where a photo is filed. They stay
  separate.
- No sharing across scopes: a personal item never links into a shared site
  library, and a shared-library document never links to personal records.

## Anti-goals (failure even if it technically works)

- Any photo or document lost or duplicated by the migration, on any device,
  including through sync with a device still on an older build.
- An older build deleting newly linked photos because it sees them as
  ownerless (its orphan sweep would delete them and sync the tombstones back).
- Removing an item from one owner deleting it from the others.
- Any copy of a dive photo written into app storage. Media stays links only.

## Approaches considered

| | Approach | Trade-off |
| --- | --- | --- |
| A | Keep each item's owner column, add a table of extra owners | No data migration, small sync change; two ways to be an owner, so every read and the liveness rule check both |
| **B (chosen)** | Move all ownership into link tables, migrate the owner columns into link rows | One clean ownership model; rewrites every owner read, deletion partition, unlink path, agent write and sync for both tables, plus a data-rewriting migration and a sync floor raise |
| C | Linked copies: one row per owner, a group id keeps metadata in step | Reads untouched, but every edit fans out and a sync conflict can split the group; dropped |

The owner chose B: one ownership model rather than two forever.

## Decided design

### Data model

Two link tables, built on the `media_equipment` template (#5119, commit
`3d98e292c7f`): string primary key, `created_at`, own `hlc`, rows created
and deleted, never edited.

Link ids are deterministic (builder's call, after the builder check): a
name-based uuid of (item id, owner kind, owner id). Every device that
migrates or translates the same owner column mints the same id, so a link
removed on one device stays removed when another device upgrades later: its
tombstone matches. The cost is that unlink then relink of the same pair
reuses the id, so relinking must clear or supersede the tombstone (the
builder confirms how the existing tombstone code treats a re-inserted id).

- `media_owner_links`: `id`, `media_id` (FK cascade), then typed nullable FK
  columns `dive_id`, `site_id`, `trip_id`, `equipment_id`, `dive_center_id`,
  each `ON DELETE CASCADE`. Exactly one owner column is set per row. Unique
  per (media, owner) pair.
- `document_owner_links`: `id`, `document_id` (FK cascade), then `dive_id`,
  `site_id`, `trip_id`, `equipment_id`, `course_id`, `certification_id`,
  `buddy_id`, `dive_center_id`, same rules.

Typed FK columns rather than a polymorphic (kind, id) pair, so SQLite's
cascade removes an owner's links when the owner is deleted, and sync's
parent-reference completeness test sees every edge.

The old owner columns on `media` (`dive_id`, `site_id`, `trip_id`,
`equipment_id`, `dive_center_id`) and on `documents` (the eight owner
columns) stop being the source of truth. Whether they are dropped or kept
as dead columns is left to the builder (see below). Columns that are not
ownership stay: `observation_id`, `site_category`, `display_size`,
`manual_elapsed_seconds`, and the document's `diver_id` and
`shared_library_id`.

`media_enrichment` is already keyed by (media, dive) and stays as it is.

### Migration

One schema rung (the next free version) that:

1. Creates both link tables.
2. Inserts one link row for each non-null owner column on every `media` and
   `documents` row, with a fresh uuid.
3. Clears or drops the old columns (builder's choice, see below).

It follows the data-rung rules from #4120 and #5511: guard on the columns
existing (migration fixtures build partial schemas), and make the new link
rows reach the sync store and other devices. A new device that skips the
ladder pulls link rows from peers that already ran it.

### Sync and older devices

- Raise `minimumCompatibleSchemaVersion` to the new version. Older builds
  then hold this build's changes rather than applying media rows without
  owner columns, which their orphan sweep would delete after 24 hours.
  This is the existing one-way hold (#2619), with its existing banners.
- Payloads from older peers still arrive here. A media or document row from
  such a peer that carries owner columns is translated on apply: each set
  column becomes a link row with its deterministic id, inserted only if the
  pair is not already linked and no tombstone exists for that id. A removal
  made on an upgraded device wins over an old build re-sending the column
  (for example with a caption edit). Translation only adds; it never
  removes a link because an old build no longer names it (builder's call:
  an old build's "move" can leave both links, which the diver can fix from
  the chip list, and that is better than an old payload silently dropping
  links it never knew about). Repeat this after every inbound apply, on
  both the payload and the base file paths (the
  `legacy_weather_fetched_at_sync_test.dart` model).
- Both link tables join the sync table lists, apply order (after media,
  documents and every owner table), conflict-card map, parent FK refs,
  change-log policy, diver-delete steps, media row restore and agent-access
  writes, at every point the `media_equipment` commit touched.

### Liveness, unlink and deletion

- An item is attached when it has at least one link row (media also stays
  alive with `retain_in_library`). `isLinkedToLogbook`, `mediaRowLivesOn`
  and `getSweepableOrphanIds` read the link table.
- Deleting an owner (dive, site, trip, gear, center, course, buddy): its
  link rows go (FK cascade, plus the explicit tombstones the deletion
  partitions already write). An item survives when it has another link, or
  `retain_in_library`. Otherwise it dies as today: blob ref-counting,
  enrichment, tags and people, all with tombstones.
- Removing an item from one owner removes only that link. Removing the last
  link from a photo or video asks for confirmation first, then removes the
  item, matching today's "unlink is the removal" rule. A document left with
  no links stays in the library as Personal, as it does today.
- The trip cascade (`planMediaCascade`) and the per-owner partitions keep
  their current outcomes for singly linked items.

### Reads

Every "items for this owner" query joins through the link table:

- dive (`getMediaForDive`), site (`getMediaForSiteVisibleTo`), gear
  (`getMediaForEquipment`), dive center (`getMediaForDiveCenter`), trip
  (`getMediaForTrip`, including its dives' photos and side trips), the
  site's "photos from dives here" fan-out, and the per-owner dedupe keys
  (`getGalleryLinksFor*`, `getLinkedLocalPathsFor*`).
- The document owner reads for each kind, and the Documents library filters.
- An item linked to two dives at the same site, or to a site and a dive
  there, appears once in a merged view (site gallery, trip gallery), not
  twice.

### Rules on what can be linked

- A photo or video linked to a second dive gets depth and time on that dive
  only if its timestamp falls inside that dive. Otherwise it shows there
  with no depth. `manual_elapsed_seconds` stays a single value on the item.
- A trip link is offered only while the item has no dive link, keeping
  today's rule that a trip-only photo has no dive. Adding a dive link to a
  trip-only item replaces the trip link, as "Move to dive" does today.
- These stay single-owner, and their "Attached to" list is locked (no Add,
  no remove):
  - certification card documents (locked to their certification today)
  - instructor and buddy signatures (`file_type = instructor_signature`)
  - gear check-in photos (`observation_id` set)
  - documents in a shared site library (builder's call, after the builder
    check): the shared library's own file format carries exactly one site
    per document, bound into every field signature, and other members may
    run older builds that the personal-sync floor does not hold. These
    documents keep their one site and a locked list.

### Visibility (owner's decision)

Each owner page applies its own visibility. An item shows on every owner
page the viewer can see, whatever its other links are. The "Attached to"
list shows only the owners the viewer can see. The Add picker lists only the
active diver's records (and the shared records that diver can already file
under today). The Media library shows an item to a diver when at least one
of its links is visible to that diver: the library's diver scope and the
private or hidden trip filter (`tripMediaVisibleTo`) test the links, not a
single owner. Which diver's buddies the people picker lists (`_photoOwner`)
follows the item's first visible dive link, else the active diver.

### Species sightings (owner's decision)

Tagging a species on a photo logs the sighting on the dive the photo was
taken on: the linked dive whose time window holds the photo's timestamp.
When none matches (no timestamp, or taken outside every linked dive), it is
the first dive the photo was linked to. `media_species.sighting_id` stays a
single column. When that dive's link is removed, the sighting stays on that
dive (it records what the diver saw there) and the tag stays on the photo.

### Copies that already exist (owner's decision)

No merge in this PR, by migration or by action. Existing per-owner copies
stay separate items. When a later import matches several existing items,
it links to the oldest (earliest `created_at`).

### Existing single-owner actions

Builder's calls, after the builder check:

- "Move to dive" (library bulk action, `reassignMediaToDive`) still moves:
  it replaces all of the item's dive links, and any trip link, with the
  target dive. Move trip photo to dive (`moveTripMediaToDive`) does the same.
- Agent API: media reads keep `dive_id` (the first dive link, documented as
  such) and gain an `owners` list. Writes that set `dive_id` add that link.
  Document create keeps `owner_kind`/`owner_id` as the first link. Link
  lists on writes are left to a later change.

### UI: "Attached to" on the item

- **Photo or video:** the info panel (`media_info_panel.dart` and the sheet
  on phones) gains an "Attached to" section: one chip per owner, with the
  owner's icon and name (a dive by number, name or site, and date, as
  `DocumentOwnerField` shows it), a remove control on each, and an Add chip.
  Tapping a chip opens that owner.
- **Document:** the "Filed under" field (`DocumentOwnerField`) becomes the
  same chip list. With no links it shows Personal.
- **Add** opens the existing owner picker (`showDocumentOwnerPicker`),
  generalized so media can use it, limited to the kinds valid for that item
  and excluding owners it already has.
- Removing the last chip on a photo asks for the existing unlink
  confirmation.
- Both lists must work for an item on one owner and for one on dozens (the
  lake map on 30 sites): chips wrap, and the list stays readable at phone
  width.

### Duplicate import links the existing item

Every import path (gallery, files, drag and drop, URL, document import)
first looks for the same item already in this diver's library:

- media: same gallery asset id (or cloud asset id), same local path or
  bookmark, same URL
- documents: same page bytes (hash of the page files)

When it finds one, it adds a link from that item to the target owner instead
of creating a new item. The result snackbar reports it as "Already in your
library: linked" (counted separately from new imports when a batch mixes
both). An item already linked to the target is skipped, as today's
per-owner dedupe does.

## Left to the builder

- Drop the old owner columns, or keep them in the schema, always null and
  ignored. Either works with the floor raise; pick the one that keeps the
  migration and sync code simplest and safe for older payloads.
- Whether to build a shared link-table repository for both media and
  documents or two parallel ones.
- Query shape (join vs `EXISTS`) and the indexes the new reads need.
- Exact wording of new strings, following the existing owner picker and
  unlink copy; every new string in all locales.
- How the document page hash is computed and where it is stored, if one is
  needed beyond what pages already carry.
