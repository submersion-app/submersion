# Trip media gallery: justified layout

Date: 2026-12-04. Release: v1.8.8.

## Intent

The trip's photos are still drawn as squares: the gallery page as a fixed
four-column grid inside a card per dive, and the trip page's Photos card as a
strip of five 80 px squares. Every portrait or wide shot is cropped. The media
library, dive, site and species pages already show photos in the justified
layout (issues #4738 to #4741): rows of one height, each photo at its own
shape, every row but the last ending flush with the pane. The trip should
match them.

## Goals

- The trip gallery page lays each dive's photos out in justified rows, at
  their true shapes.
- The trip page's Photos card strip shows one justified row.
- Both use the shape rule the other screens share (`mediaLayoutRatios`:
  learned shape, else stored size, else 4:3, clamped to 1:3 to 3:1), and teach
  it shapes learned from decoded thumbnails.

## Non-goals

- No change to what the gallery holds, its order, the viewer it opens, the
  Scan button, or the held-photos panel shown during an unlocked sitting.
- No selection, multi-select or bulk actions on the gallery.
- No change to the trip story's day sections.

## Anti-goals

- A trip with thousands of photos must not build every thumbnail on open.
- The page must not jump while thumbnails learn their shapes.

## Approaches considered

- **A. Keep the per-dive cards, a justified block in each.** Smallest change
  and closest to today's look, but every thumbnail is built on open, because
  each card is its own sliver and a viewport lays out every sliver on every
  pass (issue #3826).
- **B. One lazy justified gallery with a header per dive.** The engine behind
  the library's By dive view (`JustifiedMediaScrollView`): only cells near the
  viewport are built, the view keeps its place as shapes are learned, and the
  library's thumbnail size and Ctrl+wheel zoom come with it. The dive groups
  become headers rather than cards.

**Chosen: B** (decided in conversation), because a trip can run to thousands
of photos and A's cost grows with every one.

## Design

### Gallery page

- `_GalleryContent` becomes one `JustifiedMediaScrollView`: a section per dive,
  in the same chronological order as today, each with one header and the
  dive's photos as tiles.
- **Header:** the dive's title and subtitle as today
  (`trips_gallery_diveSection_title` and `_subtitle`: dive number, site, date,
  photo count), with an expand/collapse chevron. Tapping the header collapses
  the dive: its section keeps the header and drops its tiles. Every dive starts
  expanded, as today. Collapse state lives in the page and is not persisted.
- **Tiles:** the photo at its laid-out size, the video badge as today, the same
  semantics labels, and a tap opens `TripPhotoViewerPage` at that item. Each
  tile reports its decoded size to `mediaLearnedAspectsProvider`.
- **Size:** wrapped in `MediaThumbnailWheelZoom` and
  `MediaThumbnailRowHeightBuilder`, so the gallery uses the library's
  thumbnail size and Ctrl+wheel changes it (one size across all photo
  galleries, my call). Gaps and side insets come from `mediaThumbnailGap` and
  `mediaThumbnailInset`.
- The first layout waits for the learned shapes, as the library does.
- The held-photos panel (unlocked sitting) and the empty state stay as they
  are, above and in place of the gallery.

### Photos card strip

- `_PhotoRow` becomes a `JustifiedMediaBlock` with `maxRows: 1`, laid out from
  the preview's earliest items (up to `tripMediaPreviewLimit`, six), at the
  site page's strip row height. The last tile shown carries a "+N" overlay for
  the photos not shown (the trip's media count minus the tiles shown),
  replacing the separate "+N" square.
- A tap on any tile opens the gallery, as today; "View all" stays.

## Left to the builder

- Header height: measured at the pane width, or fixed, as long as a long site
  name wraps or ellipsizes cleanly at phone width.
- Whether the strip's "+N" reuses an existing overlay widget.
- Test shape: widget tests that tiles take their photos' shapes, that a header
  tap collapses and expands, and that the strip's "+N" counts the hidden
  items; check few and many photos at phone and desktop widths.
