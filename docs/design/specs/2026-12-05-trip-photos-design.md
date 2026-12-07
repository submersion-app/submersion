# Photos on a trip itself

Issue: #1746. Release: v1.8.8.

## Intent

A trip already shows a gallery built from its dives' photos. Many photos of a
dive trip belong to no dive: dinner with buddies, the boat ride out, the
airport. The diver wants those on the trip too, so the trip's gallery holds
the whole holiday, not only the underwater part.

Today a media row links to a dive (`dive_id`), a site (`site_id`) or a gear
item (`equipment_id`), never to a trip. The trip Scan already finds the
off-dive photos (`ScanResult.unmatched`, every gallery photo inside the trip
dates that matched no dive) and drops them with a warning.

## Goals

- A photo or video can belong to a trip directly, with no dive.
- Two ways in: the trip Scan keeps its off-dive photos on the trip, and an
  Add photos action opens the picker for the trip.
- The trip gallery, Photos card, viewer and Overview day cards show trip
  photos alongside dive photos, in time order.
- The Media library knows the link: a Trip attachment kind and a group per
  trip in its By dive view.
- The link syncs, and deleting a trip treats its photos the way deleting a
  site treats site photos.

## Non-goals

- A photo on several trips, or on a dive and a trip at once.
- Moving a photo between a dive and its trip from the viewer (re-homing).
  The only move is the Scan's trip-to-dive offer (decision 6).
- Documents (PDF, receipts) on a trip. Photos and videos only.
- Exporting trip photos in UDDF or other interchange formats.

## Anti-goals

- Never copy a photo into app storage. Trip photos are links, like every
  other photo (owner rule: dive photos are links only).
- Never delete or modify a user's original file, on trip deletion or anywhere.
- A trip photo must never read as "Not linked" or be removed by the orphan
  sweep.

## Approaches considered

- **A. `media.trip_id` column (chosen).** Nullable FK to `trips.id`,
  `ON DELETE SET NULL`, the shape of `site_id` and `equipment_id`. Rides the
  media row through sync (no new entity type); the migration adds a column
  and an index; "one home per photo" is the column itself.
- **B. A `media_trips` link table** like `media_equipment`. Many-to-many we
  do not want, plus a new synced table with its own clock, conflict rules,
  deletion handling and a join on every read. Right for gear (a tag, "this
  photo shows my drysuit"), wrong for a photo's home.
- **C. No stored link: unlinked photos inside the trip dates.** No migration,
  but breaks when trip dates move or trips overlap, cannot hold a photo the
  diver picked from the day before the trip, and unlinked rows are what the
  orphan sweep removes.

The diver picked A.

## Decisions made with the diver

1. **Both ways in.** The Scan keeps its off-dive photos, and an Add photos
   action opens the picker.
2. **Gallery placement: woven in by time.** Groups run in time order. A run of
   consecutive off-dive photos becomes a group headed by its day ("Sun 13
   Apr") and sits between the dives it falls between. Two runs on one day
   (before Dive 1, after Dive 2) are two groups with the same day header.
   Trip photos with no capture time go last, in one group headed "Undated".
   Each group header collapses its group on tap, as a dive header does.
3. **Media library: Trip filter and groups.** `MediaAttachmentKind.trip`
   joins the Attached to facet; By dive groups trip photos under the trip's
   name.
4. **Storage: approach A.**
5. **Shared trips: everyone on it.** Any profile that can see a trip sees its
   trip photos and can add more (Add photos, Scan, drop). Trip rows are not
   diver-scoped, matching the Media library, where every non-dive row is
   visible to all profiles (`_diverScope`).
6. **Photos stuck on the trip: a later Scan offers to move them.** When a
   trip row's capture time now falls inside a dive's window (its dive was
   logged after the first Scan), the Scan lists it under that dive, ticked,
   and on confirm moves it to the dive (`dive_id` set, `trip_id` cleared).
   Held until Save in a sitting, like every Scan write.
7. **Deleting a trip: the confirmation counts its photos.** The delete
   confirmation says how many trip photos go with it (unlinked; files
   untouched) when there are any. No new Undo.

## Calls made by the designer (check these)

- **Older builds are held off trip photos.** A build below the trip rung
  reads a trip row as unlinked and its orphan sweep would delete it, then
  sync the delete everywhere. Extend the held-media mechanism
  (`held_media_export.dart`, `isDeliberateHeldMediaDelete`, the nearby sync
  check): rows with `trip_id` set are held from any peer whose schema is
  below the trip rung (a second threshold beside `heldMediaSchemaVersion`),
  and a delete of such a row from a writer below that rung is not applied.
- **Deleting a side trip moves its photos to the parent trip**, as its dives
  move (`detachSideTripsForDelete` also rewrites `media.trip_id`).
- **Scan works on a trip with no dives.** It no longer stops with "add dives
  first"; every photo in the trip dates goes in the off-dive group, which
  is unticked by default in that case.
- The off-dive group in the Scan is ticked by default when the trip has dives.
- One home per photo; side trips' photos show in the parent's gallery;
  Overview day cards include trip photos; a desktop drop on a trip page
  imports to the trip.

## Behaviour

### Data model

- New column `media.trip_id TEXT NULL REFERENCES trips(id) ON DELETE SET NULL`,
  a schema rung after the current `currentSchemaVersion` (415 at writing; take
  the next free number when building). Index `idx_media_trip_id`. The rung
  goes in `lib/core/database/migrations/ladder/`, the column in
  `lib/core/database/tables/media_tables.dart`; nothing is added to
  `database.dart`.
- Invariant: a row with `trip_id` set has `dive_id` null. Writers enforce it
  (the Scan and the picker only write trip rows for photos with no dive).
  A row may still carry `site_id` (a photo's own place) alongside `trip_id`.
- `MediaItem` gains `tripId` with `copyWith` support; the row mapper reads
  and writes it.
- Sync: `trip_id` is a plain media column, serialized with the row like
  `site_id`. `conflict_reference.dart` maps `tripId` to `trip`. Trip rows
  are held from peers below the trip rung (see Calls made by the designer);
  the releaser counts `trip_id` as a place.
- Orphan sweep and every "is this row linked" check gain `trip_id`: the
  sweep's `dive_id IS NULL AND site_id IS NULL AND equipment_id IS NULL`
  clause, `media_library_rows.dart`, the held-media paths, and
  `media_parent_cascade.dart`.

### Getting photos onto a trip

- **Scan.** `ScanResultsDialog` gains a group "Not during a dive · N photos"
  with a checkbox, ticked by default, labelled to say they go on the trip.
  The unmatched warning goes. Linking writes those assets as trip rows
  (`trip_id` set, `dive_id` null) through the same import path the matched
  photos use. Opened from a sitting (issue #4527) the trip rows are held with
  the matched ones until Save, exactly as the Scan holds today
  (`TripHeldPhotos`, `scanTripPhotosInSitting`).
- **Add photos.** A new `TripAttachTarget(tripId)` in the sealed
  `MediaAttachTarget` hierarchy, `ownsEveryFile` true (no dive matching, like
  a site). An Add photos icon on the trip Photos card header and in the trip
  gallery app bar opens the picker (Gallery, Files, URL) with no time window,
  modelled on `SiteMediaImportHelper`. Both icons show only while the trip
  is unlocked, and the picks are held until Save, matching the Scan's
  lock behaviour.
- **Desktop drop.** Dropping files on a trip page that is showing its detail
  imports them to the trip, as dropping on a site does
  (`media_drop_destination.dart`). The drop follows the same lock rule.
- **Duplicates.** The Scan already filters assets the trip's rows stand for;
  that check now includes trip rows, so a second Scan does not offer the
  dinner photos again, except a trip row that now falls inside a dive's
  window, which the Scan offers to move to that dive (decision 6).

### Where trip photos appear

- **Trip reads.** `TripMediaRepository.getPreview` and `getMediaForTrip`
  include `media.trip_id = ?` rows for the trip and its side trips (the same
  trip set `tripDivesScopeSql` covers), alongside the dive rows.
  `TripMediaPreview` carries the trip's own rows next to `byDiveId`, with
  counts.
- **Photos card.** The strip and count include trip photos, earliest first.
- **Gallery.** Woven groups as in decision 2. `mediaForTripProvider` returns
  an ordered list of groups (dive group or trip-day group) rather than a
  `Map<Dive, List<MediaItem>>`. The justified view's header cell becomes a
  dive header or a day header.
- **Viewer.** The trip-scoped viewer runs through every photo, dive and
  trip, in time order (`flatMediaListForTripProvider`).
- **Overview day cards.** `TripStoryBuilder` adds a day's trip photos to
  that day's media and counts, by capture date, alongside its dives'.
- **Scope.** Trip rows are not diver-scoped (decision 5): any profile
  that can see the trip gets its trip rows, while dive rows keep their
  existing diver filter.
- **Media library.** `MediaAttachmentKind.trip`, ranked after dive and before
  site in the precedence `_attachedToFacet` and `groupByDive` share (a trip
  row never has a dive; it may have a site). The Attached to filter shows a
  Trip chip. By dive groups trip rows under a header with the trip's name.
  The existing `MediaLibraryFilter.tripId` filter also matches the trip's
  own rows. Saved smart albums store the new kind; an older build that reads
  an unknown kind must skip it rather than fail (check how the kind is
  parsed and keep that behaviour).
- **Agent access.** The media document exposes `tripId` read-only.

### Deleting

- **Trip deletion.** `partitionMediaForTripDeletion(tripIds)` mirrors the
  site partition: a row on a dying trip is kept (trip link cleared with an
  HLC stamp, `unlinkMediaFromDeletedTrips`) when it is `retainInLibrary` or
  still has a site or gear link; otherwise the row dies with the trip (the
  media row only; the original file is never touched). The dive, site and
  equipment partitions count `trip_id` as a link that keeps a row.
  `media_parent_cascade.dart` gains trips for multi-kind deletions. A side
  trip's photos move to its parent instead (designer's call). The trip delete
  confirmation shows the count of trip photos that go (decision 7).
- **Unlink in the viewer.** The viewer's unlink action on a trip photo clears
  `trip_id`, as it clears a site link today.

## Edge cases the builder must cover

- A trip with no dives but trip photos: the card, gallery and Overview show
  the photos (today an empty dive list short-circuits to empty).
- A trip with 0 photos and one with thousands: the gallery groups stay lazy.
- Photos with no capture time.
- Side trips: a side trip's own photos appear in its parent's gallery.
- Sync from an older build that does not know `trip_id`: the row arrives
  without it and stays as it was (nullToAbsent semantics).

## Left to the builder

- Exact copy for the new labels, following existing `trips_photos_*` and
  `media_scanResults_*` keys; all locales get the English string per the
  repo's l10n process.
- Icons for Add photos and the day header.
- How the woven grouping is computed (a pure function over dives and trip
  rows, unit tested).
- Whether the Scan's off-dive group lists thumbnails or only a count, as long
  as it uses the dialog's existing patterns.
