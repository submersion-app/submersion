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
- The detailed PDF logbook, with verification areas on, prints the stamp of
  each dive's dive center in that dive's Official Stamp box. A dive with no
  center, or a center with no stamp, keeps the empty box for a hand stamp.

## Non-goals

- More than one stamp per center, or a history of stamps.
- Multi-colour stamps, gradients, or keeping the photo's texture.
- Stamps on anything other than a dive center (buddies, instructors, dives).
- A stamp in the simple PDF template, which draws no stamp box today.
- Agents setting a stamp. Like the logo, an agent edit keeps the stamp the
  diver picked (`center_writes.dart`).
- Applying the stamp to a dive automatically as proof the center confirmed it.
  It is the diver's own copy of the stamp, not a signature by the center.

## Anti-goals

- Rendering an SVG the app did not write. A stamp can arrive by sync, restore
  or a hand-edited database, so every read path validates the document against
  the subset the vectorizer emits before drawing it, in the app and in the PDF.
- Freezing the UI. Vectorizing a 1600 px photo runs off the UI isolate.
- A stamp that is unreadable in dark mode. The stamp is drawn on a fixed light
  paper surface, as it would appear on paper, whatever the theme.

## Design

### Storage

- New nullable TEXT column `dive_centers.stamp_svg`, schema v460 (renumber if
  main takes it first). No backfill; re-asserted in `before_open`, as the logo
  is.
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
- a new `ImageEncodeSpec.stampSource`: square, at most 1600 px, JPEG quality
  92. The square crop is fine for round and rectangular stamps alike because
  the vectorizer trims the result to the ink.

### Vectorizing

`lib/features/dive_centers/domain/services/stamp_vectorizer.dart`, pure Dart
on the `image` package, run through `compute`:

1. Decode, convert to luminance.
2. Flatten uneven lighting: divide by a heavily blurred copy (the paper).
3. Threshold with Otsu's method; the diver's adjustment shifts it.
4. Remove specks smaller than a set area (connected components).
5. Ink colour: the median RGB of the ink pixels in the original photo.
6. Trace closed outlines with marching squares on a one-pixel padded mask, and
   simplify them with Ramer-Douglas-Peucker.
7. Emit one `<path fill="#rrggbb" fill-rule="evenodd">` in an `<svg>` whose
   `viewBox` is the ink's bounding box plus a margin. Coordinates are rounded
   to one decimal.

It returns a `StampVectorResult` (svg, ink colour, path count) or a typed
failure: no ink found, or too complex for the size cap.

The dive 3D contour builder (`marchGrid`) traces open isobaths and skips
cells at or below zero; a stamp needs closed rings for even-odd fill, so the
tracer is its own small function rather than a dependency on `dive_3d`.

### Validation

`StampSvg.parse(String)` accepts only the vectorizer's subset: one `<svg>`
with a numeric `viewBox`, `<path>` children with `d`, `fill` as `#rrggbb` and
`fill-rule`, nothing else (no scripts, no `href`, no styles, no entities). It is
used before saving and on every read before drawing. An invalid stamp draws as
absent and logs a warning.

### Screens

- **Detail page:** a Stamp section with the stamp drawn by `jovial_svg` on the
  paper surface, and Add, Replace and Remove actions. Empty state: a short
  explanation and Add stamp.
- **Stamp editor sheet** (after the crop): photo and vector side by side
  (stacked on a phone), an "Ink" slider (lighter to bolder), a colour choice
  (the detected ink, black, blue, red, purple), Save and Cancel. Live re-trace
  is debounced.
- Colours: the paper surface is a fixed light colour, declared as a data colour
  in `AppColors` with a comment on why it ignores the theme; the preset ink
  colours likewise. Everything else uses theme roles, `Spacing` and `Radii`.
- Web: no camera (the sheet already offers it on phones only); library and
  files work. The stamp is synced data, not media, so `mediaAttach` does not
  apply.

### PDF

`_buildDivePage` passes the dive's center stamp to `buildStampArea`, which gains
an optional `svg` drawn with `pw.SvgImage` inside the box, fitted and centred,
after the same validation. No stamp keeps the empty box.

## Range of divers

- 0, 1 and hundreds of dive centers; a PDF of 15,000 dives where most share a
  few centers: the SVG is parsed once per center per export, not per dive.
- Stamps: a small round club stamp, a wide rectangular shop stamp with fine
  text, a faint or smudged stamp, a photo in uneven light, a photo with no
  stamp in it.
- Phone and desktop widths, light and dark mode, all 12 locales (long labels in
  de and hu).

## Testing

- Vectorizer: synthetic images (a ring, letters with holes, a stamp on a
  gradient, speckle noise, blank paper, a nearly black photo, a huge detailed
  pattern hitting the size cap).
- `StampSvg.parse`: accepts vectorizer output, rejects scripts, `href`,
  foreign elements, malformed numbers, oversize documents.
- Migration rung and `before_open`, repository round trip, sync round trip,
  conflict catalogue entry, agent write keeps the stamp.
- Widgets: section empty and filled, editor sheet in light and dark at phone
  and desktop width.
- PDF: a dive with a stamped center gets an `SvgImage` in the box; without,
  the box is empty.
