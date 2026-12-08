# Species Section Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restyle the Species page's tiles as field guide plates and give the section a split view on wide windows, with a life list summary when nothing is selected.

**Architecture:** `SpeciesCard` becomes the plate (a 4:5 photo with text over a fade) and stays the only tile. At the master-detail breakpoint `SpeciesPage` hosts the shared `MasterDetailScaffold` under its existing app bar; `SpeciesDetailPage` gains an `embedded` form built with `RecordEditHost.editPane`, and a new summary pane fills the right side while nothing is selected.

**Tech Stack:** Flutter, Riverpod, go_router, the app's `MasterDetailScaffold` and record-editing host, fl_chart (already used by the header).

**Spec:** `docs/design/specs/2026-12-08-species-section-redesign-design.md` (issue #5531)

## Global Constraints

- No colour literals, no bare spacing or radius numbers in new or changed widgets: `colorScheme` roles, `blackOrWhiteOn` / `foregroundOn`, `textTheme`, `Spacing`, `Radii` (`docs/developer/ui-conventions.md`).
- Text on the plate reaches 4.5:1 over any photo and every category tile colour, light and dark.
- Every new string goes through l10n (all locales the repo's l10n procedure requires).
- No change to `MasterDetailScaffold`, no schema, sync or settings change, no new dependency.
- `/species/<id>` stays a full page at every width.
- Files under 800 lines; no emojis; no em-dashes; nothing naming an AI tool.
- Run only the test files this plan names, by path. Before each commit: `dart format .` and `flutter analyze`.
- Commits: `feat(marine-life): ...`, one per task.

## Review Focus

1. A plate at text scale 2.0 in a 120 point column: no overflow, name and dive count still shown, text clear of the badge (Task 1).
2. A species with no picture and a 60 character name: category tile, readable name, no exception (Task 1).
3. Clicking another plate while the shown species has unsaved edits: the leave prompt appears and Cancel keeps the selection (Task 3, Task 5).
4. Deleting the species shown in the pane: selection clears to the summary, no pop of the Species section itself (Task 3, Task 5).
5. A window dragged across 800 points with a species selected: no exception, phone layout below, split above (Task 5).

---

## File Structure

- Modify `lib/features/marine_life/presentation/widgets/species_card.dart`: the plate.
- Create `lib/features/marine_life/presentation/widgets/species_plate_text.dart`: the text block that drops lines to fit.
- Modify `lib/features/marine_life/presentation/widgets/species_grouped_view.dart`: selection, optional header, plate sizing.
- Modify `lib/features/marine_life/presentation/widgets/seen_species_tile.dart`: larger square thumbnail, `selected`.
- Modify `lib/features/marine_life/presentation/pages/species_detail_page.dart`, `species_detail_page_layout.dart`, `species_detail_page_editing.dart`: `embedded`.
- Create `lib/features/marine_life/domain/newest_species.dart`: newest additions.
- Create `lib/features/marine_life/presentation/widgets/life_list_summary_pane.dart`: the summary pane.
- Modify `lib/features/marine_life/presentation/widgets/life_list_header.dart`: optional taller tiles.
- Create `lib/features/marine_life/presentation/widgets/species_master_pane.dart`: the list body shared by phone and split view (moved out of `species_page.dart`).
- Modify `lib/features/marine_life/presentation/pages/species_page.dart`: breakpoint switch and scaffold wiring.
- Modify `lib/l10n/arb/*`: two strings.

---

### Task 1: The plate

**Files:**
- Modify: `lib/features/marine_life/presentation/widgets/species_card.dart`
- Create: `lib/features/marine_life/presentation/widgets/species_plate_text.dart`
- Test: `test/features/marine_life/presentation/widgets/species_card_test.dart`

**Interfaces:**
- Produces:
  - `const kSpeciesPlateAspect = 4 / 5;`
  - `double speciesCardHeight(double width) => width / kSpeciesPlateAspect;` (the `TextScaler` and `withMarker` parameters go; callers updated in Task 2)
  - `SpeciesCard({required SeenSpecies entry, required SpeciesPicture picture, SpeciesRarity? rarity, bool firstSeenHere = false, bool selected = false, VoidCallback? onTap})`
  - `SpeciesPlateText({required String name, String? scientificName, required String divesLabel, String? markerLabel, required Color color})`: lays out inside its given height and drops, in order, the scientific name, the name's second line, then the marker.

- [ ] **Step 1: Rewrite the tests in `species_card_test.dart`** (keep the file's `pumpPictures` / `seenEntry` helpers):

```dart
testWidgets('plate shows name, scientific name, dives and badge', ...);
// SizedBox(width: 200, height: 250); entry with scientificName 'Epinephelus sp.'
// expect find.text('Grouper'), 'Epinephelus sp.', '4 dives', 'New'; tap calls onTap.

testWidgets('the scientific name is italic and absent when the species has none', ...);

testWidgets('text sits over the picture, not below it', ...);
// tester.getRect(find.text('Grouper')) is inside tester.getRect(find.byType(SpeciesPictureView)).

testWidgets('no picture shows the category tile with the name', ...);
// find.byKey(ValueKey('species_category_tile')) and the name.

testWidgets('a narrow plate at text scale 2 keeps name, dives and badge', ...);
// width 120, height 150, MediaQuery textScaler: TextScaler.linear(2), 60 char name,
// firstSeenHere: true, rarity set. expect takeException isNull; name and dives found;
// scientific name findsNothing; badge rect does not overlap the name rect.

testWidgets('first seen here shows its marker when it fits', ...);

testWidgets('selected is announced and drawn', ...);
// tester.getSemantics(find.byType(SpeciesCard)) has SemanticsFlag.isSelected.

testWidgets('name contrast is at least 4.5 on every category tile, light and dark', ...);
// for each SpeciesCategory and Brightness: contrast of the text colour against the
// tile colour composited under the fade's colour at the text's top edge.
```

- [ ] **Step 2: Run** `flutter test test/features/marine_life/presentation/widgets/species_card_test.dart`. Expected: FAIL (no `selected`, text below the picture).

- [ ] **Step 3: Implement.** `SpeciesCard` is a `ClipRRect` (`Radii.r12`) over a `Stack`: `SpeciesPictureView` filling; a bottom-anchored fade (`LinearGradient` from transparent to `colorScheme.scrim`, the stops a private named constant chosen so the name's top edge has enough scrim behind it for 4.5:1); `SpeciesPlateText` in the fade with `blackOrWhiteOn(scheme.scrim)` as its colour; the badge at top start; `Material` + `InkWell` over all; `Semantics(selected:, button: true)`. Selected draws a `colorScheme.primary` ring inside the clip. `SpeciesPlateText` uses a `LayoutBuilder` and `TextPainter` measurement (or `Flexible` children) to drop lines in the fixed order; the fade's height follows the text block's height.

- [ ] **Step 4: Run the test file.** Expected: PASS.

- [ ] **Step 5: Commit** `feat(marine-life): draw species tiles as field guide plates`.

### Task 2: Grid, shelves and list rows

**Files:**
- Modify: `lib/features/marine_life/presentation/widgets/species_grouped_view.dart`
- Modify: `lib/features/marine_life/presentation/widgets/seen_species_tile.dart`
- Test: `test/features/marine_life/presentation/widgets/species_grouped_view_test.dart`, `test/features/marine_life/presentation/widgets/seen_species_tile_test.dart`

**Interfaces:**
- Consumes: Task 1's `SpeciesCard(selected:)`, `speciesCardHeight(width)`.
- Produces:
  - `SpeciesGroupedView({..., String? selectedId})`: the plate or row whose species id equals it is `selected`.
  - `SeenSpeciesTile({..., bool selected = false})`; its leading is a `kSeenSpeciesThumbSize = 56.0` square with `Radii.r8` corners (photo, crop or category tile).

- [ ] **Step 1: Tests.** In `species_grouped_view_test.dart`: `'grid cells are 4:5'` (cell height == width / 0.8 at widths 360 and 440); `'the selected plate is marked'` (grid) and `'the selected row is marked'` (list, `ListTile.selected`); `'shelf cards are plates'`. In `seen_species_tile_test.dart`: `'the thumbnail is a 56 point rounded square'`; `'selected sets ListTile.selected'`.
- [ ] **Step 2: Run both files.** Expected: FAIL.
- [ ] **Step 3: Implement.** `mainAxisExtent: speciesCardHeight(cell)`; shelf height from `speciesCardHeight(kSpeciesShelfCardWidth)`; pass `selected`. In the tile replace `ClipOval`/`CircleAvatar` with a clipped square; `selected` goes on the `ListTile` itself (never a `Semantics` above it).
- [ ] **Step 4: Run both files plus** `test/features/marine_life/presentation/pages/species_page_test.dart` (fix any assertion that depended on the old card height). Expected: PASS.
- [ ] **Step 5: Commit** `feat(marine-life): size the species grid for plates and mark the selected one`.

### Task 3: The species page in a pane

**Files:**
- Modify: `lib/features/marine_life/presentation/pages/species_detail_page.dart`, `species_detail_page_layout.dart`, `species_detail_page_editing.dart`
- Test: create `test/features/marine_life/presentation/pages/species_detail_page_embedded_test.dart` (reuse `species_detail_page_unlock_harness.dart`); extend `species_detail_page_layout_test.dart`

**Interfaces:**
- Produces: `SpeciesDetailPage({required String speciesId, bool openUnlocked = false, bool embedded = false, VoidCallback? onDeleted})`.
- `const kSpeciesDetailTwoColumnWidth = 720.0;` (private to the layout part): two columns when the space given is at least this wide.

- [ ] **Step 1: Tests.**
  - `'embedded draws no back arrow and no Scaffold of its own'`: `find.byIcon(Icons.arrow_back)` findsNothing; `find.byType(Scaffold)` finds only the harness's.
  - `'embedded keeps the lock and the menu'`: `find.byKey(ValueKey('species_detail_menu'))` findsOneWidget and the lock button is found.
  - `'embedded loading, error and not-found states have no app bar'`.
  - `'embedded delete calls onDeleted and does not navigate'`: custom species, confirm delete, `onDeleted` called once, router location unchanged.
  - `'unlocking in the pane shows Cancel and Save in the pane header'`.
  - In the layout test: `'one column in a 500 point box on a 1400 point window'` and `'two columns in a 900 point box'`.
- [ ] **Step 2: Run both files.** Expected: FAIL.
- [ ] **Step 3: Implement.** In `build`, when `embedded`: states return bare `Center`s; the record returns `editPane(header: <pane header row with the species name, lockButton and _menu, swapped for editingPaneRow(shown, menu: _menu(shown)) while unlocked, following SiteDetailPage._buildEmbeddedHeader and pane_header_bar.dart>, shown: shown, content: _body(shown))`. `_deleteSpecies` ends with `widget.embedded ? widget.onDeleted?.call() : <today's pop or go>`. `_layout` wraps its scroll view in a `LayoutBuilder` and uses `constraints.maxWidth >= kSpeciesDetailTwoColumnWidth`.
- [ ] **Step 4: Run both files and** `test/features/marine_life/presentation/pages/species_detail_page_unlock_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(marine-life): let the species page live in a details pane`.

### Task 4: Life list summary pane

**Files:**
- Create: `lib/features/marine_life/domain/newest_species.dart`, `lib/features/marine_life/presentation/widgets/life_list_summary_pane.dart`
- Modify: `lib/features/marine_life/presentation/widgets/life_list_header.dart`, `lib/l10n/arb/*`
- Test: create `test/features/marine_life/domain/newest_species_test.dart`, `test/features/marine_life/presentation/widgets/life_list_summary_pane_test.dart`

**Interfaces:**
- Produces:
  - `List<SeenSpecies> newestSpecies(List<SeenSpecies> entries, {int limit = 12})`: by `firstSeen` descending, ties by species id, at most `limit`.
  - `LifeListHeader({required summary, required year, double tileHeight = 76})`.
  - `LifeListSummaryPane({required ValueChanged<String> onOpen})`: a `ConsumerWidget` reading `seenSpeciesProvider`, `speciesPicturesProvider` and `speciesPracticeStatesProvider`.
  - l10n: `marineLife_speciesPage_lifeListTitle` ("Life list"), `marineLife_speciesPage_newestAdditions` ("Newest additions").

- [ ] **Step 1: Tests.** Domain: order, tie-break, limit, empty. Widget: `'shows the totals and the growth chart'`; `'newest additions are plates, newest first, at most 12'` (20 entries in, 12 `SpeciesCard`s, first is the newest); `'tapping a plate calls onOpen with its id'`; `'no sightings: totals at zero, no plates row, no exception'`; `'one species shows one plate no wider than kSpeciesCardMaxWidth'`; `'loading and error states do not throw'`.
- [ ] **Step 2: Run both files.** Expected: FAIL.
- [ ] **Step 3: Implement.** A scrollable column: the pane title (`titleLarge`), `LifeListHeader(tileHeight: 120)`, the "Newest additions" title, then a `Wrap` or max-extent grid of plates (`kSpeciesCardMaxWidth`). Add the two strings following the repo's l10n procedure (read the l10n memory index and `docs/` l10n notes first; regenerate, do not hand-edit generated files).
- [ ] **Step 4: Run both files and** `test/features/marine_life/presentation/widgets/life_list_header_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(marine-life): add the life list summary pane`.

### Task 5: Split view on wide windows

**Files:**
- Create: `lib/features/marine_life/presentation/widgets/species_master_pane.dart`
- Modify: `lib/features/marine_life/presentation/pages/species_page.dart`
- Test: `test/features/marine_life/presentation/pages/species_page_test.dart`; create `test/features/marine_life/presentation/pages/species_page_split_test.dart`

**Interfaces:**
- Consumes: Task 2 `SpeciesGroupedView(selectedId:)`, Task 3 `SpeciesDetailPage(embedded:, onDeleted:)`, Task 4 `LifeListSummaryPane(onOpen:)`.
- Produces: `SpeciesMasterPane` holding what `_SpeciesPageState._buildList` does today, with `{required List<SeenSpecies> entries, required bool split, String? selectedId, required ValueChanged<String> onOpen, <the per-visit state and its setters, passed from the page>}`. With `split` true it omits `LifeListHeader` and starts with the "Life list" row: `MasterDetailSummaryLink(child: Text(l10n.marineLife_speciesPage_lifeListTitle, style: titleMedium))`.

- [ ] **Step 1: Tests** (`species_page_split_test.dart`, surface 1400 x 900 unless stated, router as in `species_page_test.dart` plus the real `SpeciesDetailPage` replaced by a provider-light stub where the scaffold allows, else the real page with its providers overridden):
  - `'a wide window opens on the summary with nothing selected'`: `LifeListSummaryPane` found; no `SpeciesDetailPage`.
  - `'the master pane has no totals header, the summary has it'`: exactly one `LifeListHeader`, inside the summary.
  - `'tapping a plate selects it in the address and shows it in the pane'`: location is `/species?selected=sp_whale_shark`; no `DETAIL` route pushed; that plate is selected.
  - `'tapping Life list returns to the summary'`.
  - `'tapping a newest addition selects it'`.
  - `'sort and group survive a selection'`: change sort, select a species, sort control still shows the choice.
  - `'deleting the shown species returns to the summary'`.
  - `'unsaved edits ask before another species is selected'`: unlock, type, tap another plate, the leave dialog shows; cancel keeps the first selected.
  - `'list mode rows select too'`.
  - `'resizing across the breakpoint with a selection does not throw'`: 1400 wide selected, shrink to 500, expect the phone layout and `takeException` isNull; grow back.
  - `'the master pane at 280 points lays out without overflow at text scale 2'` (set `masterPaneWidthProvider` to 280).
  - In `species_page_test.dart` keep `'tapping a species opens its detail page'` at phone width and add `'a phone keeps the totals header above the grid'`.
- [ ] **Step 2: Run both files.** Expected: split tests FAIL.
- [ ] **Step 3: Implement.** Move the list body to `SpeciesMasterPane`. In `SpeciesPage.build`, inside the existing `QueryChipsFrame`/`entriesAsync.when` data branch: below the breakpoint build `SpeciesMasterPane(split: false, onOpen: push)`; at or above it build

```dart
MasterDetailScaffold(
  sectionId: 'species',
  masterBuilder: (context, onSelect, selectedId) => SpeciesMasterPane(
    split: true, selectedId: selectedId, onOpen: onSelect, ...),
  detailBuilder: (context, id) => SpeciesDetailPage(
    key: ValueKey(id), speciesId: id, embedded: true,
    onDeleted: () => context.go('/species')),
  summaryBuilder: (context) => LifeListSummaryPane(
    onOpen: (id) => context.go('/species?selected=$id')),
)
```

  The empty and no-match states stay full width (no scaffold). `rememberedSelectedId`, `editBuilder`, `createBuilder` and the FAB stay unset.
- [ ] **Step 4: Run both files.** Expected: PASS. Then `flutter analyze` on the whole repo.
- [ ] **Step 5: Commit** `feat(marine-life): split the Species section into list and details on wide windows`.

### Task 6: Whole-range check and screenshots

- [ ] **Step 1:** Add to `species_page_split_test.dart` and `species_page_test.dart`: `'2,000 species build lazily'` (fewer than 100 `SpeciesCard`s built) at phone and desktop widths, and a dark-theme pump of the plate grid with no exception.
- [ ] **Step 2:** Run the two files. Expected: PASS.
- [ ] **Step 3:** After screenshots of the same screens as the before set (phone grid, phone list, desktop summary, desktop with a species selected; light and dark), per the build-feature skill and the PR screenshot rules.
- [ ] **Step 4:** `dart format .`, `flutter analyze`, commit `test(marine-life): cover the species redesign at both ends of the range`.
