# Upcoming Trip Edge Stripe Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Mark every upcoming (or in-progress) trip row in the trip list with
a coloured stripe on its leading edge, in the detailed, compact and dense
views.

**Architecture:** One small widget, `UpcomingTripStripe`, overlays a stripe
on the start edge of whatever it wraps. Each of the three trip tiles gains an
`isUpcoming` flag (default `false`) and wraps its content in the stripe; the
trip list passes `trip.isUpcoming`. Global search, which reuses the compact
tile, keeps the default and is unchanged.

**Tech Stack:** Flutter, Riverpod, flutter_test.

**Spec:** `docs/design/specs/2026-12-05-upcoming-trip-edge-stripe-design.md`

## Global Constraints

- Which trips: `Trip.isUpcoming` (end date today or later), the same test as
  the Upcoming section. Past trips render exactly as before.
- Colour: `resolveFeatureAccent(context, ref, surface: AccentSurface.list,
  featureId: 'trips')`, falling back to `Theme.of(context).colorScheme.primary`.
- Leading edge (`start`), so it sits on the right in RTL locales.
- Width `Spacing.s4` (4 logical px) from `lib/core/theme/spacing.dart`.
- Decoration only: wrapped in `ExcludeSemantics`, no label change.
- No colour literals (docs/developer/ui-conventions.md).
- Stripe is a graphic: 3:1 against the card surface on every preset.

## Review Focus

1. RTL locale: the stripe must be on the right edge. Test in Task 1.
2. Selected upcoming row: the selection fill still shows and the stripe stays
   visible. Test in Task 2.
3. List accent toggle off (`accentListIconsProvider` false): stripe falls back
   to `colorScheme.primary`, never disappears. Test in Task 1.
4. A trip that ends today (still "upcoming") carries the stripe; one that
   ended yesterday does not. Test in Task 3.
5. Global search results reuse `CompactTripListTile` and must not gain a
   stripe. Covered by the `isUpcoming` default in Task 2.

---

### Task 1: `UpcomingTripStripe` widget

**Files:**
- Create: `lib/features/trips/presentation/widgets/upcoming_trip_stripe.dart`
- Test: `test/features/trips/presentation/widgets/upcoming_trip_stripe_test.dart`

**Interfaces:**
- Produces: `class UpcomingTripStripe extends ConsumerWidget { const
  UpcomingTripStripe({super.key, required bool show, required Widget
  child}); }` and `const Key upcomingTripStripeKey` on the stripe box, so
  other tests can find it.

- [ ] **Step 1: Write failing tests**
  - `show: false` renders the child and no `upcomingTripStripeKey`.
  - `show: true` finds one stripe; its rect has width 4, the child's full
    height, and `left` equal to the child's left (LTR).
  - Under `Directionality(textDirection: TextDirection.rtl)` the stripe's
    `right` equals the child's right.
  - With `accentListIconsProvider` overridden to `true`, the stripe's
    `ColoredBox.color` equals `FeatureAccentColors.light.of('trips')`; with
    it `false`, it equals `theme.colorScheme.primary`.
  - The stripe adds no semantics node (`tester.getSemantics` of the child
    unchanged / `ExcludeSemantics` ancestor present).
- [ ] **Step 2: Run, expect FAIL** (file missing).
  `flutter test test/features/trips/presentation/widgets/upcoming_trip_stripe_test.dart`
- [ ] **Step 3: Implement.** A `Stack` whose first child is `child` and whose
  second, when `show`, is `PositionedDirectional(start: 0, top: 0, bottom: 0,
  width: Spacing.s4)` holding `ExcludeSemantics(ColoredBox(key:
  upcomingTripStripeKey, color: accent ?? primary))`. When `!show`, return
  `child` unwrapped so past rows keep their exact tree.
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(trips): add upcoming trip edge stripe widget`.

### Task 2: Tiles carry the stripe

**Files:**
- Modify: `lib/features/trips/presentation/widgets/trip_list_content.dart`
  (`TripListTile`)
- Modify: `lib/features/trips/presentation/widgets/compact_trip_list_tile.dart`
- Modify: `lib/features/trips/presentation/widgets/dense_trip_list_tile.dart`
- Test: `test/features/trips/presentation/widgets/compact_trip_list_tile_test.dart`,
  `dense_trip_list_tile_test.dart`, `trip_list_tile_layout_test.dart`

**Interfaces:**
- Consumes: `UpcomingTripStripe`, `upcomingTripStripeKey` (Task 1).
- Produces: a `final bool isUpcoming;` constructor field, default `false`, on
  `TripListTile`, `CompactTripListTile` and `DenseTripListTile`.

- [ ] **Step 1: Write failing tests**, one per tile file:
  - `isUpcoming: true` finds one `upcomingTripStripeKey` inside the tile.
  - Default (`isUpcoming` omitted) finds none.
  - `isUpcoming: true, isSelected: true` still finds the stripe, and the
    `Card` (or dense row container) still has the selected colour.
- [ ] **Step 2: Run, expect FAIL** (no named parameter `isUpcoming`).
- [ ] **Step 3: Implement.** Detailed and compact: set
  `clipBehavior: Clip.antiAlias` on the `Card` so the stripe follows its
  rounded corners, and wrap the card's child in `UpcomingTripStripe(show:
  isUpcoming, ...)`. Dense: wrap the row's content inside its decorated
  container the same way.
- [ ] **Step 4: Run the three test files, expect PASS.**
- [ ] **Step 5: Commit** `feat(trips): draw the stripe on upcoming trip tiles`.

### Task 3: Trip list passes `isUpcoming`

**Files:**
- Modify: `lib/features/trips/presentation/widgets/trip_list_content.dart`
  (`_buildTripList`, the three tile constructors)
- Test: `test/features/trips/presentation/widgets/trip_list_upcoming_test.dart`

**Interfaces:**
- Consumes: `isUpcoming` on the three tiles (Task 2).

- [ ] **Step 1: Write failing tests** in the existing upcoming group, for each
  of `ListViewMode.detailed`, `compact`, `dense`:
  - The upcoming and the in-progress trip rows each contain a stripe
    (`find.descendant(of: <row of trip name>, matching:
    find.byKey(upcomingTripStripeKey))`), the past trip row none.
  - A trip ending today has a stripe; a trip that ended yesterday has none.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.** Pass `isUpcoming: tripWithStats.trip.isUpcoming`
  to each tile in the `switch (viewMode)`.
- [ ] **Step 4: Run, expect PASS.** Also run
  `test/features/trips/presentation/widgets/trip_list_nesting_test.dart` to
  confirm side trip rows still lay out.
- [ ] **Step 5: Commit** `feat(trips): mark upcoming trips in the trip list`.

### Task 4: Contrast on every preset

**Files:**
- Test: `test/core/theme/theme_preset_accents_test.dart`

- [ ] **Step 1: Add test** `trips stripe clears 3:1 on every preset card`:
  for each preset and brightness, the card colour composited as the buddies
  test does; assert `contrastRatio(tripsAccent, card) >= 3` and
  `contrastRatio(colorScheme.primary, card) >= 3` (the fallback), and the
  same two against the selected fill
  `Color.alphaBlend(primaryContainer.withValues(alpha: 0.5), card)`.
- [ ] **Step 2: Run.** If a preset fails, report which; the fix is a theme
  decision to raise with the user, not a silent change.
- [ ] **Step 3: Commit** `test(trips): hold the upcoming stripe to 3:1 on every preset`.
