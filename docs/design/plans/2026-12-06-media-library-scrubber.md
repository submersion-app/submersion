# Media Library Scrubber Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give the Media library's Grid, By dive and Timeline views the Dives list scrubber, reaching the whole library, with the thumb, labels and grid in exact step.

**Architecture:** A light whole-library index query shares `getPage`'s where clause, joins and ordering. A `mediaScrubberIndexProvider` refetches it on each library reload through a latest-only runner. A `MediaLibraryScrubber` widget wraps `JustifiedMediaScrollView`, builds slots, markers, ticks, stripes and density from the index, and gives `ListScrubber` an exact slot-to-offset mapping built from the `JustifiedMediaTable`. `ListScrubber` takes that mapping as an optional parameter; Dives passes none.

**Tech Stack:** Flutter, Riverpod (legacy StateNotifier for the library), Drift.

**Spec:** `docs/design/specs/2026-12-06-media-library-scrubber-design.md` (issue #5449)

## Global Constraints

- Dives scrubber behaviour unchanged: with `mapping == null`, `ListScrubber` calls the existing `scrollForSlot` / `slotPositionForScroll` exactly as today.
- Labels never disagree with the grid: the index uses the same where clause, joins, group keys, sort expression and id tiebreak as `getPage`, from shared code.
- Colours, type and spacing from the APIs in `docs/developer/ui-conventions.md`; favourites in `AppColors.favorite`; trip-like stripes in `colorScheme.tertiary.withValues(alpha: 0.7)` as Dives does.
- Dates through `UnitFormatter` (the active diver's format); sizes through `formatBytes` from `lib/shared/utils/byte_format.dart`.
- Every new user-visible string goes through l10n (`lib/l10n/arb/app_en.arb`, then the generator), and existing strings are reused where they exist.
- Files stay under 800 lines; `media_library_repository.dart` is at 777, so the index query goes in a `part` file.
- No em-dashes anywhere. Only the test files written or changed get run locally, by path.

## Review Focus

1. **Fully loaded library at the bottom:** scrolled to the end of a library that is fully loaded, the thumb sits at the bottom of the track, not one viewport short. Pinned in Task 1 (`KnotSlotMapping` collapses clamped knots to the last slot).
2. **Grouped order equals the index order:** `groupByDive` and `groupByTimeline` flattened must equal the page order, or slot `i` of the index would label a different photo than loaded entry `i`. Pinned in Task 6 (flatten test) and Task 2 (index order equals `getPage` with grouping).
3. **Filter, sort or view change while an index read is in flight:** the old index must not label the new order. Pinned in Task 4 (`builtFor` mismatch gives an empty entry list until the new read lands).
4. **A burst of library changes during an import:** at most one index read runs and one waits. Pinned in Task 4 (`LatestOnlyRunner` test with ten requests).
5. **iOS status-bar tap and the wheel zoom still work:** the view stays the primary scroll view on mobile; Ctrl + wheel still zooms. Pinned in Task 8.

---

### Task 1: Exact slot mapping in `ListScrubber`

**Files:**
- Create: `lib/shared/widgets/list_scrubber/list_scrubber_mapping.dart`
- Modify: `lib/shared/widgets/list_scrubber/list_scrubber.dart` (constructor, the `slotPositionForScroll` call near line 344, `_followTarget` near line 600)
- Test: `test/shared/widgets/list_scrubber/list_scrubber_mapping_test.dart`

**Interfaces:**
- Produces:
  - `abstract class ListScrubberMapping { double scrollForSlot(num slot, {required double maxScrollExtent}); double slotForScroll(double pixels, {required double maxScrollExtent}); }`
  - `class KnotSlotMapping implements ListScrubberMapping { KnotSlotMapping({required List<int> slots, required List<double> offsets, required int lastSlot}); }` where `slots` ascend strictly from 0, `offsets` do not decrease, and `lastSlot` is the last loaded slot.
  - `ListScrubber({..., ListScrubberMapping? mapping})`

`KnotSlotMapping` is piecewise linear through the knots, with a final knot `(lastSlot, +inf)`. Before use, each offset is clamped to `maxScrollExtent`. A run of knots clamped to the same offset keeps only its last slot for `slotForScroll`, so the thumb reaches the end. `scrollForSlot` interpolates between neighbouring knots and clamps to `[0, maxScrollExtent]`.

- [ ] **Step 1: Write failing tests**

```dart
// Knots: rows start at slots 0, 4, 7, 10 at offsets 0, 100, 200, 300.
final m = KnotSlotMapping(slots: [0, 4, 7, 10], offsets: [0, 100, 200, 300], lastSlot: 12);
test('a row start maps to its top', () {
  expect(m.scrollForSlot(4, maxScrollExtent: 1000), 100);
  expect(m.slotForScroll(200, maxScrollExtent: 1000), 7);
});
test('between knots interpolates both ways', () {
  expect(m.scrollForSlot(5.5, maxScrollExtent: 1000), closeTo(150, 1e-9));
  expect(m.slotForScroll(150, maxScrollExtent: 1000), closeTo(5.5, 1e-9));
});
test('knots past the extent collapse to the last slot at the end', () {
  expect(m.slotForScroll(250, maxScrollExtent: 250), 12);
  expect(m.scrollForSlot(10, maxScrollExtent: 250), 250);
  expect(m.slotForScroll(225, maxScrollExtent: 250), closeTo(7 + 5 * 0.5, 1e-9));
});
test('a single slot maps to zero', () { /* slots [0], offsets [0], lastSlot 0 */ });
```

Add a widget test in the same file: a `ListScrubber` over a 600-row `ListView` with a `mapping` whose knots are row `i` at `i * 40 + 500` (a 500 px header above). Dragging the thumb to slot 100 scrolls the list to `4500`, and `ListScrubber.currentValueKey` shows `labelFor(100)`. Copy the hover and drag helpers from `test/shared/widgets/list_scrubber/scrubber_hover.dart`.

- [ ] **Step 2: Run** `flutter test test/shared/widgets/list_scrubber/list_scrubber_mapping_test.dart`. Expected: compile failure, `KnotSlotMapping` not defined.
- [ ] **Step 3: Implement** `KnotSlotMapping` and the `mapping` parameter. In `ListScrubber`, write `widget.mapping?.slotForScroll(...) ?? slotPositionForScroll(...)` and the same for `scrollForSlot` in `_followTarget`. Leave track placement and `scrubberWanted` as they are.
- [ ] **Step 4: Run** the new test plus `test/shared/widgets/list_scrubber/list_scrubber_test.dart` and `list_scrubber_smooth_test.dart` (Dives unchanged). Expected: PASS.
- [ ] **Step 5: Commit** `feat(media): optional exact slot mapping for the list scrubber`

### Task 2: Whole-library scrubber index query

**Files:**
- Create: `lib/features/media/domain/entities/media_scrubber_entry.dart`
- Create: `lib/features/media/data/repositories/media_library_scrubber_index.dart` (`part of 'media_library_repository.dart'`)
- Modify: `lib/features/media/data/repositories/media_library_repository.dart` (in `getPage`, move the where clause, joins, `groupKeys` and `orderBy` into a private `_LibraryQueryParts _queryParts(diverId, filter, sort, grouping)` record; `getPage` uses it unchanged)
- Test: `test/features/media/data/media_library_scrubber_index_test.dart`

**Interfaces:**
- Produces:
  - `class MediaScrubberEntry extends Equatable` with fields `String id`, `DateTime takenAt` (the `_dateKey` value as wall-clock UTC, as `mediaItemFromRow` reads it), `String? fileName`, `int? fileSize` (null for the `-1` default), `bool isFavorite`, `String? diveId`, `int? diveNumber`, `DateTime? diveDateTime` (wall-clock UTC), `String? siteName`, `String? siteId`, `String? attachedSiteName`, `String? equipmentId`, `String? attachedEquipmentName`, `String? diveCenterId`, `String? attachedDiveCenterName`, and `copyWith`.
  - `Future<List<MediaScrubberEntry>> MediaLibraryRepository.getScrubberIndex({required String? diverId, MediaLibraryFilter filter = MediaLibraryFilter.none, SortState<MediaSortField> sort = kDefaultMediaSort, MediaLibraryGrouping grouping = MediaLibraryGrouping.none})`

`getScrubberIndex` is a `selectOnly(media).join(parts.joins)` that adds only the columns above, with no limit. It logs and rethrows on failure, as `getPage` does.

- [ ] **Step 1: Write failing tests.** Use the seeding helpers of `media_library_repository_test.dart`. Seed 30 rows over 6 dives, plus site-attached, equipment-attached and unlinked rows. Include ties: equal taken times, equal names and missing sizes. For every `MediaSortField` x direction x `MediaLibraryGrouping`:

```dart
final pageIds = [for (final e in (await repo.getPage(diverId: d, sort: s, grouping: g, limit: 1000)).entries) e.item.id];
final indexIds = [for (final e in await repo.getScrubberIndex(diverId: d, sort: s, grouping: g)) e.id];
expect(indexIds, pageIds);
```

Add tests that a filter (a `MediaLibraryFilter` with a dive set) limits both alike, and that the fields read back: favourite, dive number, site name, attached names, and `fileSize` null when unset.

- [ ] **Step 2: Run** `flutter test test/features/media/data/media_library_scrubber_index_test.dart`. Expected: compile failure.
- [ ] **Step 3: Implement** the parts extraction, the entity and the query.
- [ ] **Step 4: Run** the new test plus `test/features/media/data/media_library_repository_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(media): whole-library scrubber index in page order`

### Task 3: Library revision and `loadThrough`

**Files:**
- Modify: `lib/features/media/presentation/providers/media_library_providers.dart`
- Test: `test/features/media/presentation/media_library_load_through_test.dart`

**Interfaces:**
- Produces:
  - `MediaLibraryState.revision` (`int`, default 0, part of `props` and `copyWith`). Each write of `_reloadLoadedRows` that changes the rows takes a fresh value from a top-level counter, so a new notifier never repeats an old one's value. `_appendAfter`, `loadMore` and the error states carry the revision unchanged.
  - `Future<bool> MediaLibraryNotifier.loadThrough(String id, {required int targetIndex})`: it is queued on `_pagingQueue`. It returns true at once when `id` is loaded. Otherwise it appends after the cursor with `limit: targetIndex + 1 - loaded + MediaLibraryRepository.pageSize`. It returns whether `id` is then loaded, and false on a failed read or no cursor.

- [ ] **Step 1: Write failing tests** with a fake repository that records `getPage` calls:
  - `loadThrough` for row 150 of 400, with 60 loaded, appends in one read of `limit: 151 - 60 + 60` and returns true.
  - `loadThrough` for an id that is not in the result returns false.
  - It is queued behind a running `loadMore`, not beside it.
  - The revision changes after the first page and after a change refresh that alters the rows. It does not change after a `loadMore` or after a refresh that changes nothing.
- [ ] **Step 2: Run** `flutter test test/features/media/presentation/media_library_load_through_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the new test plus `test/features/media/presentation/media_library_refresh_test.dart` and `media_library_window_reload_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(media): library revision and load-through for scrubber drops`

### Task 4: Index provider with coalesced reads

**Files:**
- Create: `lib/features/media/presentation/helpers/latest_only_runner.dart`
- Create: `lib/features/media/presentation/providers/media_scrubber_providers.dart`
- Test: `test/features/media/presentation/media_scrubber_providers_test.dart`

**Interfaces:**
- Produces:
  - `class LatestOnlyRunner<T> { Future<T> run(Future<T> Function() fetch); }`. If idle, it starts `fetch`. If running, `fetch` replaces any waiting fetch, and every caller since the running one started gets the waiting fetch's result.
  - `const mediaScrubberMinEntries = 40;`
  - `class MediaScrubberIndex { entries; diverId; filter; sort; grouping; bool builtFor({required String? diverId, required MediaLibraryFilter filter, required SortState<MediaSortField> sort, required MediaLibraryGrouping grouping}); }`. `grouping` is the effective grouping (`mode.grouping.forSort(sort.field)`).
  - `final mediaScrubberIndexProvider = FutureProvider.autoDispose<MediaScrubberIndex>`. It watches `mediaLibraryNotifierProvider.select((s) => s.hasMore || s.entries.length >= mediaScrubberMinEntries ? s.revision : null)` and reads the diver, filter, sort and grouping. It runs `getScrubberIndex` through a keep-alive `mediaScrubberIndexRunnerProvider`. A null revision gives an empty index without a read.

- [ ] **Step 1: Write failing tests:**
  - Ten `run` calls while one is in flight start exactly two fetches, and all nine later callers get the second fetch's value.
  - A library under 40 rows with no more gives an empty index and no repository call.
  - A revision bump refetches.
  - `builtFor` is false after a sort change.
- [ ] **Step 2: Run** `flutter test test/features/media/presentation/media_scrubber_providers_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(media): scrubber index provider with coalesced reads`

### Task 5: One source for group header labels

**Files:**
- Create: `lib/features/media/presentation/helpers/media_group_labels.dart`
- Modify: `lib/features/media/presentation/widgets/media_library_grouped_list.dart` (move `_diveHeaderLabel` and `_named` there, unchanged in behaviour)
- Modify: `lib/features/media/presentation/widgets/media_library_groupers.dart` (export the group key rule as `MediaGroupKind? mediaGroupKindOf({String? diveId, String? siteId, String? equipmentId, String? diveCenterId})` and `String? mediaGroupIdOf(...)`, used by `_groupKeyOf`)
- Test: `test/features/media/presentation/helpers/media_group_labels_test.dart`

**Interfaces:**
- Produces:
  - `String mediaDiveGroupLabel({required int? diveNumber, required String? siteName, required DateTime? diveDateTime, required UnitFormatter units, required AppLocalizations l10n})`
  - `String mediaNamedGroupLabel(String? name, String Function(String) template, String fallback)`
  - `enum MediaGroupKind { dive, site, equipment, diveCenter }` (public, replacing `_GroupKind`)

- [ ] **Step 1: Write failing tests** for the four label cases:
  - `#412 · Blue Hole`
  - number only
  - date only, through `units.formatDate`
  - untitled, giving `l10n.media_library_untitledDiveHeader`
- [ ] **Step 2: Run** it. Expected: FAIL.
- [ ] **Step 3: Implement** by moving the code.
- [ ] **Step 4: Run** the new test plus `test/features/media/presentation/media_library_grouped_list_test.dart`, `media_library_grouped_list_sections_test.dart` and `media_library_groupers_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `refactor(media): share group header labels for the scrubber`

### Task 6: Labels, markers and details from the index

**Files:**
- Create: `lib/features/media/presentation/helpers/media_scrubber_labels.dart`
- Create: `lib/features/media/presentation/helpers/media_scrubber_details.dart`
- Test: `test/features/media/presentation/helpers/media_scrubber_labels_test.dart`, `test/features/media/presentation/helpers/media_scrubber_details_test.dart`

**Interfaces:**
- Consumes: `MediaScrubberEntry` (Task 2), `mediaDiveGroupLabel`, `mediaNamedGroupLabel` and `mediaGroupKindOf` (Task 5).
- Produces:
  - `enum MediaScrubberView { grid, byDive, timeline }` (from `MediaLibraryViewMode`; Map has none)
  - `String mediaScrubberValue(MediaScrubberEntry e, MediaScrubberView view, MediaSortField field, {required UnitFormatter units, required AppLocalizations l10n})`
  - `String? mediaScrubberDetail(...)`, with the same parameters
  - `List<ScrubberMarker> mediaScrubberMarkers(List<MediaScrubberEntry> entries, MediaScrubberView view, MediaSortField field, {required SortDirection direction, required UnitFormatter units, required AppLocalizations l10n})`
  - `List<int> mediaScrubberFavoriteSlots(List<MediaScrubberEntry> entries)`
  - `List<ScrubberSegment> mediaScrubberDiveRuns(List<MediaScrubberEntry> entries, Color color)`
  - `List<ScrubberDensityBin> mediaScrubberMonthBins(List<MediaScrubberEntry> entries)`

Values, per the spec's labels table:

| View | Sort | Value | Detail |
| --- | --- | --- | --- |
| Grid | date | `units.formatDate(takenAt)` | `mediaDiveGroupLabel` of its dive, null when it has none |
| Grid | name | `fileName ?? '--'` | null |
| Grid | size | `formatBytes(fileSize)`, or `'--'` | null |
| By dive | any | the group's header label: a dive's from `mediaDiveGroupLabel`; a site, gear item or dive center's from `mediaNamedGroupLabel` with the same l10n templates the grouped list uses; Unlinked from `l10n.media_library_unlinkedHeader` | `units.formatDate(diveDateTime)` for a dive group |
| Timeline | any | `units.formatDate` of the photo's day | null |

Markers use the bucket and run pattern of `dive_scrubber_labels.dart`, placed at a run's first slot when ascending and its last when descending:
- Grid date and Timeline: years, or months with the year on each year's first month when the span is one year or less, as `diveScrubberMarkers`' date case.
- Grid name: the first character, with ASCII letters folded to upper case and anything else bucketed as `#`.
- Grid size: steps in MB, picked by the range of known sizes: 1 MB up to 10 MB, 10 MB up to 100 MB, 100 MB up to 1000 MB, else 1000 MB. Labels are `formatBytes(bucket * step * 1048576)`; unknown sizes get no marker.
- By dive: one marker per group, at the group's first slot, labelled with its value.

- [ ] **Step 1: Write failing tests** for every row of the table and every marker rule. Include:
  - digits and symbols under `#`
  - a 2023-2026 span giving year markers, and a 6-month span giving month markers
  - unknown size
  - favourites
  - dive runs broken by a photo with no dive
  - month bins
  - Review Focus 2, `groupByDive` and `groupByTimeline` keep page order: for page-ordered `MediaLibraryEntry` lists from By dive and Timeline (Unlinked last), `[for (g in groupByDive(entries)) ...g.entries]` equals `entries`.
- [ ] **Step 2: Run** both test files. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** both. Expected: PASS.
- [ ] **Step 5: Commit** `feat(media): scrubber labels, markers and details for the library`

### Task 7: Knots from the justified layout

**Files:**
- Modify: `lib/features/media/presentation/widgets/justified_media_grid.dart` (add `int firstCellOf(int section)`: the section's first header cell, or its first tile when it has no header)
- Modify: `lib/features/media/presentation/widgets/justified_media_scroll_view.dart` (add `ScrollController? controller` and `ValueChanged<JustifiedMediaTable>? onTableChanged`, called after `_tableFor` builds a new table; pass `controller` to the `GridView`)
- Create: `lib/features/media/presentation/helpers/media_scrubber_knots.dart`
- Test: `test/features/media/presentation/helpers/media_scrubber_knots_test.dart`

**Interfaces:**
- Produces: `KnotSlotMapping mediaScrubberMapping(JustifiedMediaTable table, List<int> sectionSizes, {required double topPadding})`. Slot `i` is the `i`th tile across sections in order. A knot goes at each tile that starts a new row top. A section's first tile uses `rectOf(firstCellOf(section)).top`. Offsets have `topPadding` added. `lastSlot` is the sum of `sectionSizes` minus 1.

- [ ] **Step 1: Write failing tests.** Build tables with `JustifiedMediaTable.build`:
  - One section of 41 photos at known ratios: each knot offset equals that row's `rectOf(...).top + topPadding`, and every tile of a row maps to that row's knot or between it and the next.
  - Three sections with header extents `[30]`, `[30, 20]` and `[30]`: each group's first slot maps to its first header's top.
  - A section with fewer tiles than `sectionSizes` claims (a table not yet rebuilt) maps only the tiles it has.
- [ ] **Step 2: Run** it. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** it plus `test/features/media/presentation/justified_media_grid_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(media): exact scrubber positions from the justified layout`

### Task 8: `MediaLibraryScrubber` and wiring

**Files:**
- Create: `lib/features/media/presentation/widgets/media_library_scrubber.dart`
- Modify: `lib/features/media/presentation/widgets/media_library_grid.dart` and `media_library_grouped_list.dart` (wrap the scroll view)
- Modify: `lib/features/media/presentation/pages/media_library_view.dart` only if the view mode must be passed down
- Test: `test/features/media/presentation/widgets/media_library_scrubber_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 3, 4, 6 and 7.
- Produces:

```dart
MediaLibraryScrubber({
  required MediaScrubberView view,
  required List<MediaLibraryEntry> loadedEntries, // in grid order
  required List<int> sectionSizes,
  required double topPadding,
  required Widget Function(ScrollController? controller, ValueChanged<JustifiedMediaTable> onTable) builder,
})
```

The state:
- **Controller.** Where `PrimaryScrollController.shouldInherit(context, Axis.vertical)` holds and `PrimaryScrollController.maybeOf(context)` is non-null, it uses that controller and passes `null` to the builder, so the view stays primary and the iOS status-bar tap still works. Otherwise it owns a `ScrollController` and passes it.
- **Cache.** Like `DiveListScrubber._refreshCache`, it reads the index only when `builtFor` matches the current diver, filter, sort and effective grouping, and rebuilds the cache only when its inputs change. Slots are index entries. The loaded slot count is the length of the index prefix whose ids match `loadedEntries`.
- **Mapping.** It holds the latest table from `onTable` and builds `mediaScrubberMapping` when the table or `sectionSizes` change.
- **Land.** It mirrors `DiveListScrubber._land` with `MediaLibraryNotifier.loadThrough`, including the busy label `l10n.common_label_loading`. Showing a photo uses the mapping's offset: when the photo's rect is fully inside the viewport it stays put, otherwise it moves the minimal distance; after a load it jumps so the photo, or its group header for a group's first photo, is at the top. Only the latest drop lands.

- [ ] **Step 1: Write failing widget tests**, using the harness pattern of `test/features/media/presentation/media_library_grid_test.dart` with a seeded notifier and an overridden `mediaScrubberIndexProvider`:
  - Grid with 600 entries and 60 loaded: hovering the end edge shows `ListScrubber.thumbKey`. With 10 entries it does not.
  - A drag to the middle shows the dated value and the `#n Site` detail for that index entry.
  - A drop on a loaded photo off screen scrolls it fully into view. A drop past the loaded ones calls `loadThrough(id, targetIndex: slot)`, shows the loading label meanwhile, and then puts the photo at the top.
  - By dive: a drop on a group's first photo puts its header at the top. The value is the group's header text.
  - Timeline: the value is the day.
  - Selection mode: the scrubber still shows and a drop does not toggle selection.
  - Review Focus 3: after a sort change with the old index still served, no labels show until a matching index arrives.
  - Review Focus 5: under `TargetPlatform.iOS` inside a `Scaffold`, a status-bar tap scrolls the library to the top. Ctrl + scroll wheel still changes the row height on macOS.
  - Phone width (400 px) and desktop width (1100 px) both show the scrubber.
- [ ] **Step 2: Run** `flutter test test/features/media/presentation/widgets/media_library_scrubber_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the widget and wire it into both lists, with `sectionSizes: [entries.length]` and `topPadding: 4` for the grid, and the group sizes and `topPadding: 0` for the grouped list.
- [ ] **Step 4: Run** the new test plus `media_library_grid_test.dart`, `media_library_grouped_list_test.dart`, `media_thumbnail_wheel_zoom_test.dart`, `media_section_page_test.dart` and `media_library_selection_contract_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(media): Dives-style scrubber in the media library`

### Task 9: Finish

- [ ] `dart format .`, then `flutter analyze` with no issues.
- [ ] After screenshots: in `test/_pr_shots/shots_overrides.dart`, override `mediaScrubberIndexProvider` with an index built from the seeded entries, and drag the thumb a third of the way down. Run `flutter test test/_pr_shots/media_scrubber_shots_test.dart --update-goldens --dart-define=STAGE=after`. Check the images, copy them to the scratchpad and delete `test/_pr_shots/`.
