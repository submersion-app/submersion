# Buddy profile photo from a tagged photo

## Intent

A diver who has already tagged a buddy on dive photos should be able to use one
of those photos as the buddy's profile photo, without looking for the same
picture again in the camera roll or a file browser.

## Goals

- The buddy's Profile Photo sheet offers the photos the buddy is tagged in.
- The crop screen opens on the buddy, not on the middle of a group shot.

## Non-goals

- The diver's own profile photo (Me tags) and dive centre logos: unchanged.
- Videos the buddy is tagged in: using one would mean extracting a frame.
- An action in the photo viewer. The buddy editor is the only entry point.
- Suggesting untagged photos the buddy may be in.

## Behaviour

1. **The row.** While editing a buddy, tapping the avatar opens the Profile
   Photo sheet as today. Its first row is "Choose from Tagged Photos", shown
   only when the buddy is tagged in at least one photo. A buddy being added has
   no tags, so the row is absent there.
2. **The grid.** The row opens a sheet titled "Photos of <name>" with every
   photo the buddy is tagged in, newest first, in the cover chooser's layout:
   tiles up to 120 px wide, more columns on wider windows, built lazily so
   hundreds of photos scroll like a few. Videos and documents are left out.
3. **Picking.** The tapped tile shows progress while the full photo is read. It
   may come from this device, the media store, or the web address it is linked
   by, so it can take a moment.
4. **A photo that cannot be read.** The grid stays open and says the photo is
   not available on this device, so the diver can pick another. The buddy's
   photo is untouched.
5. **The crop.** The existing Adjust Photo screen opens framed on the buddy's
   tag: a square centred on the tag's box, a little larger than its longer
   side, kept inside the photo and within the screen's existing 5x zoom limit.
   A tag without a box opens centred, as today. The diver can pan and zoom from
   there.
   A box placed by hand is usually the face. A tag made by naming a diver the
   app found covers the whole diver, so that crop opens on the full figure.
6. **Saving.** The result is held in the buddy's edit session like any other
   photo source: Save keeps it, Discard drops it. It is a 512 px copy, so
   removing or untagging the original later does not change the avatar.

## Approaches considered

- **A: a row that opens a grid (chosen by the maintainer).** Follows the cover
  photo chooser, and holds 2 photos or 500. Costs one more tap than B.
- **B: a strip of recent photos inside the sheet.** One tap fewer, but a taller
  sheet with small thumbnails, and it still needs A's grid behind "See all".

## How it fits the code

- `pickProfilePhoto` takes an optional tagged-photo loader from its caller, as
  it already takes `contactPhotoLoader`, so `lib/shared` stays free of media
  code. Callers that pass none see no change.
- The crop dialog takes an optional starting frame, normalised 0 to 1 against
  the upright image, applied where it centres the first view today.
- The box is read from the buddy's own tag on the picked photo.
- Web-linked photos go through the same authenticated download the gear
  inventory PDF uses.
- No schema change and no new sync data.

## Tests

- The row: shown with tagged photos; absent with none, with only videos, for a
  new buddy, and for the diver profile and dive centre callers.
- The grid: photos only, newest first; a failed read keeps the sheet open with
  its message and a later pick still works.
- The starting frame: box in the middle, at an edge, tiny, larger than the
  short side, on landscape and portrait photos, and absent. Also a photo whose
  EXIF orientation rotates it.
- Saving without touching the crop stores the framed area; Discard keeps the
  old photo.

## Left to the builder

File layout and naming, the exact margin around the box, and the wording of
translations.
