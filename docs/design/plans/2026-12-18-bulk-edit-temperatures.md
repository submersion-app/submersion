# Air and Water Temperature in Bulk Edit Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Bulk edit gains gated Air temperature and Water temperature rows that set or clear the value on every selected dive (#5888).

**Architecture:** Two new `BulkField` values flow through the existing scalar path: `BulkScalarInputs` carries Celsius values, `buildScalarCompanion` writes `airTemp` / `waterTemp`, and the page collects them from two text controllers in the diver's temperature unit. Rules exclude both from `kRuleSettableDiveFields`. Undo and the hand-set marks of issue #4909 already work over whole rows, so they need tests, not code.

**Tech Stack:** Flutter, Riverpod, Drift.

**Spec:** `docs/design/specs/2026-12-18-bulk-edit-temperatures-design.md`

## Global Constraints

- Values are entered and shown in the active diver's temperature unit (`UnitFormatter.temperatureSymbol`, `UnitFormatter.temperatureToCelsius`) and stored in Celsius.
- Negative temperatures are valid input (ice and altitude diving).
- Gated-row semantics are unchanged: off writes nothing, on with a number writes it, on and blank clears it (writes NULL).
- Neither field is rule-settable.
- No new l10n keys: labels reuse `diveLog_edit_label_airTemp` ("Air Temp") and `diveLog_edit_label_waterTemp` ("Water Temp").
- `bulk_dive_edit_page_form.dart` must stay under the 800-line guard (726 lines today).

## Review Focus

1. A Fahrenheit diver types 77 into Air Temp: every dive stores 25.0 °C, not 77.
2. A diver types -2 into Water Temp (ice dive): the save is accepted and stores -2.0.
3. Air Temp switched on and blank on dives that hold 18 and 22: both become NULL, ready for Fetch Conditions to fill.
4. Undo after a bulk clear: each dive gets its own prior air temperature back (18 and 22), not one shared value.
5. A bulk-set or bulk-cleared water temperature is marked hand-set, so a re-parse from the computer keeps it; undo removes the mark.

---

### Task 1: Domain fields, companion, rules exclusion

**Files:**
- Modify: `lib/features/dive_log/domain/bulk_edit/bulk_edit_field_set.dart` (enum `BulkField`, class `BulkScalarInputs`, `buildScalarCompanion`)
- Modify: `lib/features/rules/domain/rule_field_value.dart` (`kRuleSettableDiveFields`)
- Modify: `lib/features/rules/presentation/rule_labels.dart` (`ruleDiveFieldLabel`, exhaustive switch)
- Test: `test/features/dive_log/domain/bulk_edit/bulk_edit_field_set_test.dart`
- Test: `test/features/rules/domain/rule_field_value_test.dart`

**Interfaces:**
- Produces: `BulkField.airTemp`, `BulkField.waterTemp`; `BulkScalarInputs({double? airTemp, double? waterTemp, ...})` holding Celsius.

- [ ] **Step 1: Write the failing tests**

In `bulk_edit_field_set_test.dart`:

```dart
test('the temperature gates write their columns (#5888)', () {
  final set = buildScalarCompanion({
    BulkField.airTemp,
    BulkField.waterTemp,
  }, BulkScalarInputs(airTemp: 25, waterTemp: -2));
  expect(set.airTemp.value, 25);
  expect(set.waterTemp.value, -2);
  final cleared = buildScalarCompanion({
    BulkField.airTemp,
    BulkField.waterTemp,
  }, BulkScalarInputs());
  expect(cleared.airTemp.present, isTrue);
  expect(cleared.airTemp.value, isNull);
  expect(cleared.waterTemp.present, isTrue);
  expect(cleared.waterTemp.value, isNull);
});
```

In `rule_field_value_test.dart`, beside the diverRole/notes exclusions:

```dart
test('temperatures are not rule fields (#5888)', () {
  expect(kRuleSettableDiveFields, isNot(contains(BulkField.airTemp)));
  expect(kRuleSettableDiveFields, isNot(contains(BulkField.waterTemp)));
});
```

- [ ] **Step 2: Run them and see them fail to compile**

Run: `flutter test test/features/dive_log/domain/bulk_edit/bulk_edit_field_set_test.dart test/features/rules/domain/rule_field_value_test.dart`
Expected: compile error, `airTemp` is not a member of `BulkField`.

- [ ] **Step 3: Implement**

- `BulkField`: add `waterTemp` after `waterType` and `airTemp` before `windSpeed`, each with a one-line doc naming #5888. Order only matters for readability: rules store fields by name.
- `BulkScalarInputs`: `final double? airTemp; // celsius` and `final double? waterTemp; // celsius`, plus constructor params.
- `buildScalarCompanion`: `BulkField.airTemp => c.copyWith(airTemp: Value(i.airTemp))`, same for `waterTemp`.
- `kRuleSettableDiveFields`: exclude both, extending the doc comment ("temperatures are per-dive readings a fixed rule value cannot fit", #5888).
- `ruleDiveFieldLabel`: map both to `l.diveLog_edit_label_airTemp` / `l.diveLog_edit_label_waterTemp` under the existing "Not a rule field" comment pattern.

- [ ] **Step 4: Run the tests and see them pass**

Same command. Expected: all pass. `flutter analyze` clean (any other exhaustive `BulkField` switch the compiler flags gets its entry).

- [ ] **Step 5: Commit**

`git commit -m "feat(dive-log): air and water temperature bulk fields"`

### Task 2: Service behaviour pins (undo, hand-set)

**Files:**
- Test: `test/features/dive_log/data/services/bulk_dive_edit_service_temperatures_test.dart` (new; setup copied from `bulk_dive_edit_service_hand_set_test.dart`)

**Interfaces:**
- Consumes: `BulkDiveEditService.apply(BulkEditRequest) -> Future<BulkEditSnapshot>`, `BulkDiveEditService.undo(BulkEditSnapshot)`.

No production code is expected; these pin Review Focus 3 to 5. If one fails, the fix goes in the service.

- [ ] **Step 1: Write the tests**

Seed `d1` (airTemp 18, waterTemp 24) and `d2` (airTemp 22, waterTemp 26).

- `'a bulk clear empties air temperature on every dive'`: apply `DivesCompanion(airTemp: Value(null))` to both; both rows read `airTemp == null`, `waterTemp` unchanged (24, 26).
- `'undo gives each dive its own air temperature back'`: apply the clear, `undo(snapshot)`; `d1.airTemp == 18`, `d2.airTemp == 22`.
- `'a bulk water temperature is marked hand-set'`: apply `DivesCompanion(waterTemp: Value(-2))`; `handSetFields` of both rows is `'["waterTemp"]'`; after `undo`, both are null.
- `'a bulk water temperature clear is marked hand-set'`: apply `DivesCompanion(waterTemp: Value(null))`; both rows carry `'["waterTemp"]'`.

- [ ] **Step 2: Run them**

Run: `flutter test test/features/dive_log/data/services/bulk_dive_edit_service_temperatures_test.dart`
Expected: PASS.

- [ ] **Step 3: Commit**

`git commit -m "test(dive-log): pin bulk temperature undo and hand-set marks"`

### Task 3: Form rows and save

**Files:**
- Modify: `lib/features/dive_log/presentation/pages/bulk_dive_edit_page.dart` (controllers `_airTempController`, `_waterTempController`: declared beside `_surfacePressureController`, added to the `_markDirty` listener list, disposed)
- Modify: `lib/features/dive_log/presentation/pages/bulk_dive_edit_page_form.dart` (rows)
- Modify: `lib/features/dive_log/presentation/pages/bulk_dive_edit_page_save.dart` (`_collectScalarInputs`)
- Test: `test/features/dive_log/presentation/pages/bulk_dive_edit_temperatures_test.dart` (new; harness copied from `bulk_dive_edit_cost_test.dart`)

**Interfaces:**
- Consumes: `BulkField.airTemp`, `BulkField.waterTemp`, `BulkScalarInputs.airTemp/waterTemp` (Task 1).

- [ ] **Step 1: Write the failing widget tests**

The harness takes an optional `MockSettingsNotifier` passed to `getBaseOverrides(settingsNotifier: ...)`; dives are seeded with `airTemp` 18 / 22 and `waterTemp` 24 / 26. Gate a row by its label ('Air Temp', 'Water Temp'), enter text, Save, Apply.

- `'a bulk air temperature writes to every dive'`: enter `25`; both dives `airTemp == 25`.
- `'a blank air temperature clears every dive'`: gate on, leave blank; both `airTemp == null`.
- `'a Fahrenheit diver enters air temperature in °F'`: settings `AppSettings(temperatureUnit: TemperatureUnit.fahrenheit, hasAcceptedPlanningDisclaimer: true)`; the row shows `°F`; enter `77`; both `airTemp` closeTo(25, 0.01).
- `'a negative water temperature is accepted'`: enter `-2`; no validation error; both `waterTemp == -2`.
- `'a switched-off temperature row leaves dives alone'`: gate Water Temp, enter `10`, gate it off again, gate Cost and enter `5` so there is something to save; Save, Apply; `waterTemp` still 24 / 26.

- [ ] **Step 2: Run them and see them fail**

Run: `flutter test test/features/dive_log/presentation/pages/bulk_dive_edit_temperatures_test.dart`
Expected: FAIL, no 'Air Temp' text found.

- [ ] **Step 3: Implement**

- Water Temp row: in `_buildBulkConditionsSection`, right after the `BulkField.waterType` row: `_gatedRow(BulkField.waterTemp, FormRow.text(label: context.l10n.diveLog_edit_label_waterTemp, controller: _waterTempController, suffixText: units.temperatureSymbol, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), alwaysEditing: true, inputValidator: _bulkValidator(BulkField.waterTemp)))`.
- Air Temp row: the same shape at the top of `_buildBulkWeatherSection`, with `diveLog_edit_label_airTemp` and `_airTempController`.
- The suffix is new for bulk rows (the others show none); a temperature without its unit would be ambiguous between °C and °F. The signed keyboard lets a phone type the minus sign.
- `_collectScalarInputs`: `airTemp: _savedNumber(_airTempController).map(units.temperatureToCelsius)`, same for `waterTemp`.

- [ ] **Step 4: Run the tests and see them pass**

Same command. Expected: PASS. Then `dart format .` and `flutter analyze`.

- [ ] **Step 5: Commit**

`git commit -m "feat(dive-log): air and water temperature rows in bulk edit"`
