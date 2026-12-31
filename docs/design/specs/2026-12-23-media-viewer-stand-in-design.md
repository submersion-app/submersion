# Media viewer: thumbnail stand-in while a photo loads

Issue: #3338. Date: 2026-12-23. Size: a small change.

## Intent

Swiping in the full-size viewer should never leave the diver looking at an
empty page. #3408 already prebuilds one photo either side and keeps the page
black while it loads. What is left is the case where the next photo is not
ready yet: a quick double swipe, or an original that has to download.

## Goals

- While a photo's full image loads, show its thumbnail, scaled up to where the
  full image will be and with the same colour correction.
- Replace it with the full image, with no fade, once that has decoded.
- Do this in both full-size viewers: the dive, library, trip and species viewer
  (`media_viewer_gallery.dart`) and the site viewer
  (`site_media_viewer_page.dart`).

## Non-goals

- Prebuilding two photos either side. One either side stays: every built page
  holds a full-size decode that the image cache cannot evict (#1175).
- Videos, which keep their spinner, and documents.
- Other places that draw a full-size photo outside the viewers.

Already done elsewhere: the black placeholder (#3408) and reading
photo-library originals as files (#4700).

## What would make this a failure

- A thumbnail flashing before a photo that was already in memory.
- A grey tile, badge or spinner appearing on the page before the photo.
- Face boxes or species labels placed from the thumbnail's size.
- The full image waiting on the thumbnail.

## Approaches

1. **Memory, then lookup (chosen).** Use a thumbnail that is already decoded, at
   any size. If there is none, ask for one the way a gallery tile does. Covers
   photos the gallery never loaded and originals still in iCloud or the media
   store, at the cost of a second small request for each photo not in memory.
2. **Memory only.** No extra requests, but black for exactly the slow downloads,
   and for tiles drawn from bytes or a web address, which are not remembered.

## Design

- **Any-size memory lookup.** `MediaTileImageMemo` gains a lookup for a row's
  largest decoded thumbnail, whatever width it was drawn at. The existing one
  needs the exact width, so the viewer never matches a tile. It keeps the rule
  that a re-linked row does not show its old picture.
- **One new widget** in its own file, used by both viewers in place of a direct
  `MediaItemView` for photos. It stacks the stand-in under the full
  `MediaItemView` and drops the stand-in once the full image is ready or has
  failed. Being inside the zoomed child, both zoom together.
- **Memory hit:** drawn on the page's first frame.
- **Memory miss:** if the full image is still not ready after the first frame, a
  normal thumbnail request starts beside the full one. It stays invisible until
  its image has decoded, so its tile placeholder and errors never show.
- **Failure:** if the thumbnail cannot be had, the page stays black as today. If
  the full image cannot be had, today's message shows and the stand-in goes.
- **Slow downloads.** A full image not here after 30 seconds used to cover the
  page with a grey "Still loading. Tap to retry." tile. The thumbnail now stays,
  with those words in a small dark label just below it, or over the lower part
  of a photo that fills the page. A photo with no thumbnail keeps the grey tile.
  A tap on the words tries again, and they go while it does; a tap anywhere else
  shows or hides the controls as usual. The viewers' own tap layer used to take
  every tap, so the tile never did retry there; the words now claim theirs.
- **Photos outside a limited selection.** "Allow full access" and "Choose photo
  again" sat at the bottom of the page, under the viewers' bottom bar, and the
  same tap layer took their taps once the bar was hidden. They now sit in the
  middle, right below the message, and claim their own taps like the retry.
- **Orphaned rows** get no stand-in, matching the gallery's rule: the answer is
  most likely the missing-file message.
- **Image size and readiness** are still reported by the full image only.

## Limits

- A plain web link has no separate thumbnail, so it gains little.
- A local photo with no saved thumbnail gets one made while the full image
  loads. It will often arrive too late to be seen, but the gallery reuses it.

## Testing

Widget tests: stand-in shown on the first frame from memory at another width;
looked up when not in memory; removed once the full image is ready; no lookup
when the full image is already in memory; nothing visible while a lookup is
pending or has failed; the full image's failure message shown alone; no
stand-in for an orphaned row; size reported from the full image only; both
viewers use it. Unit tests for the any-size lookup. For a slow download: the
thumbnail and label, the tile without a thumbnail, and in both viewers a tap on
the words that asks again and leaves the controls up.

## Left to the builder

The widget's name, and the size a lookup asks for.
