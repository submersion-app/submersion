# Dive center photos (issue #1744)

## Intent

Issue #1744 asked for "picture of the clubs (logo,...)", the way buddies have a
photo. The logo shipped in #4633 (issue #4460). What a dive center page still
lacks, next to a site page, is photos: the diver's own pictures of the center
(the shop front, the boats, the team) and a view of everything they shot on
dives with that center. This design adds both.

## Goals

1. **Media from dives** card on the dive center page: the photos and videos of
   every dive logged with the center, read-only, built like the site page's
   "Media from dives" card (issues #4502, #4741, #5365).
2. **Photos** card on the dive center page: photos and videos the diver links
   to the center itself, added and removed through the card's pencil, the way
   a site's Media card links its attachments.

## Non-goals

- Categories or display sizes for center photos (a site's `site_category`
  values, such as site map, parking and anchorage, describe a dive site, not a shop).
- Documents in the Photos card. The center's Documents card already holds
  papers.
- Choosing the logo from a center photo. The logo keeps its own picker.
- Tagging an existing dive photo as "shows this center" (a link table, like
  gear-in-photo tags, #5046). Dive photos already reach the center through
  goal 1.
- A merge for dive centers (none exists today).

## Anti-goals

- **No copies, no bytes.** Adding a photo to a center is a link, never an
  import. The original stays where the diver keeps it (Photos library, a
  linked file or folder, a URL); the app writes no copy into its own storage
  and stores no image bytes in the database. This is the app's media model
  (dive photos are links only) and the owner's explicit rule for this
  feature. The logo's model (a 512 px JPEG on the `dive_centers` row) is
  ruled out for photos.
- A center the diver never photographed must look exactly as it does today:
  both cards stay hidden while they have nothing to show.
- Opening a center with thousands of dives must not load all of their media.

## Approaches considered

- **A. Owner column `media.dive_center_id` (chosen).** A linked photo
  belongs to the center the way `media.site_id` makes a photo a site
  attachment and `media.equipment_id` makes one a gear photo. Reuses the
  site Media card's sitting, the parent cascade and the linking pickers.
  Costs a schema rung, one more synced column, and threading the column
  through the places `equipment_id` and `site_id` reach. One owner per row,
  which is fine because dive photos reach the center through goal 1.
- **B. Link table (`media_dive_centers`), like #5046's gear-in-photo tags.**
  Lets one photo show on a dive and a center. Overlaps goal 1, still needs a
  home for a photo that belongs to no dive, and needs a new synced child
  table and viewer tagging UI. Rejected.
- **Dropped: photo blobs on the center row,** as the logo does. Breaks the
  links-only anti-goal, keeps photos out of the library and viewer, and
  bloats every sync of the row.

Layout chosen by the owner: **two separate cards** (not one combined card).

## Design

### Page placement

The dive center page's fixed card order becomes:

map, header, tags, contact, notes, **Photos**, documents, gear here, gear
bought from, rental gear, prices, **Media from dives**, dives.

- **Photos** is an editable card: a new `DiveCenterCardId.photos` value.
  Names are stored in History labels, so rename none; the page body, not
  the enum order, places the card. Hidden while the center
  has no linked photos, except when the unlocked page has it open or added
  (the existing `_showsWhileEmpty` rule), so the first photo is added the
  same way any other empty card is.
- **Media from dives** is a calculated card (no pencil, no `DiveCenterCardId`
  value), shown only when the count is non-zero and not on the creating
  page, sitting directly above the Dives card.

### Part 1: Media from dives

- Same behaviour as `SiteDivePhotosCard`: title with the count, one
  justified row of the newest items flush with the card, "Show all" expands
  to every item in justified rows, a tap opens the viewer at that item with
  "Go to dive", items keep their shape.
- Query: media whose `dive_id` is in the center's dives
  (`dives.dive_center_id = ?`). A capped "recent" query for the strip and a
  count query for the title; the full chronological list is read only when
  the card is expanded, as the site card does.
- Generalize rather than copy: `SiteDiveMediaRepository`'s three queries and
  `SiteDivePhotosCard` become parameterized by which dive column scopes them
  (site or dive center), keeping the site page's behaviour and tests
  unchanged. Providers for the center mirror the site's
  (`mediaCountFromDivesAtSiteProvider`, `recentMediaFromDivesAtSiteProvider`,
  the full-list provider), invalidated on dive and media changes.

### Part 2: Photos (linked to the center)

**Data.**
- Schema rung (next version after 415): `media.dive_center_id`, nullable,
  foreign key to `dive_centers.id` with `ON DELETE SET NULL`, matching
  `site_id` and `equipment_id`. Add an index if the site and equipment
  columns have one. The table change goes in `lib/core/database/tables/`
  and the rung in `lib/core/database/migrations/`, never in `database.dart`.
- `MediaItem` gains `diveCenterId` (constructor, `copyWith`, equality,
  row mapper, restore paths) wherever it carries `siteId` and `equipmentId`.
- "Linked to the logbook" includes the new column:
  `MediaRepository.isLinkedToLogbook`, `mediaRowLivesOn`, and the
  `linked` test in `planMediaCascade` all count `dive_center_id`, so the
  orphan sweep never takes a center photo and a row linked only to a
  center is judged by the center's fate.

**Linking (adding a photo).**
- The card's "Add photos" opens the same pickers the site Media card opens
  (Photos library, files, URL as offered there), with no dive time window,
  through a center counterpart of `SiteMediaImportHelper`. Every pick
  becomes a media row that points at the original: a gallery asset id, a
  file link through the existing local-file link service, or a URL. No
  path in this feature may copy a file into app storage; in particular
  `MediaImportService.importLocalFileForDive` (copies into the app's
  documents folder) must not be used.
- Desktop drops are unchanged (owner's call): a file dropped on a dive
  center page still goes to the library and is matched to dives by capture
  time (#5374). Center photos are linked only through the Photos card's
  pencil and picker. No route case or drop answer is added for center
  pages.
- The picker writes through a new `MediaAttachTarget` subtype for a dive
  center.
- Items already linked to this center are marked as such in the picker, as
  the site picker does for its own rows; one unlinked in the open sitting
  can be picked again.

**Editing.** On the edit-in-place page the card reads only until its pencil
opens a sitting. The sitting holds additions and unlinks until Save, as the
site's record media sitting does (`record_media_sitting.dart`, generalized
for a dive center rather than copied). Cancel discards both. Unlinking
clears `dive_center_id`; whether the row then dies or survives follows the
same rule as unlinking a site attachment (it is never the original file
that is deleted, since the app does not own it).

**Viewing.** A tap opens the media viewer at that item over the center's
photos, as a site attachment opens its viewer. The card draws the photos as
a justified strip like the Media from dives card (newest first, "Show all"
when they overflow one row), with the pencil in the card header.

**Deleting a center.** `deleteDiveCenter` plans the media cascade for the
center inside its transaction and deletes the doomed media after the
commit through the media deletion coordinator, as the site and diver
deletes do: a row linked only to the dying center is
deleted and tombstoned (the original stays where the diver keeps it); a
row that still has another logbook link, or is kept in the library,
survives with `dive_center_id` cleared and its clock stamped. The delete
confirmation's usage list (`dive_center_delete_usage.dart`) names how many
photos go with the center. Deleting a diver includes their centers in
`DyingMediaParents` (a new `diveCenterIds` set) so the combined partition
stays correct.

**Older devices (owner's call: extend the hold).** Builds before this
rung do not know `dive_center_id`, so their launch-time orphan sweep
(`getSweepableOrphanIds`: no dive, site or equipment link, not retained,
older than 24 hours) would delete a center-only row and sync the
tombstone to every device. Extend #5122's held-media export
(`held_media_export.dart`, `HeldMediaStore`, `held_media_releaser.dart`,
the deliberate-delete guard): a row whose only logbook link is
`dive_center_id` is held out of sync exports while any device in the
library is below the new rung, and released once every device has
reached it, the way "kept with no place" rows are held below v401. The
threshold for center rows is the new rung, not 401.

**Sync and conflicts.** The column travels with the media row on the sync
wire and in conflict resolution like `site_id`: serializer, the conflicts
catalogue's media fields, and the FK-repair path for a row that arrives
before its center (as for a site). A peer on an older version ignores the
unknown column, and sync already keeps a column an older peer leaves out
of a row (#2553).

**Library and other readers.** Center photos appear in the media library
and its grouping, the Files tab, drop destinations and the agent-access
media document wherever site attachments and gear photos appear, with the
center's name as their place. Every hard-coded "keep" rule in
`media_repository.dart`, the cascade and the held-media code counts the
new column. Follow every reader of `equipment_id` and
`site_id` on `media` and decide per reader; none may treat a center photo
as unlinked.

### Range

- A center with no dives and no photos: both cards hidden; the page is
  unchanged.
- A center with one photo, and one with hundreds: strip of one row, "Show
  all" only when there is more than fits.
- A center with 15,000 dives' worth of media: only the capped strip and the
  count load with the page.
- Phone and desktop widths: the justified strip packs to the card width, as
  the site cards do.

### Units and text

No measured values are shown. All new labels go through l10n in every
locale file (card titles, "Add photos", the delete usage line, empty and
picker strings), following the site cards' wording.

## Left to the builder

- Exact names of the generalized repository, card and providers.
- Whether the Photos strip and the Media from dives strip share one widget.
- The index decision, following the precedent of `site_id`/`equipment_id`.
- Test layout, following the existing site card, cascade and serializer
  tests.
