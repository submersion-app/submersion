# Cover photos for sites, dives and trips

Issue: #2023. Release: v1.8.8.

## Intent

A diver can choose one photo to stand for a dive site, a dive or a trip. The
chosen photo shows as a band at the top of that item's header card and behind
its detailed list card. Today those places show a map (sites, dives) or
nothing (trips), or a photo the app picks at random (dive list cards). The
reporter wants the place to look like the diver's own memory of it, not a
map tile.

Dive center logos, the fourth part of the issue, already shipped in #4460
(`DiveCenters.logo`) and are out of scope.

## Goals

- Set, change and clear a cover for a site, a dive and a trip.
- Show the cover as a photo band in the detail page's header card.
- Show the cover behind the item's card in the **detailed** list layout.
- The choice syncs to the diver's other devices with the row (except on a
  shared-library site, where it stays on the device).

## Non-goals

- No automatic cover. With no chosen cover, nothing new appears: every page
  and card looks exactly as it does today.
- No covers for dive centers, buddies, gear (gear already has its own) or
  any other entity.
- No cover in compact, dense or table list layouts.
- Videos and documents cannot be covers.
- No change to the map cards, which stay where they are.

## Anti-goals

- A page with no cover must not shift, grow or change in any way.
- A 15,000-dive list must not make one lookup per row to find covers.
- A cover must never show a photo that is no longer the item's photo.

## Decisions (made with the maintainer)

1. **Scope:** sites, dives and trips, detail page and list.
2. **Placement (option B of three mockups):** the cover is a photo band inside
   the existing header card, with the item's name over the image. The map
   card and every other card keep their place.
   - Site: `SiteDetailHeader` (site_detail_header.dart) gains the band at its
     top; the name moves onto the image, type and rating stay below.
   - Dive: the hero card (`DiveHeroHeader`, dive_hero_header.dart) gains the
     band above its stats. The faded map backdrop behind the stats stays.
   - Trip: the first header card of the Overview tab gains the band: the
     `TripStoryHero` card for an upcoming trip, the trip story's trip page
     header for a past one.
3. **Only a chosen cover.** No fallback to favorites, first photo or random.
4. **Lists, everywhere including trips, always shown, detailed layout only.**
   A set cover shows behind the item's detailed card with no setting:
   - Dive (`DiveListTile`): the cover replaces the random photo, whatever the
     "photo background on dive cards" setting says. With no cover, today's
     behaviour (setting-driven random photo, else map, else plain) is
     unchanged.
   - Site (`SiteListTile`): the cover shows behind the card. With no cover,
     the map background setting behaves as today.
   - Trip (`TripListTile`): the cover shows behind the card. With no cover,
     the card is as today.
   - Text over a cover uses the same legibility treatment as
     `DiveCardPhotoBackground` (reuse it rather than a second recipe).
5. **Storage (approach 1):** a nullable `coverMediaId` text column on
   `dive_sites`, `dives` and `trips`, the `equipment.coverMediaId` pattern.
6. **Choosing respects the lock (option A of two mockups):** the cover is
   chosen on the unlocked site, dive or trip page and saved with Save, as on
   gear. No action in the photo viewer.
7. **Shared-library sites get a device-only cover:** it never enters the
   library document and does not sync.

## Approaches considered

| Approach | Trade-off | Verdict |
| --- | --- | --- |
| 1. `coverMediaId` column on each row | Syncs with the row for free; no FK; lists read it in their own query. Three schema columns, and the dives checklist is long. | **Chosen** |
| 2. A cover flag on the media row | One photo can be the cover of its dive, site and trip at once, and media rows have no trip link: three flags, and every cover change rewrites a photo row that sync and the media store treat as a photo edit. | Rejected |
| 3. A separate covers table (`SpeciesCovers` style) | Generic and leaves tables alone, but a new sync table with its own conflict and delete rules, and every list query joins it. | Rejected |

## How it works

### Data

- `dive_sites.cover_media_id`, `dives.cover_media_id`,
  `trips.cover_media_id`: nullable text, no foreign key, no backfill.
- One schema rung (next free number after the open claims; 418 and 419 are
  taken today) adding all three columns through `_assert...` helpers in their
  own part file under `migrations/helpers/`, re-asserted in the beforeOpen
  backstops. Additive only, so `minimumCompatibleSchemaVersion` does not
  move. Not listed in `changeLogRewrittenColumns` (no rewrite).
- Domain entities (`DiveSite`, `Dive`, `Trip`) gain `coverMediaId` with
  `copyWith` and equality, and both row mappers carry it. The general save
  paths (`updateDive`, site and trip updates) leave the column alone: a
  dedicated writer owns it, as on gear.

### Which photos qualify

One rule per entity, applied both when a cover is saved and when it is read,
so what is saved is what is shown (the `_coverCandidate` pattern in
`GearPhotoRepository`):

- **Site:** a photo (`MediaType.photo`) whose `siteId` is the site, or whose
  dive's `siteId` is the site.
- **Dive:** a photo whose `diveId` is the dive.
- **Trip:** a photo whose `tripId` is the trip (a photo on the trip itself,
  added in #5417), or whose dive's `tripId` is the trip. Decided after the
  merge of #5417 brought the media row's trip link. A valid side trip
  (issue #3658) counts as part of the trip, as on the trip pages: its own
  photos and its dives' photos qualify too.

A cover id that fails the rule (row gone, not on this device, became a
video, its dive moved to another site or trip) reads as **no cover**. No
write happens on read.

Merging sites: the survivor keeps its own cover, else takes the first
merged-away site's (its photo moves with the merge), as gear's fold does;
Undo puts every site's cover back. Decided in review.

### Writing

- The cover is a recorded value, so it changes only while the page is
  unlocked (the unified editing rule: nothing recorded changes without
  unlocking). It is a field of the page's sitting, held until Save and
  dropped by Cancel, exactly as `gearCoverField` is on gear. Save writes it
  through a dedicated repository writer per entity, `setCover(id, mediaId?)`,
  called from the entity's edit save service as
  `gear_item_edit_save_service.dart` calls `GearPhotoRepository.setCover`.
- The writer mirrors `GearPhotoRepository.setCover`: validate the candidate
  (`ArgumentError` when it fails the rule), write the column and `updatedAt`
  in a transaction, `markRecordPending` for the entity (not for a library
  site, see below), `StateError` when the row is gone, and notify the sync
  bus. Its History entry is part of the sitting's Save, like any other field.
- **Clearing on removal:** wherever a photo leaves an item, covers naming it
  are cleared, in the same places `clearCoversNaming` runs for gear
  (`MediaUnlinkService`: library unlink, unlink everywhere, the site, dive
  and equipment unlink paths, and media deletion). Inside a sitting, unlinking
  the cover photo also clears the held cover field, as the gear photos
  section does. A dive or site whose cover is cleared this way gets a pending
  sync record, as gear does.
- **A dive moving to another site or trip** writes nothing: the old site's or
  trip's cover id stays and reads as no cover under the rule. If the dive
  moves back, the cover comes back. (Builder's call, accepted.)
- **History revert** of the field restores an id like any other field; the
  read rule decides whether it shows. (Builder's call.)

### Reading

- Detail pages read the cover through a provider per entity that resolves
  the id to a `MediaItem` under the rule above, and render it with
  `MediaItemView(thumbnail: false or a large target size)`.
- A cover that passes the rule but whose image cannot load (a gallery photo
  from another phone, a revoked limited-library pick, a file still on its
  way) shows the placeholder `MediaItemView` already draws for unavailable
  media, in a band of the same height. No availability check is added to
  the queries. (Builder's call.)
- Lists must not look up covers row by row. The list query (or one batched
  query per visible page) returns each row's valid cover `MediaItem` in a
  single pass, joined under the rule above. The dive list's existing
  `cardPhotosByDiveProvider` batch is the model.

### Choosing a cover (decided: on the unlocked page)

Chosen on the unlocked site, dive or trip page and saved with that page's
Save, the gear pattern. The photo viewer gains no cover action.

- **Header card, unlocked:** a small "Choose cover" button opens a sheet of
  the photos that pass the rule; picking one sets the held cover and the band
  updates at once. With a cover set, the band also shows "Remove cover".
  This is the way in on all three pages, and the only one for trips, whose
  photos tab has no selection mode. Locked pages show neither button.
- **Photo selection bars, unlocked (shortcut):** the dive media section and
  the site media section already have a selection bar (Unlink, Set
  category). They gain a one-photo `BulkAction` "Set as cover", which reads
  "Remove cover" when the single checked photo already is the cover, as
  `equipment_photos_section.dart` does. Shown only for photos that pass the
  rule.
- **The band, locked:** tapping it opens that photo in the viewer.

### Shared-library sites (decided: device-only cover)

A site in a shared site library (`dive_sites.shared_library_id` set) stays
out of personal sync and travels field by field in the library's document,
which carries no photos. Its cover is **device-only**:

- Stored in the same `cover_media_id` column. `setCover` does not call
  `markRecordPending` for a library site (the bridge never marks library rows
  either), and the column is left out of `SiteDocument`'s fields, so it never
  reaches other members.
- Applying an inbound library document must not overwrite or clear the
  column: the bridge writes only the document's fields. A test pins this.
- A site that leaves the library keeps its cover, which then syncs with the
  personal row as any other site's does. A site that joins a library keeps
  its cover on this device only.

### Sync and conflicts

- The column travels with the row (the serializer copies whole rows).
- The conflict catalogue registers `coverMediaId` per entity so the conflict
  dialog can name it (`conflict_reference.dart` already maps the key to
  `media`; add the field labels for sites, dives and trips).
- A cover naming a photo that has not arrived on this device yet reads as no
  cover until it does.

## Range of divers

- A diver with no photos never sees the action and nothing changes.
- 15,000 dives, dense layout: no change. Detailed layout: covers come from
  the batched list query, never one query per row.
- Long names over the band: one line, ellipsised, at phone and desktop
  widths. Portrait and panorama photos: cover-fit and centred in a fixed-
  height band.
- Light and dark themes: the name over the image uses the same scrim as the
  dive card photo background in both.

## Left to the builder

- Exact band height per width (about 120 px on a phone), scrim strength,
  and the name typography, from `docs/developer/ui-conventions.md`.
- The schema rung number, confirmed against open PRs at build time.
- Whether the trip band reuses one widget for the upcoming and past
  layouts (expected: one shared `CoverBand` widget for all three pages).
- Every census list, guard and checklist item a new `dives` column touches
  (UDDF plumbing, agent write coverage, consolidation fill groups,
  conflict catalogue ARBs), each decided as the code requires.
