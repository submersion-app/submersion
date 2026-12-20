# Species Browse Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the Species list a dense photo grid with labelled controls, and shorten the species page, without changing what the section does.

**Architecture:** Restyle the existing widgets in place: `SpeciesCard` becomes a compact tile, `SpeciesCategoryChips` gains counts and replaces the category shelves, `SpeciesBrowseControls` becomes two labelled menus and a switch, and the species page's blocks shrink. No new screens, providers, tables or settings; one grouping value (`category`) is removed.

**Tech Stack:** Flutter, Riverpod, go_router, gen-l10n ARB files (12 locales).

**Spec:** `docs/design/specs/2026-12-18-species-browse-redesign-design.md`

## Global Constraints

- Colours, type, spacing and radii come from `Theme.of(context)`, `Spacing` and `Radii` (`lib/core/theme/spacing.dart`); no literals in new or changed code. An off-scale value is a named private constant with a doc comment.
- Every new string goes in all 12 ARB files (`ar de en es fr he hu it ja nl pt zh`), inserted beside a neighbouring key of the same group, then `flutter gen-l10n`.
- No file passes 800 lines.
- Kept keys: `species_sort_menu`, `species_group_by_menu`, `species_view_toggle`, `species_more_menu`, `manage_catalog`, `species_no_photo_chip`, `species_review_banner`, `species_practice`, `species_map`. `species_category_filter` goes with its chip.
- Tests run by file path only, never a folder. Each task ends with `dart format` on the files it touched and a commit.
- Tile width cap is 128; the list pane is 440 by default, 280 at least, 700 at most.

## Review Focus

1. A life list of one or two species: the chip row shows All and one category, the grid one row, nothing overflows (Task 3 test).
2. Text at 200% on a 320-wide phone: tile names, chips and the two menus neither overflow nor clip (Task 1 and Task 4 tests).
3. Without photo on with a category whose species all have photos: the chip stays drawn so it can be turned off, and the list says nothing matches (Task 3 test).
4. A device whose stored grouping is `category`: it reads as none, with no crash and no shelves (Task 4 test).
5. A species with no sightings or an empty description: the facts row, the description fold and the sightings fold draw nothing extra and no More button (Task 6 tests).

---

### Task 1: The compact tile

**Files:**
- Modify: `lib/features/marine_life/presentation/widgets/species_card.dart`
- Delete: `lib/features/marine_life/presentation/widgets/species_plate_text.dart`
- Modify: `lib/features/marine_life/presentation/widgets/species_grouped_view.dart` (grid extent, `kSpeciesCardMaxWidth`)
- Modify: `lib/features/marine_life/presentation/widgets/life_list_summary_pane.dart` (grid extent)
- Modify: `lib/features/marine_life/presentation/widgets/species_picture_view.dart` (the comment and default target size follow the cap)
- Test: `test/features/marine_life/presentation/widgets/species_card_test.dart`, `species_grouped_view_test.dart`, `life_list_summary_pane_test.dart`

**Interfaces:**
- Produces: `SpeciesCard({entry, picture, rarity, firstSeenHere, selected, onTap})` unchanged; `static double SpeciesCard.heightFor(BuildContext context, double width)` (the picture's side, a gap, and two name lines at the current text scale); `const kSpeciesCardMaxWidth = 128.0`. Removed: `kSpeciesPlateAspect`, `kSpeciesPlateScrimAlpha`, `speciesCardHeight`, `speciesPlateScrim`, `SpeciesPlateText`.

- [ ] **Step 1: Rewrite `species_card_test.dart` for the tile.** Tests, each pumping one `SpeciesCard` in a 114-wide box:
  - `the name sits under a square picture`: the picture's rect is 114 by 114 and the name's top is at or below its bottom.
  - `a long name takes two lines and no more`: name `'Yellowhead Jawfish of the Outer Reef Wall'`, the `Text` has `maxLines == 2` and its height equals two lines.
  - `every tile is the same height whatever the name`: a one-word and a long name give tiles of equal height, equal to `SpeciesCard.heightFor`.
  - `shows New, and no other rarity badge`: `rarity: newSpecies` finds `'New'`; `seenOnce`, `notSeenLately`, `mastered` find no badge text.
  - `First seen here wins over New`: `firstSeenHere: true, rarity: newSpecies` finds `'First seen here'` and not `'New'`.
  - `no scientific name or dive count on the tile`.
  - `selected draws the ring on the picture`: key `species_plate_selected` present, and its rect equals the picture's.
  - `one button to a screen reader`: semantics label contains the name, `'12 dives'` and the badge; `isButton`; `isSelected` when selected.
  - `text at 200% does not overflow at 90 wide`.
- [ ] **Step 2: Run `flutter test test/features/marine_life/presentation/widgets/species_card_test.dart`; expect compile failures on `heightFor`.**
- [ ] **Step 3: Implement the tile.** Column of `AspectRatio(1)` picture stack (picture, badge, ring, as today, clipped to `Radii.r8`), a `Spacing.s4` gap, and the name in `textTheme.bodySmall`, `maxLines: 2`, ellipsis, inside a box of the two-line height. `heightFor` measures two lines with a `TextPainter` using the same style, text scaler and text height behaviour. The ink covers the whole tile. Delete `species_plate_text.dart`.
- [ ] **Step 4: Point the grids at it.** `kSpeciesCardMaxWidth = 128`; `_entries` uses `mainAxisExtent: SpeciesCard.heightFor(context, cell)`; the shelf (removed in Task 4) uses `SpeciesCard.heightFor(context, kSpeciesShelfCardWidth)` meanwhile; the summary pane's grid becomes a `SliverLayoutBuilder` with the same column rule and extent.
- [ ] **Step 5: Update `species_grouped_view_test.dart` and `life_list_summary_pane_test.dart`** where they assert the old aspect or 200 cap: `columns at 320, 390, 440 and 700 wide are 3, 3, 4 and 5` (content width is the given width less 32), and `two columns at the 280 pane minimum`.
- [ ] **Step 6: Run the three test files; expect pass. Format. Commit** `feat(marine-life): compact species tile with the name under a square picture`.

### Task 2: Strings

**Files:**
- Modify: `lib/l10n/arb/app_*.arb` (12 files), regenerated `lib/l10n/arb/app_localizations*.dart`
- Test: `test/l10n/species_page_strings_test.dart`

**Interfaces:**
- Produces: `marineLife_speciesPage_sortLabel(String value)` "Sort: {value}"; `marineLife_speciesPage_groupLabel(String value)` "Group: {value}"; `marineLife_speciesPage_groupBy_noneShort` "None"; `marineLife_speciesPage_lifeListLine(int count, String species, String year)` "{species} · {count} new in {year}"; `common_action_less` "Less". Removed in every locale: `marineLife_speciesPage_seeAll`, `marineLife_speciesPage_groupBy_category`, `marineLife_speciesPage_sightingsCount` if nothing else reads it.

- [ ] **Step 1: Add to `species_page_strings_test.dart`:** English `sortLabel('Most dives') == 'Sort: Most dives'`, `groupLabel('None') == 'Group: None'`, `lifeListLine` rendered with count 12, species `'300 species'`, year `'2026'` equals `'300 species · 12 new in 2026'` (rendered text, since generated argument order follows the placeholder map); German `sortLabel` is not the English.
- [ ] **Step 2: Run it; expect failure.**
- [ ] **Step 3: Add the keys with `@` metadata to `app_en.arb` after `marineLife_speciesPage_groupBy_site`, and translated to the other 11 locales at the same anchor; `common_action_less` after `common_action_more`. Run `flutter gen-l10n`.**
- [ ] **Step 4: Run the test; expect pass. Commit** `feat(marine-life): strings for the Species list controls`. (Key removals happen in Task 4, once nothing reads them.)

### Task 3: Category chips with counts

**Files:**
- Modify: `lib/features/marine_life/domain/seen_species_filter.dart`
- Modify: `lib/features/marine_life/presentation/widgets/species_category_chips.dart`
- Test: `test/features/marine_life/domain/seen_species_filter_test.dart`, `test/features/marine_life/presentation/widgets/species_category_chips_test.dart`

**Interfaces:**
- Produces:
  ```dart
  class SpeciesChipCounts {
    const SpeciesChipCounts({required this.all, required this.byCategory, required this.withoutPhoto});
    final int all;                              // what All would show
    final Map<SpeciesCategory, int> byCategory; // what each category chip would show; absent = 0
    final int withoutPhoto;                     // what Without photo would show
  }
  SpeciesChipCounts countSpeciesChips(
    List<SeenSpecies> entries, {
    required SpeciesCategory? category,
    required bool noPhotoOnly,
    required bool Function(SeenSpecies) hasPicture,
  });
  ```
  `all` and `byCategory` apply `noPhotoOnly` and ignore `category`; `withoutPhoto` applies `category` and ignores `noPhotoOnly`.
- Produces: `SpeciesCategoryChips({selected, onSelected, Map<SpeciesCategory,int>? counts, int? allCount, Widget? trailing})`. With `counts`, each label is `'<name> <count>'`, All is `'All <allCount>'`, and a category absent from `counts` or at zero is not drawn unless it is `selected`. Without `counts` it draws as today (the catalog manager).

- [ ] **Step 1: Domain tests** for `countSpeciesChips` with 3 fish (one without a picture), 1 shark with, 1 ray without:
  - nothing on: `all 5`, `fish 3, shark 1, ray 1`, `withoutPhoto 2`.
  - `noPhotoOnly`: `all 2`, `fish 1, ray 1`, no shark entry, `withoutPhoto 2`.
  - `category: fish`: `all 5`, counts unchanged, `withoutPhoto 1`.
  - `category: shark, noPhotoOnly`: `withoutPhoto 0`, `all 2`.
  - empty list: all zeros.
- [ ] **Step 2: Widget tests:** `counts on the labels`; `a category with none is not drawn`; `the selected category stays drawn at zero`; `tapping the selected chip clears to All`; `the trailing chip is last`; `without counts every category is drawn` (the manager's look); `one species: All 1 and one category, no overflow at 320`.
- [ ] **Step 3: Run both files; expect failure. Implement. Run; expect pass. Format. Commit** `feat(marine-life): category chips that carry their counts`.

### Task 4: The list: pinned chips, labelled menus, no shelves

**Files:**
- Modify: `lib/features/marine_life/domain/species_grouping.dart` (drop `SpeciesGroupBy.category`)
- Modify: `lib/features/marine_life/presentation/providers/species_browse_prefs_providers.dart` (fallback `none`)
- Modify: `lib/features/marine_life/presentation/widgets/species_browse_controls.dart`, `species_grouped_view.dart`, `species_master_pane.dart`
- Modify: `lib/l10n/arb/app_*.arb` (remove the keys Task 2 lists)
- Test: `test/features/marine_life/domain/species_grouping_test.dart`, `test/features/marine_life/presentation/providers/species_browse_prefs_providers_test.dart`, `test/features/marine_life/presentation/widgets/species_browse_controls_test.dart`, `species_grouped_view_test.dart`, `test/features/marine_life/presentation/pages/species_page_test.dart`, `species_page_split_test.dart`

**Interfaces:**
- Consumes: `countSpeciesChips`, `SpeciesCategoryChips` (Task 3), the strings (Task 2).
- Produces: `enum SpeciesGroupBy { none, firstSeen, trip, site }`; `SpeciesBrowseState({category, sort, noPhotoOnly})` with `copyWith({sort, noPhotoOnly})` and `withCategory(SpeciesCategory?)`, no `seeAll`; `SpeciesBrowseControls({groupBy, grid, sort, onGroupBy, onGrid, onSort})`; `SpeciesGroupedView` without `onSeeAllCategory`; `SpeciesMasterPane` with the same constructor.

- [ ] **Step 1: Tests first.**
  - prefs: `a stored 'category' reads as none`; `an unknown value reads as none`; `nothing stored reads as none`.
  - grouping: drop the category cases; the rest unchanged.
  - controls: `the sort menu reads 'Sort: Most dives'`; `the group menu reads 'Group: None'` and lists None, Year first seen, Trip, Site; `picking a sort calls onSort`; `no count line and no no-photo chip`; `at 320 wide and 200% text nothing overflows and both labels ellipsize`; the switch keeps its tooltip.
  - grouped view: `no shelf and no See all`; a trip grouping still pins its headers.
  - page: `the chips stay put while the list scrolls` (chip row's top is unchanged after a 600 drag); `a category chip narrows the grid`; `Without photo carries its count and combines with a category`; `Without photo stays drawn with a category that has none, and the list says nothing matches`; `counts follow the search` (with the id-set override keeping two species, All reads 2).
- [ ] **Step 2: Run the six files; expect failures.**
- [ ] **Step 3: Implement.**
  - Controls: one `Row` of two `Flexible` popup menus (label in `labelLarge`, ellipsis, a drop-down arrow) and the switch.
  - Master pane: a `Column` of the chip row (when `entries` is not empty) and `Expanded` list. The chip row gets `counts` from `countSpeciesChips(entries, ...)` and, as `trailing`, a `FilterChip` keyed `species_no_photo_chip` labelled with `marineLife_speciesPage_withoutPhoto(count)`, drawn while pictures are known and (`count > 0` or the filter is on). The scrolling header is the life list row (Task 5 replaces it) then the controls.
  - Grouped view: remove `_shelf`, `kSpeciesShelfCardWidth` and the category branch.
  - Remove the now-unread ARB keys from all 12 files and regenerate.
- [ ] **Step 4: Run the six files; expect pass. `flutter analyze` on `lib/features/marine_life` and its tests; expect no issues. Format. Commit** `feat(marine-life): pinned category chips and labelled menus on the Species list`.

### Task 5: Life list line, named menu, slim banner

**Files:**
- Create: `lib/features/marine_life/presentation/widgets/life_list_line.dart`
- Modify: `species_master_pane.dart`, `lib/features/marine_life/presentation/pages/species_page.dart`, `lib/features/species_id/presentation/widgets/species_review_banner.dart`
- Test: create `test/features/marine_life/presentation/widgets/life_list_line_test.dart`; modify `species_page_test.dart`, `species_page_split_test.dart`, and the review banner's test if one asserts its height

**Interfaces:**
- Produces: `class LifeListLine extends StatelessWidget { const LifeListLine({required LifeListSummary summary, required int year, VoidCallback? onTap}); }` drawing `lifeListLine(...)` and a chevron, key `species_life_list_line`; `Future<void> showLifeListSheet(BuildContext context, {required ValueChanged<String> onOpen})` showing `LifeListSummaryPane` in a modal sheet 85% of the screen tall, closing before it calls `onOpen`.

- [ ] **Step 1: Tests.**
  - line: `reads '60 species · 8 new in 2026'`; `one line, ellipsized at 320 and 200% text`.
  - page, phone: `the header tiles are gone from the list`; `tapping the line opens the life list sheet` (finds `LifeListSummaryPane`); `opening a species from the sheet closes it and opens the species`.
  - page, split: `the Life list row shows the same text and returns to the summary`.
  - page: `one menu holds Practice naming species, Species map and Manage catalog, each with an icon`; `Practice opens /species/practice`; `Species map opens /species/map`; no `species_practice` or `species_map` icon button remains in the app bar outside the menu.
  - banner: `the review banner is a dense single line` (height at most 48 at text scale 1).
- [ ] **Step 2: Run; expect failures. Implement.** The menu items are `PopupMenuItem`s whose child is a `ListTile` with `leading` icon and `contentPadding: EdgeInsets.zero`, keyed `species_practice`, `species_map`, `manage_catalog`. In the split pane, `MasterDetailSummaryLink` wraps the same `LifeListLine` text.
- [ ] **Step 3: Run the touched test files; expect pass. Format. Commit** `feat(marine-life): one-line life list total and a named Species menu`.

### Task 6: The species page, tightened

**Files:**
- Modify: `lib/features/marine_life/presentation/pages/species_detail_page_layout.dart`, `species_detail_page.dart` (description fold)
- Create: `lib/features/marine_life/presentation/widgets/species_description_fold.dart`
- Modify: `lib/features/marine_life/presentation/widgets/species_facts_row.dart`, `species_crop_strip.dart`, `species_cover_sheet.dart`, `species_where_seen_section.dart`, `species_depth_season_section.dart`, `species_sightings_section.dart`, `species_sightings_timeline.dart`, `lib/features/media/presentation/widgets/species_photos_section.dart` (title style and leading gap only)
- Test: `species_detail_page_layout_test.dart`, `species_facts_row_test.dart`, `species_crop_strip_test.dart`, `species_where_seen_section_test.dart`, `species_depth_season_section_test.dart`, `species_sightings_section_test.dart`; create `species_description_fold_test.dart`

**Interfaces:**
- Produces: `class SpeciesDescriptionFold extends StatefulWidget { const SpeciesDescriptionFold({required String text, required Widget child}); }` (folds `child` to three lines of `bodyMedium` when `text` laid out at the available width exceeds three lines; a More or Less button keyed `species_description_toggle` only then); `kSpeciesStripTile = 64.0`; `SpeciesWhereSeenSection.mapHeight = 120`; `SpeciesSightingsSection.collapsedCount = 3`; `_heroMaxHeight = 320`.

- [ ] **Step 1: Tests.**
  - layout: `the cover is no taller than 320 at 1280 wide`; `the cover keeps 16:10 at 390 wide`; `blocks are one spacing step apart` (the gap between the where-seen block's top and the previous block's bottom equals `Spacing.s16` in one column).
  - facts: `four cells share one row at 358 wide`; `a long date scales down and does not wrap or overflow at 200% text`; `no sightings: the text only, no row`; the rarity chip sits under the row.
  - strip: tiles are 64 square; the cover sheet's tiles stay 96.
  - description fold: `a short text has no button`; `a long text folds and More shows it all`; `Less folds it again`; `an empty text draws nothing`.
  - where seen: the map is 120 tall; the title uses the small title style.
  - depth and season: the chart row is 120 tall.
  - sightings: `three rows, then 'Show all (24)'`; `three or fewer: no button`.
- [ ] **Step 2: Run; expect failures. Implement,** moving each section's own leading gap out to the layout, which puts `Spacing.s16` between blocks in both columns. The facts row is a `Row` of four `Expanded` cells (label `labelSmall`, one line; value `titleSmall` in a `FittedBox(fit: BoxFit.scaleDown)`), with the rarity chip in a line under it. The cover sheet takes its own 96 constant.
- [ ] **Step 3: Run the touched test files plus `species_detail_page_embedded_test.dart`, `species_detail_page_unlock_test.dart` and `species_cover_sheet_test.dart`; expect pass. Format. Commit** `feat(marine-life): a shorter species page`.

### Task 7: Checks and screenshots

- [ ] **Step 1:** `dart format .`; `flutter analyze` (whole repo); expect no issues.
- [ ] **Step 2:** Run every test file changed or created in Tasks 1 to 6, by path, in one command; expect pass.
- [ ] **Step 3:** Render the after screenshots with the scratchpad harness (`STAGE=after`), look at each at phone and desktop width, and fix anything that overflows or reads badly.
- [ ] **Step 4:** Delete `test/_pr_shots/`. Commit anything Step 3 changed as `fix(marine-life): ...`.
