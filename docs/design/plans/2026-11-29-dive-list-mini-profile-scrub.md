# Dive list mini profile scrub Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, in this session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Scrub a dive list row's mini profile (hover or sideways drag) to move the shared profile cursor, and show the shared cursor as a dot on that mini profile.

**Architecture:** One app-wide `listProfileCursorProvider` holds `(diveId, seconds)`. The list's new `DiveListMiniProfile` writes it while scrubbed and paints a dot from it in its own layer. `DiveListCursorBridge`, mounted on the dive detail page, converts between it and the index-based `profileTrackingIndexProvider(diveId)` using the chart's own series, as `PopOutCursorBridge` does for the pop-out.

**Tech Stack:** Flutter, Riverpod (`core/providers/provider.dart` legacy `StateProvider`), fl_chart (existing `DiveProfileMiniChart`).

**Revised after review (2026-11-29):** the mini profile became display-only, so the scrub input (Task 2's hover and drag, and its tests), `MiniProfileGeometry.secondsAtX`, and the bridge's list-to-detail direction were removed. What remains is the shared geometry, the dot, and a one-way bridge that also clears the dot when the detail page goes away.

**Spec:** `docs/design/specs/2026-11-29-dive-list-mini-profile-scrub-design.md` (issue #5223)

## Global Constraints

- Marker is a dot only, no vertical line, on the curve at the cursor time's depth, in the row's accent colour.
- No readout, nothing persisted; the cursor clears when the finger lifts or the mouse leaves.
- Tap/click still opens the dive (`RecordListCard.onTap`); vertical drags and trackpad scrolls still scroll the list.
- No per-row loading: the mini profile uses only the batch cache series it already draws.
- A moving dot repaints only itself: `DiveListTile` must not watch the cursor.
- Dives drawn as the estimated outline (`EstimatedProfileMiniChart`) are not scrubbable.
- Colours, sizes and radii from the theme APIs in `docs/developer/ui-conventions.md`; no em-dashes anywhere.

## Review Focus

1. A row scrolled out of the list (unmounted) while it owns the cursor must clear it, or the detail pane keeps a stuck cursor. Test in Task 2.
2. A wheel scroll under a still mouse moves rows beneath the pointer: the new row starts scrubbing on enter (no move needed) and the old row clears on exit. Test in Task 2.
3. Cursor seconds outside the mini profile's time domain (detail series longer than the summary, or starting before 0, #4296) clamp the dot to the nearest edge instead of drawing off the chart. Test in Task 1.
4. A profile whose depths are all 0 must not divide by zero: the dot sits on the top edge. Test in Task 1.
5. The bridge's landing on the chart's nearest sample must not echo back into the list cursor and jump the dot. Test in Task 3.

---

### Task 1: Mini profile geometry, shared by the chart and the dot

**Files:**
- Create: `lib/features/dive_log/presentation/utils/mini_profile_geometry.dart`
- Modify: `lib/features/dive_log/presentation/widgets/dive_profile_chart.dart` (`DiveProfileMiniChart.build`, around line 8288)
- Test: `test/features/dive_log/presentation/utils/mini_profile_geometry_test.dart`

**Interfaces:**
- Produces: `class MiniProfileGeometry` with `factory MiniProfileGeometry.of(List<DiveProfilePoint> profile)`, fields `double minX`, `double maxX`, `double depthScale` (max depth x 1.1, the chart's `-minY`), `bool leadIn`; methods `int secondsAtX(double dx, double width)` and `Offset dotOffset(int seconds, Size size)`.

- [ ] **Step 1: Write the failing tests**, profile `[(60,0), (120,10), (240,20), (360,0)]` (lead-in applies: first sample 60 <= interval 60):
  - `secondsAtX maps the box width onto the time domain`: `secondsAtX(0, 100) == 0`, `secondsAtX(100, 100) == 360`, `secondsAtX(50, 100) == 180`, `secondsAtX(-5, 100) == 0`, `secondsAtX(130, 100) == 360`.
  - `dotOffset interpolates the drawn segment`: size `Size(360, 44)`, seconds 180 gives `Offset(180, 15 / 22 * 44)` (depth 15 of scale 22), within 1e-9.
  - `dotOffset follows the surface lead-in`: seconds 30 gives `Offset(30, 0)`.
  - `dotOffset clamps outside the domain`: seconds -40 gives x 0; seconds 900 gives x 360, y 0.
  - `an all-surface profile draws the dot on the top edge`: `[(0,0),(60,0)]`, seconds 30 gives y 0, finite.
  - `negative timestamps widen the domain` (#4296): `[(-30,0),(30,5),(90,0)]` gives `minX == -30`.
- [ ] **Step 2: Run** `flutter test test/features/dive_log/presentation/utils/mini_profile_geometry_test.dart`. Expected: FAIL, `MiniProfileGeometry` not found.
- [ ] **Step 3: Implement `MiniProfileGeometry`** from `profileTimeDomain` and `shouldDrawSurfaceLeadIn`; the depth line it interpolates is exactly the chart's spots (lead-in `(0,0)` then the samples, straight segments). Then make `DiveProfileMiniChart` read `minX`, `maxX` and `-depthScale` from it, so the two can never disagree.
- [ ] **Step 4: Run** the geometry test plus `test/features/dive_log/presentation/widgets/dive_profile_chart_test.dart --plain-name "DiveProfileMiniChart"` (if no such group exists, the geometry test alone). Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): share the mini profile's axis geometry`.

### Task 2: Scrubbable mini profile in the dive list

**Files:**
- Create: `lib/features/dive_log/presentation/providers/list_profile_cursor_provider.dart`
- Create: `lib/features/dive_log/presentation/widgets/dive_list_mini_profile.dart`
- Modify: `lib/features/dive_log/presentation/pages/dive_list_page.dart:981-993` (the `DiveProfileMiniChart` branch only)
- Test: `test/features/dive_log/presentation/widgets/dive_list_mini_profile_test.dart`

**Interfaces:**
- Consumes: `MiniProfileGeometry` (Task 1).
- Produces: `typedef ListProfileCursor = ({String diveId, int seconds});`, `final listProfileCursorProvider = StateProvider<ListProfileCursor?>((ref) => null);`, `int? listCursorSecondsFor(ListProfileCursor? cursor, String diveId)`; widget `DiveListMiniProfile({required String diveId, required List<DiveProfilePoint> profile, required double height, Color? color})`; dot widget key `ValueKey('mini-profile-dot')`.

- [ ] **Step 1: Write the failing widget tests** (pump inside `testApp` in a vertical `ListView` with a tappable `InkWell` parent, profile from Task 1's tests, width 120, height 50):
  - `hovering writes this dive's seconds`: mouse gesture moved to x 60 sets the provider to `(diveId: 'd1', seconds: 180)`.
  - `entering without moving starts the scrub` (Review Focus 2): `addPointer` inside the box, then `pump`; the provider is set.
  - `leaving clears it`: move out of the box; provider null.
  - `leaving does not clear another dive's cursor`: hover into d1's box, then write `('d2', 10)` to the provider (the detail pane scrubbing another dive), then move out of d1's box; the provider stays `('d2', 10)`.
  - `a sideways touch drag scrubs and lifting clears`: `startGesture` then move +40 px horizontally gives a non-null cursor; `up()` gives null.
  - `a vertical touch drag scrolls instead`: drag 0,-200 from the box; provider stays null and the list offset changed.
  - `a tap still reaches the row`: `tap` on the box calls the parent `onTap` once and leaves the provider null.
  - `the dot shows only for this dive`: provider `('d2', 120)` finds no `mini-profile-dot`; `('d1', 180)` finds one whose painter position equals `MiniProfileGeometry.of(profile).dotOffset(180, Size(120, 50))`.
  - `unmounting while owning the cursor clears it` (Review Focus 1): hover, then pump an empty tree, `pump()` again; provider null.
- [ ] **Step 2: Run** `flutter test test/features/dive_log/presentation/widgets/dive_list_mini_profile_test.dart`. Expected: FAIL, files not found.
- [ ] **Step 3: Implement the provider file** (doc comment: why seconds, not an index: the list draws a 120-sample summary).
- [ ] **Step 4: Implement `DiveListMiniProfile`** as a `ConsumerStatefulWidget`: `MouseRegion(onEnter, onHover, onExit)` writing via `MiniProfileGeometry.secondsAtX`; a `GestureDetector` with `onHorizontalDragStart/Update/End/Cancel` and `supportedDevices: {PointerDeviceKind.touch, PointerDeviceKind.stylus, PointerDeviceKind.invertedStylus}` (mouse scrubs by hover, trackpad keeps scrolling); a `Stack` of the unchanged `DiveProfileMiniChart` and an `IgnorePointer` + `RepaintBoundary` `Consumer` that selects `listCursorSecondsFor(..., diveId)` and paints the dot (radius 3.5, accent fill, 1.5 outline in `colorScheme.surface`). Write only on change; clear only when the provider holds this dive. In `dispose`, if this row owns the cursor, clear it in a microtask through the `ProviderContainer` captured in `initState` (a provider cannot be written while the tree is finalizing).
- [ ] **Step 5: Swap the list row's `DiveProfileMiniChart` for `DiveListMiniProfile`** (same `profile`, `height: 50`, `color: accentColor`). Leave the `EstimatedProfileMiniChart` branch alone.
- [ ] **Step 6: Run** the new test file and `test/features/dive_log/presentation/pages/dive_list_tile_profile_cache_test.dart test/features/dive_log/presentation/pages/dive_list_tile_estimated_profile_test.dart test/features/dive_log/presentation/pages/dive_list_tile_lazy_profile_test.dart`. Expected: PASS.
- [ ] **Step 7: Commit** `feat(dive-log): scrub the dive list's mini profile`.

### Task 3: Bridge the list cursor to the detail charts

**Files:**
- Create: `lib/features/dive_log/presentation/widgets/dive_detail/dive_list_cursor_bridge.dart`
- Modify: `lib/features/dive_log/presentation/pages/dive_detail_page.dart` (wrap `content`, the `PinnedProfileOverlay`, around line 637)
- Test: `test/features/dive_log/presentation/widgets/dive_detail/dive_list_cursor_bridge_test.dart`

**Interfaces:**
- Consumes: `listProfileCursorProvider`, `listCursorSecondsFor` (Task 2); `profileTrackingIndexProvider`, `setProfileCursorSeconds`, `indexForTimestamp` (existing).
- Produces: `DiveListCursorBridge({required String diveId, required List<DiveProfilePoint> chartProfile, required Widget child})`, a `ConsumerWidget` that adds nothing to `child`.

- [ ] **Step 1: Write the failing tests**, chart profile samples every 10 s from 0 to 600:
  - `a list scrub moves the detail cursor`: list `('d1', 125)` sets index 12.
  - `the landing is not echoed back` (Review Focus 5): after that, the list cursor is still exactly `('d1', 125)`.
  - `a detail scrub shows on the list`: index 30 sets list `('d1', 300)`.
  - `clearing either side clears the other`: list null clears index; index null clears list.
  - `another dive's list scrub leaves this dive alone`: index 30 set, then list `('d2', 50)`; index cleared (this dive no longer owns the list cursor) and list stays `('d2', 50)`.
  - `a detail clear does not wipe another dive's list scrub`: list `('d2', 50)`, index set null; list stays `('d2', 50)`.
- [ ] **Step 2: Run** `flutter test test/features/dive_log/presentation/widgets/dive_detail/dive_list_cursor_bridge_test.dart`. Expected: FAIL, file not found.
- [ ] **Step 3: Implement the bridge** with two `ref.listen`s in `build`, as `PopOutCursorBridge` does. The list listener applies `listCursorSecondsFor(next)` only when it differs from `listCursorSecondsFor(prev)`, through `setProfileCursorSeconds`. The index listener writes `(diveId, chartProfile[index].timestamp)`, except when the list already holds this dive at seconds that land on the same index; on null it clears the list cursor only if this dive owns it.
- [ ] **Step 4: Mount it on the detail page**: `Consumer(builder: (context, ref, child) => DiveListCursorBridge(diveId: dive.id, chartProfile: watchChartProfile(ref, dive), child: child!), child: content)`, so only the `Consumer` rebuilds when the series changes, and the bridge outlives the full chart scrolling away behind the pinned strip.
- [ ] **Step 5: Run** the bridge test plus `test/features/dive_log/presentation/pages/dive_detail_page_test.dart` if it exists (else the closest `dive_detail_page*_test.dart` files by path). Expected: PASS.
- [ ] **Step 6: Commit** `feat(dive-log): show the detail cursor on the list's mini profile`.

### Task 4: Verify

- [ ] `dart format .`, `flutter analyze` (no issues), and every test file touched above, by path.
- [ ] After screenshots (headless goldens, `test/_pr_shots/`, never committed): the row before and after a hover, light and dark.
