# Equipment Details Wide Layout Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give the gear item page a main column and a side rail on a wide page, usage figures in the header, and a Details card grouped into About, Specification and Purchase.

**Architecture:** Column membership and the width rule are pure functions beside the section ids. A stateful layout widget arranges the already-built sections as one column or two, keyed so a card keeps its state across the breakpoint. The header figures and the grouped Details columns are two new widgets; the page's part files only assemble them.

**Tech Stack:** Flutter, Riverpod, the project's `DetailRowGroup` / `DetailRow`, `Spacing` and `Radii` scales, gen-l10n ARB files (12 locales).

**Spec:** `docs/design/specs/2026-12-26-equipment-detail-wide-layout-design.md` (issue #6209)

## Global Constraints

- The page is wide when its content width is at least 760 px. The rail is 36% of the content width, held between 320 and 380 px. The gap between columns is `Spacing.s16`.
- Rail: serviceClocks, location, passport, manufacturer, firmware, transmitter, exposure, twinSet. Everything else is main.
- The rail opens only when a rail card that always draws is shown: serviceClocks, location, passport, firmware or exposure. manufacturer, twinSet and transmitter can draw nothing and never open it alone.
- Decisions use the item and the settings at build time, never loaded data.
- Header figures sit beside the name when the header card's inner width is at least 720 px, under it when narrower.
- Details columns by the card's inner width: 840 px or more allows three, 540 px or more allows two; the count is the smaller of that and the number of groups with rows.
- Colours, type, spacing and radii from the APIs in `docs/developer/ui-conventions.md`; no literals in new or moved code.
- No file over 800 lines; `equipment_detail_page_sections.dart` (735) must end smaller.
- New strings in all 12 ARB files, inserted beside a neighbouring key of the same group; run `flutter gen-l10n` after.
- Run only the test files written or changed, by path, each background run under `timeout 900`.
- No em-dashes anywhere; nothing names an AI tool.

## Review Focus

1. A window dragged across 760 px while a card's editor is open: the card keeps its state (Task 2 test "a card keeps its element across the breakpoint").
2. Long figure values at 320 px with text scale 2.0 (15,000 dives, "12 years, 11 months"): the header wraps and nothing overflows (Task 3 test "long values wrap on a narrow header").
3. Arabic or Hebrew: the rail is on the left (Task 2 test "the rail is on the trailing side in a right-to-left locale").
4. An item whose only shown rail cards can draw nothing: one column (Task 1 test, Task 2 test "no rail for self-hiding cards alone").
5. A hidden rail card brought in from the add strip during a sitting lands in the rail, not the main column (Task 2 test "a card brought in from the strip joins its own column").

## Deviations during the build

- Task 3 does not delete `equipment_dive_time_row.dart` or its test: the Details editor's read-only calculated rows use the row, and the spec leaves the card editors alone. `pumpGearPage` gained no count parameters; the figure tests override the count providers themselves.
- The figures may take 60% of the header beside the name, not a fixed share the spec named, so four ordinary figures fit on one line at 770 px of content.
- A rail also needs something in the main column: with every main card hidden the page stays one column.
- The Unit configurations card's title row overflowed in the narrower main column and now wraps (found by the rebreather page test).

---

### Task 1: Column membership and the width rule

**Files:**
- Create: `lib/core/constants/equipment_detail_section_columns.dart`
- Test: `test/core/constants/equipment_detail_section_columns_test.dart`

**Interfaces:**
- Produces:
  - `const double kEquipmentDetailRailMinContentWidth = 760;`
  - `enum EquipmentDetailColumn { main, rail }`
  - `extension EquipmentDetailSectionColumn on EquipmentDetailSectionId { EquipmentDetailColumn get column; bool get opensRail; }` (both exhaustive switches; `opensRail` is true for serviceClocks, location, passport, firmware, exposure)
  - `double? equipmentDetailRailWidth(double contentWidth)`: null below 760, else `contentWidth * 0.36` clamped to 320..380
  - `({List<EquipmentDetailSectionId> main, List<EquipmentDetailSectionId> rail}) splitEquipmentDetailSections(List<EquipmentDetailSectionId> shown)`: order kept inside each list; when no shown id has `opensRail`, `main` is `shown` unchanged and `rail` is empty

- [ ] **Step 1: Write the failing tests**
  - `rail membership is the eight compact cards`: the set of ids with `column == rail` equals the eight in Global Constraints.
  - `equipmentDetailRailWidth`: 759 gives null; 760 gives 320; 770 gives 320; 1000 gives 360; 1058 gives 380; 2000 gives 380.
  - `split keeps the saved order in each column`: `[location, details, exposure, notes]` gives main `[details, notes]`, rail `[location, exposure]`.
  - `self-hiding rail cards alone open no rail`: `[details, manufacturer, twinSet, transmitter]` gives main equal to the input and an empty rail.
- [ ] **Step 2: Run** `flutter test test/core/constants/equipment_detail_section_columns_test.dart`; expect a compile failure.
- [ ] **Step 3: Implement the file.**
- [ ] **Step 4: Run the test; expect PASS.**
- [ ] **Step 5: Commit** `feat(equipment): place each gear card in a main or rail column`

### Task 2: The two-column page

**Files:**
- Create: `lib/features/equipment/presentation/widgets/equipment_detail_columns.dart`
- Modify: `lib/features/equipment/presentation/pages/equipment_detail_page_body.dart` (`_body`), `equipment_detail_page.dart` (import)
- Test: `test/features/equipment/presentation/pages/equipment_detail_columns_test.dart`

**Interfaces:**
- Consumes: Task 1.
- Produces: `typedef EquipmentDetailSectionWidgets = ({EquipmentDetailSectionId id, List<Widget> widgets});` and `class EquipmentDetailColumns extends StatefulWidget { const EquipmentDetailColumns({super.key, required this.sections}); final List<EquipmentDetailSectionWidgets> sections; }`

Approach: `_body` builds every shown section's widgets in its ordinary build pass (so `ref.watch` never runs in a layout callback) and hands them to `EquipmentDetailColumns` under the header. The widget's state holds one `GlobalKey` per section id; each section is a `KeyedSubtree` around a start-aligned `Column` of its widgets. A `LayoutBuilder` reads the width: no rail width or an empty rail gives one `Column` in the given order; otherwise a top-aligned `Row` of `Expanded` main column, `SizedBox(width: Spacing.s16)`, and a `SizedBox(width: railWidth)` rail column. `Row` follows text direction, so the rail is trailing.

- [ ] **Step 1: Write the failing tests** with `pumpGearPage` (English, default regulator `apex`):
  - `one column below 760`: at `Size(791, 2400)` (content 759) Location's top is below Details' bottom and their lefts match.
  - `two columns from 760`: at `Size(792, 2400)` Location's left is greater than Details' right; the rail card is 320 wide; Details and the first rail card share a top.
  - `the saved order holds inside each column`: settings with exposure before location puts Exposure above Location in the rail.
  - `no rail for self-hiding cards alone`: settings hiding serviceClocks, location, passport, firmware and exposure, wide: `find.byType(Row)` rail absent, Details spans the content width.
  - `a card brought in from the strip joins its own column`: location hidden, wide, unlock, tap its strip chip: Location's left is greater than Details' right.
  - `a card keeps its element across the breakpoint`: capture `tester.element(find.byType(ExposureCard))`, resize from 792 to 600 wide, pump: the same element instance.
  - `the rail is on the trailing side in a right-to-left locale`: locale `ar`, wide: the Exposure card's right is less than the Details card's left.
- [ ] **Step 2: Run** the test file; expect failures.
- [ ] **Step 3: Implement the widget and switch `_body` to it.**
- [ ] **Step 4: Run** this file and `test/features/equipment/presentation/pages/equipment_detail_section_order_test.dart`; expect PASS.
- [ ] **Step 5: Commit** `feat(equipment): show the gear page in two columns on a wide page`

### Task 3: Header figures

**Files:**
- Create: `lib/features/equipment/presentation/widgets/equipment_header_figures.dart`
- Modify: `equipment_detail_page_sections.dart` (`_buildHeaderSection`; remove the Dives, Dive time, Trips and Owned for rows and `_buildCountLinkRow` from Details), `equipment_detail_page.dart` (imports), `test/features/equipment/presentation/pages/equipment_detail_page_unlock_harness.dart` (add `int diveCount = 0, int tripCount = 0` to `pumpGearPage`)
- Delete: `lib/features/equipment/presentation/widgets/equipment_dive_time_row.dart`, `test/features/equipment/presentation/widgets/equipment_dive_time_row_test.dart`
- Test: `test/features/equipment/presentation/widgets/equipment_header_figures_test.dart`; update `equipment_detail_count_rows_test.dart` and any other page test that reads those four rows in Details

**Interfaces:**
- Produces: `class EquipmentHeaderFigures extends ConsumerWidget { const EquipmentHeaderFigures({super.key, required this.equipment, this.padding = EdgeInsets.zero}); }`. It draws `SizedBox.shrink()` when it has no tile (so `padding` leaves no gap), else a `Wrap` of tiles with `Spacing.s16` run and item spacing.

Tile rules (spec table): Dives and Trips unless `equipment.isFillCard`, "..." while loading, absent on error, tappable above zero (`openDiveList(context, ref, DiveFilterState.itemUse(id))`, `openTripList(context, ref, TripFilterState(equipmentId: id))`); Trips keeps `skipLoadingOnReload: true`. Dive time unless a fill card and only above zero seconds, formatted as the removed row did. Owned for when `!equipment.isRental && equipment.ownershipDuration != null`, with `equipmentOwnedForText`.

A tile is the value (`titleMedium`) over the label (`labelMedium`, `onSurfaceVariant`); labels are the existing `equipment_detail_divesLabel`, `_diveTimeLabel`, `_tripsLabel`, `_ownedForLabel`. Counts show as a locale-grouped number. A tappable tile is an `InkWell` with `Radii.r8`, a 48 px minimum height, the value in `primary` with an 18 px chevron, wrapped in `Semantics(button: true, label: <existing semantic label>, value: <existing singular or plural count text>)`. Keys: `ValueKey('equipment-figure-dives')`, `-diveTime`, `-trips`, `-ownedFor`.

Header: `_buildHeaderSection` wraps the card body in a `LayoutBuilder`; at 720 px or more the figures follow the name block in the top `Row` (after an `Spacing.s24` gap), else they sit under it with `padding: EdgeInsets.only(top: Spacing.s16)`. They are wrapped in `_calculated`, and are not built while `_creating`. The service banner stays last.

- [ ] **Step 1: Write the failing widget tests:** each tile's show and hide rule; `1,234` grouping for 1234 dives; a zero count is shown and not tappable; a tap above zero opens the list (assert through the existing navigation seam the count rows test uses); a fill card that is not owned draws nothing; `long values wrap on a narrow header` (320 px wide, text scale 2.0, 15000 dives, a 12 year 11 month ownership: `tester.takeException()` is null).
- [ ] **Step 2: Run; expect failures.**
- [ ] **Step 3: Implement the widget; wire the header; remove the four rows and the row widget.**
- [ ] **Step 4: Update the page tests that read those rows so they find the tiles; run each changed file; expect PASS.**
- [ ] **Step 5: Commit** `feat(equipment): show dives, dive time, trips and owned for in the gear header`

### Task 4: Details in named groups

**Files:**
- Create: `lib/features/equipment/presentation/widgets/detail_group_columns.dart`, `lib/features/equipment/presentation/pages/equipment_detail_page_details.dart` (a new `part`, taking `_buildDetailsSection` out of the sections file)
- Modify: `equipment_detail_page.dart` (`part` line), `equipment_detail_page_sections.dart`, the 12 `lib/l10n/arb/app_*.arb`
- Test: `test/features/equipment/presentation/widgets/detail_group_columns_test.dart`; update `equipment_detail_label_column_test.dart`

**Interfaces:**
- Produces: `class DetailGroup { const DetailGroup({required this.title, required this.rows}); final String title; final List<Widget> rows; }` and `class DetailGroupColumns extends StatelessWidget { const DetailGroupColumns({super.key, required this.groups}); final List<DetailGroup> groups; }` (callers pass only groups with rows).
- New strings: `equipment_detail_groupAbout` "About", `equipment_detail_groupSpecification` "Specification", `equipment_detail_groupPurchase` "Purchase", beside `equipment_detail_detailsTitle`. Purchase reuses each locale's `enum_fieldCategory_purchase` wording.

`DetailGroupColumns`: a `LayoutBuilder` picks `columns = min(byWidth, groups.length)`. One column: a single `DetailRowGroup` around every group. More: a top-aligned `Row` of `Expanded` columns with `Spacing.s24` between, each its own `DetailRowGroup`; group `i` goes to column `i % columns` (three groups in two columns gives About and Purchase, then Specification). A heading (`titleSmall`, `onSurfaceVariant`, `Spacing.s12` above every group but a column's first) is drawn only when `groups.length >= 2`.

`_buildDetailsSection`: card, title row, divider, then `FirstStagesBuilder` around the whole body so the Specification group knows its first-stage block before deciding it has rows. Row order inside each group is today's: About (status, borrowed from, ownership end, installed in, shared with, brand, model, serial), Specification (curated specs, first-stage block, colour, figure position, custom fields), Purchase (date, price, purchase record rows; owned gear only). `EquipmentSharingRow` can draw nothing, which is fine inside About since Status always draws.

- [ ] **Step 1: Write the failing widget tests** for `DetailGroupColumns` with plain `DetailRow.text` rows: three groups at 900 px sit in three columns in order; at 600 px About and Purchase share the first column and Specification the second; at 400 px all stack in order; two groups at 900 px each take half; one group shows no heading and spans the width; labels in one column share a value x position; stacked, labels across groups share it.
- [ ] **Step 2: Run; expect failures.**
- [ ] **Step 3: Add the strings to all 12 ARB files and run `flutter gen-l10n`.**
- [ ] **Step 4: Implement the widget and the new part file.**
- [ ] **Step 5: Run** the new test, `equipment_detail_label_column_test.dart`, `equipment_detail_first_stage_test.dart`, `equipment_detail_not_owned_test.dart` and the l10n guard files that scan new strings (`test/l10n/`, by file); fix what the regrouping moved; expect PASS.
- [ ] **Step 6: Commit** `feat(equipment): group the gear Details card into About, Specification and Purchase`

### Task 5: The settings caption

**Files:**
- Modify: `lib/features/settings/presentation/pages/equipment_detail_sections_page.dart`, the 12 ARB files
- Test: the page's existing test file (find it under `test/features/settings/`), one added case

New string `settings_equipmentDetailSections_wideHint`: "On a wide page the compact cards, such as Location and Service clocks, sit in a side column. This order applies within each column." Shown under the page's existing intro line in `bodySmall`, `onSurfaceVariant`.

- [ ] **Step 1: Write the failing test** (the caption's text is found on the page).
- [ ] **Step 2: Add the string to all 12 ARB files, run `flutter gen-l10n`, add the caption.**
- [ ] **Step 3: Run the test file; expect PASS.**
- [ ] **Step 4: Commit** `feat(settings): explain the gear card order on a wide page`

### Task 6: Checks and screenshots

- [ ] **Step 1:** `dart format .` and `flutter analyze`; both clean.
- [ ] **Step 2:** Re-run every test file created or changed, by path.
- [ ] **Step 3:** Search `docs/` for text describing the gear page's Details rows and update it if it names the moved rows.
- [ ] **Step 4:** Render the after screenshots with the uncommitted `test/_pr_shots` test (`--dart-define=STAGE=after`), look at each at every width, fix what looks wrong, then delete `test/_pr_shots`.
- [ ] **Step 5:** Commit any fixes, push, open the PR with `Closes #6209`.
