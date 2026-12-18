# Species cover swap

Date: 2026-12-14. Release: v1.8.9.

## Intent

A species already shows a picture: the cover the diver chose, else the best
crop, else the newest tagged photo. When that picture is a poor one, the diver
wants to swap it for a better one. Today the swap exists only behind a long
press or right-click on a strip tile (issue #5027), which nothing on screen
points to, and it can only choose among the diver's own photos already tagged
with the species. The better picture may also come from outside the app: the
diver's own photo not yet in Submersion, or someone else's picture.

## Goals

- A visible "Change cover" button on the species page hero.
- It opens a sheet that offers every tile of the strip (crops and tagged
  photos), a way to bring a picture in from outside, and "Let the app choose"
  when a cover is set.
- A picture brought in from outside becomes the cover and reaches the diver's
  other devices through cloud copies.

## Non-goals

- No credits, licence or source fields, and no "illustration" flag. A picture
  from outside is an ordinary photo, whoever took it (decided 2026-12-14).
- No bulk "set species pictures" from a folder or album.
- No agent access (MCP) tool for covers.
- No change to the automatic picture order or to how crops are ranked.

## Anti-goals

- Copying a picture into the app's own storage. Media is links only.
- Forcing an outside picture onto a dive or site it has nothing to do with.
- Uploading photos that were only tagged, not chosen as a cover.

## Approaches

1. **Chosen: keep it in the library, tag it, make it the cover.** The picked
   picture is linked where it lives and kept with no place
   (`retain_in_library`, as `MediaImportService.importPhotosUnplaced` does),
   tagged with the species, then set as the cover through the existing
   `SpeciesCoverRepository.setCover`. Cloud-copy eligibility widens from
   "linked to a logbook record" to "linked to a logbook record, or the cover
   of a species". No schema change.
2. A species as a full media owner (a new `media_owner_links` column). The
   cleanest model, but a schema rung plus every owner cascade, the orphan
   sweep and sync change for one picture per species.
3. The unused `species.photo_path`. Rejected: a path exists on one device
   only, so nothing would sync.

The diver picked approach 1 and screen option A (a hero button opening a
sheet) over cover stars on each strip tile.

## Design

### Hero button

- A "Change cover" chip on the bottom-start corner of the hero, beside the
  existing edit pencil, shown when there is a current diver. It works on a
  locked page and saves at once, like the strip's long-press menu does today.
- On a species with no picture at all (category icon) the chip is still
  shown, so a diver with no photo of the species can set one from outside.
  The hero's existing "Find photos" button stays.

### Cover sheet

A modal bottom sheet (a dialog on desktop widths if the app's sheet helper
does that) titled "Choose a cover":

- A wrapping grid of the strip's tiles, in the strip's order, with the
  current cover marked. Tapping one sets it as the cover (crop or whole
  photo, exactly as the strip menu does) and closes the sheet.
- "From your photos or files": opens the photo picker's Gallery over the
  whole library (not a dive's time window), as the species page's Add
  photos does; on Windows and Linux the Gallery is a file dialog. The
  picker is multi-select; the first photo picked becomes the cover. The pick is linked as unplaced, tagged with the species and set as
  the cover. A picture already in Submersion (same gallery asset or file
  path) reuses its existing row instead of making a duplicate: it is tagged
  if not tagged yet and set as the cover.
- "Let the app choose": shown only when a cover is set; clears it.
- Many tiles: the grid scrolls inside the sheet. No tiles: only the two
  actions show.

### Cloud copies

`MediaRepository._uploadEligible` (and so the backfill and its progress
count) accepts a photo that is the live cover of a species, in addition to
logbook-linked media. Live means as the gallery shows it: a
`species_covers` row names the photo and the photo still carries that
species' tag. Videos are never uploaded for being a cover. The origin
device rule and the source rules stay as they are; a photo merely tagged
and kept with no place is not uploaded.

When a cover is chosen (from a tile or from outside), the adopter queues the
photo at once if a backfill would upload it now
(`MediaRepository.isUploadCandidate`, read against the attached store and
its takeover rule as `MediaBackfillService` reads them), and only after the
cover is written; an import made for a cover queues nothing by itself.

### Edge cases

- Demo mode: the outside pick is refused as other imports are.
- Photos only; videos are not offered from outside (the strip's video crops
  stay pickable as today).
- A failed import or tag leaves the old cover in place and shows the usual
  save failure feedback.
- A cover whose photo later disappears already falls back to the automatic
  pick (the cover query joins the media and its tag).

## Built

- The chip sits at the hero's top-start corner, opposite the edit pencil:
  the names already fill the bottom-start corner.
- The Gallery-only picker was chosen over the Files tab: the Files tab
  writes rows itself against an owner, and a phone's Gallery pick links the
  library asset rather than a temporary copy.
