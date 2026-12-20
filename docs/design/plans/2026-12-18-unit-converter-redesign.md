# Unit Converter Tile-Grid Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the converter's scrolling chip row and plain form fields with a 3x3 category grid, large value cards, common-value chips, and a cylinder sheet in SAC / RMV (issue #5863, PR #5868).

**Architecture:** Presentation-only. A new `ConverterCategoryGrid` replaces the chip row in `UnitConverterPage`; `ConverterNumberField` is restyled in place into a card (its constructor grows, its callers keep their wiring), so conversion, input handling and error logic do not move. Common values are pure data in `domain/`. The SAC / RMV cylinder chips move into a modal bottom sheet.

**Tech Stack:** Flutter, Riverpod, ARB l10n (12 locales).

**Spec:** `docs/design/specs/2026-12-18-unit-converter-design.md`, section "Addendum: tile-grid redesign".

## Global Constraints

- Conversion rules, input handling and error behaviour stay exactly as built; existing behaviour tests keep passing (only finders may change).
- Colours from `Theme.of(context).colorScheme`, type from `textTheme`, spacing `Spacing.sN`, radii `Radii.rN` (`docs/developer/ui-conventions.md`); no literals.
- Selection is a fill (no coloured left borders); status never colour alone.
- Grid: 3x3 at every width, inside `kUnitConverterMaxBodyWidth` (560).
- Both cards of a pair stay editable; the swap arrow goes.
- Common values, diver unit first (spec table): Depth 5/18/30/40 m, 15/60/100/130 ft; Pressure 50/200/232/300 bar, 725/3000/3442/4351 psi; Temperature 4/10/20/28 C, 39/50/68/82 F; Weight 2/4/6/8 kg, 4/10/14/20 lbs; Gas volume 1000/2000/2400/3000 L, 40/63/80/100 cuft; Altitude 300/700/1000/2000 m, 1000/2300/3000/6000 ft; Distance 1/5/10/50 km, 1/3/5/25 mi.
- New strings go in all 12 ARBs; run `flutter gen-l10n`.

## Review Focus

1. German at 2x text on a 360 px phone: tile names ("Temperatur", "Druckverbrauch / AMV") wrap to two lines, never clip; tiles in a row share one height.
2. A common-value chip tapped while the diver's card holds an error: the chip's value replaces the text and the error clears.
3. The SAC / RMV sheet closed without a pick leaves cylinder and rates unchanged.
4. Choosing Custom from the sheet shows the custom fields inline and closes the sheet; a second open shows Custom selected.
5. Dark theme: the tinted "your unit" card keeps readable contrast (onPrimaryContainer on primaryContainer).

---

### Task 1: Category grid

**Files:**
- Create: `lib/features/unit_converter/presentation/widgets/converter_category_grid.dart`
- Modify: `lib/features/unit_converter/presentation/unit_converter_labels.dart` (add icon mapping)
- Modify: `lib/features/unit_converter/presentation/pages/unit_converter_page.dart` (chip row, GlobalKey and `ensureVisible` go)
- Test: `test/features/unit_converter/presentation/unit_converter_page_test.dart`, `unit_converter_layout_test.dart`

**Interfaces:**
- Produces: `IconData converterCategoryIcon(ConverterCategory c)`: depth `Icons.vertical_align_bottom`, pressure `MdiIcons.gauge`, temperature `Icons.thermostat`, weight `MdiIcons.weight`, gasVolume `Icons.bubble_chart`, altitude `Icons.terrain`, distance `Icons.straighten`, cylinder `SubmersionIcons.tankBackGas`, sacRmv `Icons.air`.
- Produces: `ConverterCategoryGrid({required ConverterCategory selected, required ValueChanged<ConverterCategory> onSelected})`, rendering one `ConverterCategoryTile({required ConverterCategory category, required bool selected, required VoidCallback onTap})` per value: three `Row`s of three `Expanded` tiles in `IntrinsicHeight`, `Spacing.s8` gaps, icon over name (`maxLines: 2`, centred), `Radii.r12`; selected fill `primaryContainer` / `onPrimaryContainer`, else `surfaceContainerLow` with an `outlineVariant` outline; `Semantics(button: true, selected: ...)`.

- [ ] **Step 1: Write the failing tests** in the page test, group `category grid`: `every category is visible without scrolling` (phone 360x800: for each category label, `tester.getRect(...)` lies inside the view and `find.byType(ChoiceChip)` finds nothing); `tapping a tile selects and remembers it` (rewrite of the existing chip test against `find.widgetWithText(ConverterCategoryTile, 'Temperature')`). Switch every existing `find.widgetWithText(ChoiceChip, <category>)` in the page and layout tests to `ConverterCategoryTile`; delete the layout test that asserted the remembered chip scrolls into view.
- [ ] **Step 2: Run** `flutter test test/features/unit_converter/presentation/unit_converter_page_test.dart test/features/unit_converter/presentation/unit_converter_layout_test.dart`. Expected: FAIL, `ConverterCategoryTile` undefined.
- [ ] **Step 3: Implement** the icon mapping, the grid and tile, and swap the page's chip row for the grid.
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit** `feat(unit-converter): category tile grid in place of the chip row`.

### Task 2: Value cards

**Files:**
- Modify: `lib/features/unit_converter/presentation/widgets/converter_number_field.dart`
- Modify: `unit_pair_converter.dart` (drop the swap icon; `Spacing.s12` gap), `cylinder_converter.dart` (water and cuft as a large `ConverterFieldPair` titled "Water volume" / "Rated capacity", caption under it, working pressure as a compact pair under its heading), `gas_rate_converter.dart` (rate fields large)
- Test: `unit_converter_page_test.dart`, `cylinder_converter_test.dart`

**Interfaces:**
- Produces: `enum ConverterFieldSize { large, compact }`; `ConverterNumberField` gains `this.size = ConverterFieldSize.large` and `String? title`. The field renders in a card (`Radii.r12`, padding `Spacing.s12`): fill `primaryContainer` with a `primary` outline when `isYourUnit`, else `surfaceContainerLow` with `outlineVariant`; `colorScheme.error` outline while `errorText` is set. The `TextField` has `InputBorder.none`, `floatingLabelBehavior: always`, and a `label` `Row` of `Text`s: optional `title` + ", ", the unit, and when yours " · " + `unitConverter_yourUnit` (so `find.widgetWithText(TextField, unit)` and the "Your unit" descendant finders still hold; `helperText` goes). Input style `headlineMedium` (large) or `titleMedium` (compact), coloured `onPrimaryContainer` when yours.

- [ ] **Step 1: Write the failing tests**: page test `the diver's card is tinted and the other is not` (the `DecoratedBox`/`Container` ancestor of the bar field has `colorScheme.primaryContainer`, the psi one `surfaceContainerLow`); `no swap arrow between the cards` (`find.byIcon(Icons.swap_vert)` finds nothing); cylinder test `water and rated capacity carry their names` (`find.text('Water volume, ')` inside the L field's label, or the title `Text` is a descendant of `_field('L')`).
- [ ] **Step 2: Run** the page and cylinder test files. Expected: FAIL on the three new tests.
- [ ] **Step 3: Implement** the card styling and the three converters' layout changes.
- [ ] **Step 4: Run** the page, cylinder, gas rate and layout test files. Expected: PASS, every existing behaviour test included.
- [ ] **Step 5: Commit** `feat(unit-converter): large value cards with the diver's unit tinted`.

### Task 3: Common values

**Files:**
- Create: `lib/features/unit_converter/domain/common_values.dart`
- Modify: `unit_pair_converter.dart`; all 12 ARBs (`unitConverter_commonValues`: en "Common values", de "Häufige Werte", fr "Valeurs courantes", es "Valores habituales", it "Valori comuni", nl "Veelgebruikte waarden", pt "Valores comuns", hu "Gyakori értékek", ja "よく使う値", zh "常用值", ar "قيم شائعة", he "ערכים נפוצים")
- Test: `test/features/unit_converter/domain/common_values_test.dart`, `unit_converter_page_test.dart`

**Interfaces:**
- Produces: `List<double> commonValuesFor(ConverterCategory category, {required bool metric})`, the spec table's values in order; throws `ArgumentError` for cylinder and sacRmv.
- In `UnitPairConverter`: under the pair, a `titleSmall` heading and a `Wrap` (`Spacing.s8`) of `ActionChip`s labelled `'${formatRoundedForInput(v, decimals)} $symbol'` in the diver's unit; a tap writes the text into the diver's controller and calls that side's `_onMetric` / `_onImperial`.

- [ ] **Step 1: Write the failing tests**: domain `pressure in bar is 50, 200, 232, 300` and `psi is 725, 3000, 3442, 4351`, one line per remaining category and unit with the spec values, `cylinder and sacRmv throw`. Page: `a common value fills the diver's card and converts` (bar diver taps chip "232 bar": bar text '232', psi '3365'); `a common value replaces unreadable text and its error` (bar 'abc', tap "200 bar": no 'Enter a number', psi '2901'); `an imperial diver sees psi chips` (psi settings: chip "3000 psi" present).
- [ ] **Step 2: Run** the domain and page test files. Expected: FAIL, `commonValuesFor` undefined.
- [ ] **Step 3: Implement**; add the ARB key and run `flutter gen-l10n`.
- [ ] **Step 4: Run** the same files. Expected: PASS.
- [ ] **Step 5: Commit** `feat(unit-converter): common values to fill in with one tap`.

### Task 4: Cylinder sheet in SAC / RMV

**Files:**
- Modify: `gas_rate_converter.dart`; all 12 ARBs (`unitConverter_rates_measuredOnCylinder`: en "Measured on {name}", `unitConverter_rates_change`: en "Change"; translations follow `unitConverter_rates_measuredOn`)
- Test: `gas_rate_converter_test.dart`

**Interfaces:**
- The `CylinderPicker` leaves the page: a `ListTile`-like row (`SubmersionIcons.tankBackGas`, "Measured on AL80" or "Measured on Custom", a `TextButton` "Change") opens `showModalBottomSheet` holding the existing `CylinderPicker` (with Custom); `onPreset` / `onCustom` run the existing `_onPreset` / `_onCustom` then `Navigator.pop`. The custom fields stay inline under the row.
- Test helper `_pickCylinder(WidgetTester, String name)`: tap 'Change', `pumpAndSettle`, tap the `ChoiceChip`, `pumpAndSettle`. Every existing direct chip tap in the gas test goes through it.

- [ ] **Step 1: Write the failing tests**: `the row names the cylinder in use` (cuft diver: 'Measured on AL80'); `picking from the sheet closes it and converts` (25 psi/min, pick HP100: sheet gone, L/min changes); `closing the sheet changes nothing` (open, tap the barrier, rates unchanged); `Custom from the sheet shows the custom fields` (pick Custom: `_field('L')` present, row says 'Measured on Custom').
- [ ] **Step 2: Run** `flutter test test/features/unit_converter/presentation/gas_rate_converter_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement**; add ARB keys, `flutter gen-l10n`.
- [ ] **Step 4: Run** the same file. Expected: PASS.
- [ ] **Step 5: Commit** `feat(unit-converter): cylinder for SAC / RMV picked from a sheet`.

### Task 5: Range checks and screenshots

**Files:**
- Test: `unit_converter_layout_test.dart`

- [ ] **Step 1: Write the tests**: `German at 2x text on a phone: tiles wrap and nothing overflows` (360x800, `de`, text scale 2, every category: no `FlutterError` overflow, each tile name fully inside its tile); `desktop keeps the grid inside the reading width` (1600x1000: grid width at most 560).
- [ ] **Step 2: Run** the layout test file. Expected: PASS (fix any overflow it finds in Tasks 1 to 4's widgets).
- [ ] **Step 3:** `dart format .`, `flutter analyze`, the changed test files by path.
- [ ] **Step 4:** After screenshots (throwaway widget goldens, as for the first shots): pressure light and dark, cylinder, SAC / RMV with the sheet open, German 2x phone, desktop. Upload to the current screenshot gist, add an "After the redesign" block to the PR body beside the existing shots, and list the redesign under Follow-ups.
- [ ] **Step 5: Commit** `test(unit-converter): range checks for the redesign` and push.
