# Dive center stamp (issue #6013)

## Intent

Dive centers stamp a diver's paper logbook to confirm a dive. A diver who logs
in Submersion wants that stamp with the dive center: photographed once, kept
as a clean vector image, and printed in the "Official Stamp" box the detailed
PDF logbook already draws for each dive.

Today a dive center has a logo (`DiveCenters.logo`, v373, #4460), a square
JPEG used as its avatar, but nothing that holds its stamp. The detailed PDF
template draws an empty stamp box per dive when verification areas are on
(`PdfSharedComponents.buildStampArea`, `pdf_template_detailed.dart`), and no
code in the app turns a photo into vector paths.

## Goals

- A dive center holds at most one stamp, stored as an SVG document in one ink
  colour.
- The diver adds or replaces the stamp from the camera (phone), the photo
  library or a file, crops it, sees the vector result next to the photo, adjusts
  how much counts as ink and the colour, and saves. The original photo is not
  kept.
- The dive center detail page shows the stamp; the diver can replace or remove
  it.
- The stamp travels with its dive center through sync, backup and restore, and
  a sync conflict on it is resolvable like the logo.
- The detailed PDF logbook, with verification areas and Print Dive Center
  Stamps both on, prints the stamp of each dive's dive center in that dive's
  Official Stamp box. The second option is off unless the diver turns it on. A
  dive with no center, or a center with no stamp, keeps the empty box for a
  hand stamp.

## Non-goals

- More than one stamp per center, or a history of stamps.
- Multi-colour stamps, gradients, or keeping the photo's texture.
- Stamps on anything other than a dive center (buddies, instructors, dives).
- A stamp in the simple PDF template, which draws no stamp box today.
- Agents setting a stamp. Like the logo, an agent edit keeps the stamp the
  diver picked (`center_writes.dart`).
- Applying the stamp to a dive automatically as proof the center confirmed it.
  It is the diver's own copy of the stamp, not a signature by the center, so
  an export fills the stamp boxes only when the diver asks for it.

## Anti-goals

- Rendering an SVG the app did not write. A stamp can arrive by sync, restore
  or a hand-edited database, so every read path validates the document against
  the subset the vectorizer emits before drawing it, in the app and in the PDF.
- Freezing the UI. Vectorizing a 1600 px photo runs off the UI isolate. A
  browser has none, so there the page stands still for the seconds a trace
  takes; the editor draws its busy sign first. The compute worker
  (`docs/developer/web.md`) would remove that wait.
- A stamp that is unreadable in dark mode. The stamp is drawn on a fixed light
  paper surface, as it would appear on paper, whatever the theme.

## Design

### Storage

- New nullable TEXT column `dive_centers.stamp_svg`, schema v500: first
  numbered 460, then 463, 470, 478 and 485, renumbered as main passed each
  (#5963, #6059, #6070, #6077, #6065). It leaves the numbers right after 491 to
  the open pull requests that claim them or that main has passed too. Renumber
  again if main passes 500 first. No backfill; re-asserted in `before_open`, as
  the logo is.
- `DiveCenter.stampSvg` (`String?`) with `copyWith` (sentinel, like `logo`),
  mapped in `DiveCenterRepository` (insert, update, row and sync-row mapping),
  `dive_repository_impl.dart` (both places a dive's center is built),
  `center_table_editor_entity.dart` and `dive_center_edit_fields.dart`.
- Sync: the column rides the existing dive center row JSON; no serializer change
  beyond what the round-trip test proves. Conflict catalogue: `stamp_svg` as
  `FieldKind.opaque`, labelled "Stamp".
- Agent access: `center_writes.dart` keeps `center.stampSvg`; regenerate
  `sql_column_notes.generated.dart` with `tool/generate_sql_column_notes.dart`.
- Size cap: 64 KB of SVG text. The vectorizer simplifies harder until it fits
  and refuses the photo if it cannot.

### Picking the photo

Reuse `pickProfilePhoto` (camera on phones only, library, files, remove, the
demo seal and the camera permission message are already there), with:

- a new `encodeSpec` parameter, default `ImageEncodeSpec.avatar`, so callers
  keep today's output;
- a new `ImageEncodeSpec.stampSource`: at most 1600 px, scaled down by
  averaging, JPEG quality 92. It is not forced square, and for such a spec the
  crop can zoom out until the whole photo shows, so a wide stamp that fills its
  photo is kept whole. The vectorizer trims the result to the ink.

The encoder first gives every image red, green and blue at 8 bits each.
package:image reads the missing channels of a greyscale scan as 0, so its paper
came out red and no stamp was found on it. Avatars and logos go through the same
encoder and gain from it too.

### Vectorizing

`lib/features/dive_centers/domain/services/stamp_vectorizer.dart`, pure Dart
on the `image` package, run through `compute`:

1. Decode; scale down to at most 1600 px. A photo with a side under 16 px holds
   no stamp.
2. Estimate the paper's colour per block (`stamp_paper.dart`): the mean of
   each block's pixels between the 85th and 97th brightness percentile. A
   block much darker than the brighter quarter of its neighbours, or leaning
   another way in tint, is covered by ink and takes its neighbours' paper,
   which spreads inward across solid areas wider than a block. This is done
   in rounds, each made anew from the last, because a first estimate can rest
   on a neighbour that is ink itself. A block only a little darker keeps its
   own, so paper falling off towards an edge is followed; past the outermost
   block centres the colour is extrapolated.
3. Measure each pixel against that paper per channel: how much darker it
   is, and how far its tint leans from the paper's. A light ink washed out by
   glare to nearly the paper's brightness still leans its own way; glare,
   lighter and grey, does not count.
4. Threshold with Otsu's method; the diver's adjustment shifts it. A photo
   that is more than 95 % ink has too little paper to measure against and
   counts as no stamp; a solid stamp cropped close comes to about 90 %.
5. Find and remove paper lines (see below).
6. Remove specks smaller than a set area (connected components). A smaller
   mark stays when it is as dark as the ink and next to larger ink: the full
   stops and i-dots of small lettering.
7. Ink colour: the median RGB of the stronger half of the ink pixels, each
   channel divided by the paper's, leaving out pixels on paper lines.
8. Trace closed outlines with marching squares on a one-pixel padded mask, and
   simplify them with Ramer-Douglas-Peucker.
9. Emit one `<path fill="#rrggbb" fill-rule="evenodd">` in an `<svg>` whose
   `viewBox` is the ink's bounding box plus a margin. Coordinates are rounded
   to one decimal.

It returns a `StampVectorResult` (svg, ink colour, path count) or a typed
failure: no ink found, or too complex for the size cap.

The dive 3D contour builder (`marchGrid`) traces open isobaths and skips
cells at or below zero; a stamp needs closed rings for even-odd fill, so the
tracer is its own small function rather than a dependency on `dive_3d`.

### Paper lines

Stamps sit on logbook pages: ruled lines, squared paper, a margin line, a
printed box. Traced as ink, they would cross the stamp.
`stamp_paper_lines.dart` finds them in the ink mask, across and down:

- **Candidates:** runs of ink no thicker than 8 px or 1.2 % of the shorter
  side, and thin streaks darker than the ink on both sides inside wider ink,
  where a dark rule shows through a lighter stamp.
- **Detection:** a Hough vote over the candidates for slopes up to 10
  degrees (`stamp_paper_line_votes.dart`) finds the strongest straight line.
  Blocks of the vote remember their own best, which only falls as lines are
  taken out, so the hundreds of lines of a busy photo do not cost a full count
  each.
- **Bowed paper:** the line is then followed column by column with a smoothed
  offset (`stamp_paper_line_follow.dart`). Its longest stretch is carried on
  at both ends the way it runs there, a sixteenth of the photo at a time and on
  behind the stamp, for as long as that makes it longer. So a rule on a page
  that is not quite flat is found up to the edges of the photo, and is not
  taken for the rule beside it.
- **What makes a line:** candidates on a fifth of the photo's length and on
  30 % of its own stretch. Bare-paper gaps longer than 4 % of the length end a
  stretch; ink hiding the line, at the ends too, does not. Only candidates on
  the line itself count towards it and leave the vote with it, so the rules of
  millimetre paper are each found however close together and however many there
  are.
- **Whose line:** the paper's when it is printed in another ink (a black rule
  under a blue stamp, a red margin, a grey box round a coloured stamp), or,
  in the ink's own tint, when at least three run off the photo at both ends
  side by side, each unbroken over bare paper. Lines no further apart than
  their ends may stop short of the edges count as one of the three, since the
  two or three borders of a stamp cropped close do too. In a tilted photo an
  end may be the top or the bottom as well as a side. An end counts as run off
  within 1 % of the photo's edge, but more than half of all of them must be at
  its very last pixel: the top, the bottom and a divider of a box cropped close
  end near the edges as well, and never there. A lighter or darker shade
  of the ink is the same tint, and so is the ink mixed with white: a thin
  stroke is blurred into the paper beside it, which changes its tint. A single
  line, a frame however close the crop, or a row of small letters in the ink's
  tint is taken for the stamp's own.
- **The stamp's ink**, which each line's is compared with, is read from the ink
  that is neither a thin stroke nor on a line found. Either alone lets the
  paper's ink in. The spots where its lines cross are no thin strokes, and in a
  stamp of small letters in a thin frame there is little else that is not. On a
  strongly bowed page, pieces of the rules are not found. With under 100 such
  pixels it is read from what lies on no line found, then from what is no thin
  stroke.
- **Corners:** the outermost rules of a tilted page only cut a corner of the
  photo and are too short for the vote. Once three rules are known
  (`stamp_paper_line_corners.dart`), a piece in a corner is one too when it
  follows their tilt within a degree, leaves the photo at both ends and is
  unbroken in between.
- **Removal:** per column the ink is followed out of the line's band. Ink
  running on 2 px or more on both sides is a stroke crossing the line and
  stays; on one side, the band's paper half goes and the half against the
  stroke stays, so no stroke is cut; otherwise the line and its soft edge
  go. Ink areas left almost entirely beside the cleared band are dropped.

The editor shows a **Remove paper lines** switch, on by default, whenever
any trace of the photo found lines. The count comes back from failed traces
too and the switch then stays, so a diver who keeps the lines and gets too much
detail can take them out again. Known limits: a printed box in the same tint as
the stamp (black on black) is kept; a stamp's own frame in another ink than its
core would be removed, and a rule running along the feet of small letters, or
right along a line of the stamp, takes part of them with it. The switch undoes
both. On a page bowed by more than about 1 % of the photo, parts of the rules in
the stamp's own ink stay, and so do rules in that ink that all stop just short of
the photo's edge.

### Validation

`StampSvg.parse(String)` accepts only the vectorizer's subset: one `<svg>`
with a numeric `viewBox`, `<path>` children with `d`, `fill` as `#rrggbb` and
`fill-rule`, nothing else (no scripts, no `href`, no styles, no entities). Path
data must be well-formed moves, lines and closes with coordinates within
100,000 of zero: the `pdf` package throws on anything else, and a bad stamp
must cost its box, not the export. It is used before saving and on every read
before drawing. An invalid stamp draws as absent and logs a warning.

### Screens

- **Detail page:** a Stamp section with the stamp drawn by `jovial_svg` on the
  paper surface, and Add, Replace and Remove actions. Empty state: a short
  explanation and Add stamp.
- **Stamp editor sheet** (after the crop): photo and vector side by side
  (stacked on a phone), an "Ink" slider (lighter to bolder), the Remove paper
  lines switch when the photo has them, a colour choice (the detected ink,
  black, blue, red, purple), Save and Cancel. Live re-trace is debounced;
  Save waits from the slider's first move until the new trace is shown.
- Colours: the paper surface is a fixed light colour, declared as a data colour
  in `AppColors` with a comment on why it ignores the theme; the preset ink
  colours likewise. Everything else uses theme roles, `Spacing` and `Radii`.
- Web: no camera (the sheet already offers it on phones only); library and
  files work. The stamp is synced data, not media, so `mediaAttach` does not
  apply.

### PDF

`_buildDivePage` passes the dive's center stamp to `buildStampArea`, which gains
an optional `PdfStamp` drawn inside the box, fitted and centred, after the same
validation. `PdfStamp` writes the outlines into the file once, as a form
XObject, and each page refers to it. No stamp keeps the empty box.

The export sheet has a Print Dive Center Stamps switch
(`PdfExportOptions.printCenterStamps`), off on every export. It shows with the
Detailed template and is greyed out until Include Verification Areas is on.

Each dive's stamp is shifted by up to 6 pt and tilted by up to 4 degrees
(`StampPlacement`, derived from the dive's id). It is sized by its own
proportions so that it stays inside the border at the furthest shift and tilt,
and so prints at one size on every dive.

## Range of divers

- 0, 1 and hundreds of dive centers; a PDF of 15,000 dives where most share a
  few centers: the stamp is checked, drawn and stored once per center per
  export, not per dive.
- Stamps: a small round club stamp, a wide rectangular shop stamp with fine
  text, a faint or smudged stamp, a light coloured stamp washed out by glare,
  a photo in uneven light or falling off towards an edge, a photo with no
  stamp in it; on blank, ruled or squared paper, beside a margin, inside a
  printed box.
- Phone and desktop widths, light and dark mode, all 12 locales (long labels in
  de and hu).

## Testing

- Vectorizer: synthetic images (a ring, letters with holes, a stamp on a
  gradient, speckle noise, blank paper, a nearly black photo, a huge detailed
  pattern hitting the size cap, a faint tinted ink, glare, paper darkening
  steeply towards an edge, a solid stamp with white letters cropped close,
  photos a pixel or two wide or high).
- Paper lines: on blank paper, photographed thin and close-cropped frames,
  double and triple ones and ones with a divider too, and rows of small letters
  lose nothing. A framed address and lines to write on keep their strokes on
  bowed ruled paper and on squared paper in another ink. Ruled
  lines straight, tilted and bowed, in another colour and in the ink's, up to
  the edges and down to the pieces in the corners, a grid, a margin line, a
  printed frame, a stamp's own frame and a single line in the ink's colour
  (both kept), thick bars (kept), the switch off, and a crop of a real light
  blue stamp on a ruled logbook page
  (`test/fixtures/stamps/ruled_paper_wing.jpg`).
- `StampSvg.parse`: accepts vectorizer output, rejects scripts, `href`,
  foreign elements, malformed numbers, oversize documents.
- Migration rung and `before_open`, repository round trip, sync round trip,
  conflict catalogue entry, agent write keeps the stamp.
- Widgets: section empty and filled, editor sheet in light and dark at phone
  and desktop width.
- PDF: a dive with a stamped center gets the stamp in the box when the option
  is on; with it off, or without a stamp, the box is empty; many dives at one center hold its outlines once; a malformed stamp
  leaves an empty box.
