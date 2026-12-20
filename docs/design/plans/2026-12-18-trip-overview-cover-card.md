# Trip Overview cover card Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When a trip has a cover photo, draw the cover band, the type/location/resort line and the trip totals in one card on the trip Overview, as the dive header does.

**Architecture:** `TripHeaderRows` gains an optional `footer` and, with a cover, wraps band, rows and footer in a clipped `Card`. `TripStoryTripPage` passes its totals as that footer instead of drawing them on their own, so they sit inside the header's edit frame.

**Tech Stack:** Flutter, Riverpod, flutter_test.

**Spec:** `docs/design/specs/2026-12-18-trip-overview-cover-card-design.md`

## Global Constraints

- A trip with no cover looks exactly as it does today.
- Colours, spacing and radii come from the theme and `Spacing` / `Radii`, never literals (docs/developer/ui-conventions.md).
- The trip name stays on the photo.
- No new l10n strings.

## Review Focus

- A trip with a cover and no dives: the card holds band and line, no empty totals row.
- A cover that cannot draw (resolver returns unavailable): the card keeps the band's height with the placeholder.
- Phone width (320) with a long resort name and text scale 2: no overflow inside the card.
- Unlocked with the header card open: the totals give way to the editor with the rest of the card.
- Locked, a cover and no header values: the card still shows the band (and the totals when there are dives).

---

### Task 1: The header card in `TripHeaderRows`

**Files:**
- Modify: `lib/features/trips/presentation/editing/trip_header_card_editor.dart` (`TripHeaderRows`)
- Test: `test/features/trips/presentation/editing/trip_header_rows_cover_test.dart`

**Interfaces:**
- Produces: `const TripHeaderRows({Key? key, required Trip trip, Widget? footer})`; `static const coverCardKey = Key('trip-header-cover-card')` on the `Card` drawn with a cover.

- [ ] **Step 1: Write the failing tests** in the cover test file:
  - `a cover puts the band, the rows and the footer in one card`: trip with `location: 'Kralendijk'` and a cover, `footer: const Text('TOTALS')`; expect `find.byKey(TripHeaderRows.coverCardKey)` found once, and `CoverBand`, `find.text('Kralendijk')`, `find.text('TOTALS')` each a descendant of it; expect the band's top equals the card's top (band across the top edge).
  - `no cover draws no card and the footer below the rows`: same trip without cover; `coverCardKey` finds nothing, `find.byType(Card)` finds nothing, `TOTALS` top is below `Kralendijk` bottom.
  - `no cover and no values still draws the footer`: liveaboard trip with no values, locked, `footer: Text('TOTALS')`; `TOTALS` found.
  - `a cover with no values and no footer is a card holding the band alone`: `coverCardKey` found, `find.byKey(const Key('trip-header-rows'))` finds nothing.
  - `a cover that cannot draw keeps the card and the band's height`: pump with `resolverData: const UnavailableData(...)` (whatever `UnavailableData` takes in `media_source_data.dart`); card found, `CoverBand` height equals `CoverBand.heightFor(cardWidth)`.
- [ ] **Step 2: Run them, expect the card and footer tests to fail** (`footer` not defined): `flutter test test/features/trips/presentation/editing/trip_header_rows_cover_test.dart`
- [ ] **Step 3: Implement.** Add `footer`. Early return becomes: nothing to show only when no items, locked, no cover and no footer (then `SizedBox.shrink`). Without a cover: rows (when items or unlocked) then footer in a `Column`, or whichever alone. With a cover: `Card(key: coverCardKey, margin: EdgeInsets.zero, clipBehavior: Clip.antiAlias, child: Column[CoverBand(item, title: trip.name, onTap: openCoverPhoto), rows?, footer?])`; inside the card the rows sit in `Padding(EdgeInsetsDirectional.fromSTEB(Spacing.s12, Spacing.s8, Spacing.s4, 0))`, which with their own start inset of 4 puts the first icon 16 from the card edge, under the band's title (`Spacing.s16`); footer padded `EdgeInsets.only(bottom: Spacing.s12)`. Drop `HeaderCoverBand` here (the card clips). Update the class doc comment.
- [ ] **Step 4: Run the tests, expect PASS.**
- [ ] **Step 5: Commit** `feat(trips): draw a trip's cover, header line and footer in one card`, staging the two files by path.

### Task 2: The totals go into the card on the story's Trip page

**Files:**
- Modify: `lib/features/trips/presentation/widgets/story/trip_story_trip_page.dart`
- Test: `test/features/trips/presentation/widgets/story/trip_story_trip_page_test.dart`

**Interfaces:**
- Consumes: `TripHeaderRows(trip:, footer:)`, `TripHeaderRows.coverCardKey` from Task 1.

- [ ] **Step 1: Write the failing tests** (add a `cover` option to `pumpTripPage` that overrides `coverMediaProvider` and installs `mediaResolverOverride()`, and give `_trip` a `coverMediaId`):
  - `a trip with a cover shows its totals inside the cover card`: `find.descendant(of: coverCardKey, matching: totalsKey)` found once.
  - `a trip with a cover and no dives has a card with no totals`: empty story with cover; card found, `totalsKey` finds nothing, `TripStoryEmptyState` found below the card.
  - `with no cover the totals stay on the page`: existing finished trip; `coverCardKey` nothing, `totalsKey` found and not a descendant of any `Card`.
  - `a cover card fits a phone at twice the text size`: width 320, text scale 2, resort name 40 characters; `tester.takeException()` is null.
- [ ] **Step 2: Run, expect the cover tests to fail.**
- [ ] **Step 3: Implement.** Build `_Totals` once (with its `Padding(fromLTRB(8, 16, 8, 16))`) when `!story.isEmpty`, pass it as `footer:` to `TripHeaderRows` inside the existing `framed(TripCardId.header, ...)`, and remove the separate totals block from the non-empty branch. The order test (dates, totals, day lines, notes, documents) must still pass unchanged.
- [ ] **Step 4: Run the whole file, expect PASS.**
- [ ] **Step 5: Run `dart format .` and `flutter analyze`, then commit** `feat(trips): put a trip's totals in its cover card`.

The Prepare overview needs no change: it calls `TripHeaderRows` with no footer and gets the band-and-line card from Task 1.
