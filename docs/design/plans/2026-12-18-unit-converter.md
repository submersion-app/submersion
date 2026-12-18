# Unit Converter Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Planning hub tool that converts between metric and imperial live, including dive-aware cylinder size and SAC / RMV conversions (issue #5863).

**Architecture:** Pure-Dart conversion logic in `lib/features/unit_converter/domain/` built on the existing unit enums (`lib/core/constants/units.dart`) and `TankPresets` matchers; one page in `presentation/` with a category chip row and a body per category kind (plain pair, cylinder, gas rates). Wired into the Planning hub list, the Planning detail pane, the router and nav shortcuts like the Surface Interval tool.

**Tech Stack:** Flutter, Riverpod (`flutter_riverpod`), go_router, SharedPreferences, ARB l10n (12 locales).

**Spec:** `docs/design/specs/2026-12-18-unit-converter-design.md`

## Global Constraints

- Tool id `unit-converter`; route `/planning/unit-converter`; default `detailPane` presentation; listed last in `planningToolsOf`.
- Metric and imperial only: m/ft, bar/psi, C/F, kg/lb, L/cuft, m/ft (altitude), km/mi. No other units.
- Negative input allowed only for Temperature and Altitude.
- Cylinder cuft follows the dive log's rule: a rated preset matched by `TankPresets.matchBySpecs` gives its `ratedCapacityCuft`; otherwise `liters x bar / 28.3168`. The reverse uses `TankPresets.matchByCapacity`, else the ideal inverse. The gas model setting is never read.
- SAC to RMV: `litersPerBar = cuftByCylinderRule x 28.3168 / workingPressureBar`; `RMV L/min = SAC bar/min x litersPerBar`.
- Last category is device-local (SharedPreferences key `unit_converter_last_category`), first open Pressure.
- Default cylinder: Steel 12 when the diver's `volumeUnit` is liters, AL80 when cubic feet.
- Field order is metric first, imperial second; the field in the diver's unit shows the "your unit" marker.
- Input: `readNumber` (lib/shared/widgets/forms/number_input_validation.dart) for parsing, `formatRoundedForInput` (lib/core/utils/number_input.dart) for writing; only fields other than the one typed in are rewritten.
- Every new string in all 12 ARB files, translated, inserted next to a neighbouring key of the same group. UI styling from `docs/developer/ui-conventions.md` APIs, no literals.
- No em-dashes in code, comments or strings.

## Review Focus

1. Typing a value, then a non-number (`3,0,0`), then clearing the field: the error shows, the other field keeps its last good value, clearing empties the other field. (Task 4 test)
2. A diver on cuft whose working pressure is typed in psi (3000) for a rated tank: the cuft field must show 77.4, not 81.1, because 3000 psi is 206.84 bar and within the 2 bar match tolerance. (Task 2 test)
3. Editing working pressure after typing cuft: the typed cuft stays and water volume recomputes; after typing water volume, water stays and cuft recomputes. (Task 5 test)
4. Changing the SAC / RMV cylinder keeps the last typed rate field fixed. (Task 6 test)
5. German chip labels and 2x text scale at 360 px width: no overflow in the chip row or fields. (Task 7 test)

## File Structure

| File | Responsibility |
| --- | --- |
| `lib/features/unit_converter/domain/converter_category.dart` | `ConverterCategory` enum with stable `id` |
| `lib/features/unit_converter/domain/unit_pair.dart` | Plain pair conversions, decimals, negativity rule |
| `lib/features/unit_converter/domain/cylinder_conversion.dart` | Cylinder rule both ways, litres per bar, preset caption match |
| `lib/features/unit_converter/domain/gas_rates.dart` | Four linked SAC / RMV rates |
| `lib/features/unit_converter/presentation/providers/unit_converter_providers.dart` | Last category, persisted |
| `lib/features/unit_converter/presentation/widgets/converter_number_field.dart` | Labelled numeric field with unit, marker, error, semantics |
| `lib/features/unit_converter/presentation/widgets/unit_pair_converter.dart` | Body for the seven plain categories |
| `lib/features/unit_converter/presentation/widgets/cylinder_picker.dart` | Preset chips (+ optional Custom) |
| `lib/features/unit_converter/presentation/widgets/cylinder_converter.dart` | Cylinder body |
| `lib/features/unit_converter/presentation/widgets/gas_rate_converter.dart` | SAC / RMV body |
| `lib/features/unit_converter/presentation/pages/unit_converter_page.dart` | Chip row + body, `embedded` flag |
| Modify: `planning_tools.dart`, `planning_page.dart` `_buildTool`, `app_router.dart` (beside `cns-otu`), `nav_shortcuts.dart`, `nav_shortcut_pages.dart`, 12 ARB files | Wiring |

Tests mirror under `test/features/unit_converter/`.

---

### Task 1: Categories and plain pairs

**Files:**
- Create: `lib/features/unit_converter/domain/converter_category.dart`, `lib/features/unit_converter/domain/unit_pair.dart`
- Test: `test/features/unit_converter/domain/unit_pair_test.dart`

**Interfaces:**
- Produces: `enum ConverterCategory { depth, pressure, temperature, weight, gasVolume, altitude, distance, cylinder, sacRmv }` with `String get id` (kebab: `gas-volume`, `sac-rmv`, others their name) and `static ConverterCategory? fromId(String? id)`.
- Produces: `class UnitPair { final String metricSymbol; final String imperialSymbol; final int metricDecimals; final int imperialDecimals; final bool allowNegative; double toImperial(double metric); double toMetric(double imperial); bool isMetricYours(UnitFormatterSettings s); }` and `UnitPair unitPairFor(ConverterCategory c)` (throws `ArgumentError` for `cylinder` and `sacRmv`).
- Decimals (metric/imperial): depth 1/0, pressure 1/0, temperature 1/1, weight 1/1, gasVolume 0/1, altitude 0/0, distance 2/2. Symbols from the enums' `symbol`.

- [ ] **Step 1: Write the failing tests**

```dart
expect(unitPairFor(ConverterCategory.pressure).toMetric(3000), closeTo(206.84, 0.01));
expect(unitPairFor(ConverterCategory.depth).toMetric(95), closeTo(28.96, 0.01));
expect(unitPairFor(ConverterCategory.temperature).toImperial(-2), closeTo(28.4, 0.01));
expect(unitPairFor(ConverterCategory.temperature).toMetric(78), closeTo(25.56, 0.01));
expect(unitPairFor(ConverterCategory.altitude).toImperial(-430), closeTo(-1410.76, 0.01));
expect(unitPairFor(ConverterCategory.weight).toMetric(14), closeTo(6.35, 0.01));
expect(unitPairFor(ConverterCategory.temperature).allowNegative, isTrue);
expect(unitPairFor(ConverterCategory.altitude).allowNegative, isTrue);
expect(unitPairFor(ConverterCategory.depth).allowNegative, isFalse);
// round trip for every plain category: toMetric(toImperial(x)) == x within 1e-9
expect(() => unitPairFor(ConverterCategory.cylinder), throwsArgumentError);
expect(ConverterCategory.fromId('sac-rmv'), ConverterCategory.sacRmv);
expect(ConverterCategory.fromId('nonsense'), isNull);
```

- [ ] **Step 2: Run** `flutter test test/features/unit_converter/domain/unit_pair_test.dart`. Expected: FAIL (files do not exist).
- [ ] **Step 3: Implement** both files. Conversions delegate to the enums' `convert()`; temperature uses `convert`, never `convertDelta`.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(unit-converter): conversion categories and plain unit pairs`.

### Task 2: Cylinder rule

**Files:**
- Create: `lib/features/unit_converter/domain/cylinder_conversion.dart`
- Test: `test/features/unit_converter/domain/cylinder_conversion_test.dart`

**Interfaces:**
- Produces: `double ratedCuftFor(double waterLiters, double workingPressureBar)`, `double waterLitersFor(double ratedCuft, double workingPressureBar)`, `double litersPerBar(double waterLiters, double workingPressureBar)`, `TankPreset? presetMatching(double waterLiters, double workingPressureBar)` (uses `TankPresets.matchAnyBySpecs`, so unrated Steel 12 matches too), `List<TankPreset> cylinderChoices(VolumeUnit unit)` (metric list Steel 10/12/15 then imperial AL63/AL80/HP100/AL100/HP120, the diver's own list first), `TankPreset defaultCylinder(VolumeUnit unit)`.

- [ ] **Step 1: Write the failing tests**

```dart
expect(ratedCuftFor(11.1, 206.843), 77.4);              // rated AL80
expect(ratedCuftFor(11.1, PressureUnit.psi.convert(3000, PressureUnit.bar)), 77.4);
expect(ratedCuftFor(12.0, 200), closeTo(84.75, 0.01));  // unrated Steel 12, ideal
expect(waterLitersFor(77.4, 206.843), 11.1);
expect(waterLitersFor(80, 206.843), closeTo(10.95, 0.01));
expect(litersPerBar(11.1, 206.843), closeTo(10.60, 0.01));
expect(litersPerBar(12.0, 200), closeTo(12.0, 1e-9));
expect(presetMatching(12.0, 200)?.name, 'steel12');
expect(presetMatching(9.0, 300), isNull);
expect(defaultCylinder(VolumeUnit.cubicFeet).name, 'al80');
expect(defaultCylinder(VolumeUnit.liters).name, 'steel12');
```

Also: for every preset in `cylinderChoices`, `ratedCuftFor` equals the string `UnitFormatter.formatTankVolume` renders at 1 decimal for cubic-feet settings (the "agrees with the dive log" check).

- [ ] **Step 2: Run** the test. Expected: FAIL.
- [ ] **Step 3: Implement.** `ratedCuftFor` returns `matchBySpecs(...)?.ratedCapacityCuft ?? liters * bar / 28.3168`; `waterLitersFor` returns `matchByCapacity(...)?.volumeLiters ?? cuft * 28.3168 / bar`; `litersPerBar` is `ratedCuftFor(l, b) * 28.3168 / b`. Name the 28.3168 constant once.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(unit-converter): cylinder size rule shared with the dive log`.

### Task 3: Gas rates

**Files:**
- Create: `lib/features/unit_converter/domain/gas_rates.dart`
- Test: `test/features/unit_converter/domain/gas_rates_test.dart`

**Interfaces:**
- Produces: `enum GasRateField { rmvLiters, rmvCuft, sacBar, sacPsi }`; `class GasRates { final double rmvLitersPerMin, rmvCuftPerMin, sacBarPerMin, sacPsiPerMin; double valueOf(GasRateField f); }` (Equatable); `GasRates gasRatesFrom(GasRateField field, double value, {required double litersPerBar})`.
- Decimals for display (used in Task 6): L/min 1, cuft/min 2, bar/min 2, psi/min 1.

- [ ] **Step 1: Write the failing tests**

```dart
final r = gasRatesFrom(GasRateField.sacPsi, 25, litersPerBar: litersPerBar(11.1, 206.843));
expect(r.sacBarPerMin, closeTo(1.724, 0.001));
expect(r.rmvLitersPerMin, closeTo(18.26, 0.01));
expect(r.rmvCuftPerMin, closeTo(0.645, 0.001));
final s = gasRatesFrom(GasRateField.rmvLiters, 18, litersPerBar: 12.0);
expect(s.sacBarPerMin, closeTo(1.5, 1e-9));
// each field round-trips: gasRatesFrom(f, r.valueOf(f), ...) == r within 1e-9
```

- [ ] **Step 2: Run** the test. Expected: FAIL.
- [ ] **Step 3: Implement** by converting the typed field to L/min first, then deriving the other three.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(unit-converter): linked SAC and RMV rates through a cylinder`.

### Task 4: Page shell, last category, plain pairs, wiring and strings

**Files:**
- Create: `unit_converter_providers.dart`, `converter_number_field.dart`, `unit_pair_converter.dart`, `unit_converter_page.dart`
- Modify: `planning_tools.dart`, `planning_page.dart`, `app_router.dart`, `nav_shortcuts.dart`, `nav_shortcut_pages.dart`, 12 ARB files (then `flutter gen-l10n`)
- Test: `test/features/unit_converter/presentation/unit_converter_page_test.dart`

**Interfaces:**
- Consumes: Task 1.
- Produces: `final unitConverterCategoryProvider = NotifierProvider<UnitConverterCategoryNotifier, ConverterCategory>` with `void select(ConverterCategory c)` that writes the prefs key; reads `sharedPreferencesProvider`.
- Produces: `ConverterNumberField({required TextEditingController controller, required String unitLabel, required String semanticLabel, required bool isYourUnit, String? errorText, required ValueChanged<String> onChanged})`.
- Produces: `UnitConverterPage({bool embedded = false})`; embedded renders `PlanningToolPane`, otherwise `Scaffold` + `AppBar`, like `SurfaceIntervalToolPage`.
- Strings (en): tool title "Unit converter", subtitle "Depth, pressure, cylinders and gas use"; chip labels Depth, Pressure, Temperature, Weight, Gas volume, Altitude, Distance, Cylinder, SAC / RMV; marker "Your unit"; error "Enter a number"; error "Enter a number of zero or more"; nav short label "Units". Semantics labels per unit spelled out ("Pressure in bar").

- [ ] **Step 1: Write the failing widget tests**: typing `3000` in the psi field shows `206.8` in bar; typing in bar updates psi; `abc` shows "Enter a number" under that field and bar keeps `206.8`; clearing psi empties bar; `-5` in depth shows the zero-or-more error, `-2` in Temperature C gives `28.4` F; tapping the Temperature chip and re-pumping a fresh page with the same prefs opens on Temperature; first open with empty prefs selects Pressure; a diver with `pressureUnit: bar` sees "Your unit" on the bar field only; the planning hub lists "Unit converter" last and `planning_page` builds `UnitConverterPage(embedded: true)` for id `unit-converter`.
- [ ] **Step 2: Run** the test file. Expected: FAIL.
- [ ] **Step 3: Implement.** Body switch: plain categories render `UnitPairConverter(category)`; cylinder and sacRmv render a placeholder `SizedBox.shrink()` until Tasks 5 and 6. Chip row is a horizontal `ListView` of `ChoiceChip`s. Add the router entry beside `cns-otu`, the `_planningTool('unit-converter', Icons.swap_horiz, ...)` shortcut and its `kNavShortcutPages` entry. Extend `planning_tool_embedding_test.dart`'s case list with the new tool.
- [ ] **Step 4: Run** the new test file plus `test/features/planning/planning_tool_embedding_test.dart`, `test/features/planning/presentation/widgets/planning_list_content_keyboard_test.dart` and the nav shortcut pages test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(unit-converter): converter page with plain unit pairs in the Planning hub`.

### Task 5: Cylinder body

**Files:**
- Create: `cylinder_picker.dart`, `cylinder_converter.dart`
- Modify: `unit_converter_page.dart`, 12 ARB files
- Test: `test/features/unit_converter/presentation/cylinder_converter_test.dart`

**Interfaces:**
- Consumes: Task 2.
- Produces: `CylinderPicker({required TankPreset? selected, required List<TankPreset> choices, required ValueChanged<TankPreset> onPreset, VoidCallback? onCustom, bool customSelected = false})`; `onCustom` null hides the Custom chip.
- Strings (en): "Water volume", "Rated capacity", "Working pressure", "Matches {name}", "Custom".
- Fields: water L (1 decimal), cuft (1), working pressure bar (1) and psi (0), all non-negative.

- [ ] **Step 1: Write the failing tests**: opens on AL80 for a cuft diver (11.1 L, 206.8 bar, 3000 psi, 77.4 cuft, caption "Matches AL80"); typing `80` in cuft shows `11` L (10.95 rounded to one decimal, trailing zero dropped) and the caption disappears; typing `3442` psi after typing cuft keeps cuft and recomputes litres; typing litres then editing bar keeps litres and recomputes cuft; picking HP100 fills 12.9 L, 237.3 bar, 100 cuft.
- [ ] **Step 2: Run** the test. Expected: FAIL.
- [ ] **Step 3: Implement.** Track `lastTyped` (water or cuft); a working-pressure edit recomputes the other one.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(unit-converter): cylinder size conversion with preset quick picks`.

### Task 6: SAC / RMV body

**Files:**
- Create: `gas_rate_converter.dart`
- Modify: `unit_converter_page.dart`, 12 ARB files
- Test: `test/features/unit_converter/presentation/gas_rate_converter_test.dart`

**Interfaces:**
- Consumes: Tasks 2, 3, 5 (`CylinderPicker` with `onCustom`).
- Strings (en): "RMV (volume per minute)", "SAC (pressure per minute)", "On cylinder".
- Custom shows water volume (L) and working pressure (bar/psi) fields; their cylinder feeds `litersPerBar`.

- [ ] **Step 1: Write the failing tests**: on AL80, `25` psi/min gives `1.72` bar/min, `18.3` L/min, `0.65` cuft/min; switching to Steel 12 after that keeps `25` psi/min and recomputes L/min to `20.7`; Custom with 7 L at 232 bar and `20` L/min gives `2.86` bar/min; clearing the typed field clears the other three.
- [ ] **Step 2: Run** the test. Expected: FAIL.
- [ ] **Step 3: Implement** with its own cylinder state (not shared with Task 5) and a `lastTyped` `GasRateField`.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(unit-converter): SAC and RMV conversion through a chosen cylinder`.

### Task 7: Range of use

**Files:**
- Test: `test/features/unit_converter/presentation/unit_converter_layout_test.dart`
- Modify: widgets from Tasks 4 to 6 only if the tests find overflow

- [ ] **Step 1: Write the tests**: pump the page in `Locale('de')` at 360x780 with `textScaler: TextScaler.linear(2)` for every category and expect no exceptions (overflow fails the test); same at 1400x900 embedded; large values (6000 m altitude, 300 bar, 50 L at 300 bar) and tiny (0.4 cuft/min) render without overflow.
- [ ] **Step 2: Run.** Expected: PASS, or fix the overflow and rerun.
- [ ] **Step 3: Run** `dart format .` and `flutter analyze`. Expected: no issues.
- [ ] **Step 4: Commit** `test(unit-converter): layout at phone and desktop widths, long locale and large text`.
