# Trim Calculator Workbench Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rebuild the Trim Calculator's page as a full-window workbench: a pinned verdict bar, two large divers, and a side panel of typed weights, gear and rig, with one-tap fixes.

**Architecture:** The trim maths, `TrimTryoutController`, the artwork, both geometries and the drag recognisers stay. A new `TrimWorkbench` replaces `TrimTryoutView` and `TrimStartScroll`, composing a bar, a `TrimStage` and panel sections. Fixes gain a `TrimFixEdit` that both the suggestion and Apply run through, so they cannot drift.

**Tech Stack:** Flutter, Riverpod, go_router, `flutter_test`. Localisation through `lib/l10n/arb/*.arb` and `flutter gen-l10n`.

**Spec:** `docs/design/specs/2026-12-01-trim-calculator-workbench-design.md`. Read it first; this plan argues from it.

## Global Constraints

- Work in `/Users/ericgriffin/repos/submersion-app/submersion/.claude/worktrees/fix-trim-behind-figure` on branch `worktree-fix-trim-behind-figure`.
- TDD: the failing test first, in every task.
- Run only the test files a task writes or changes, by path. Never a folder, never the whole suite. The pre-push hook and CI run the rest.
- Before each commit: `dart format .` and `flutter analyze` on the touched folders.
- Colours, type, spacing and radii come from `docs/developer/ui-conventions.md`: `Theme.of(context).colorScheme` roles, `Spacing.*`, text theme styles. No colour, size or radius literals.
- Units follow the active diver's settings through `UnitFormatter`.
- Every new string goes in all twelve `lib/l10n/arb/app_*.arb` files (translated, not copied from English), then `flutter gen-l10n`. A string no longer used is deleted from all twelve.
- No file over 800 lines; 200 to 400 typical. A new widget gets its own file under `lib/features/trim_calculator/presentation/widgets/`.
- Never mutate a list or map in place; build new ones.
- No em-dashes anywhere (code, comments, docs, commits). No mention of any AI tool in commits, PR text or comments.
- Paths in tests are built with `p.join`; a test that replaces process-wide state restores it.
- Commit messages: `feat(trim-calculator): <summary>` (or `refactor`, `test`, `docs`), one commit per task.
- Do not push until Task 14.

## Review Focus

Inputs the spec implies that are most likely to bite, each pinned by a test in the task named:

1. A weight field holding text that does not parse ("", "4,", "abc") while the diver keeps typing: the model keeps the last valid weight, the diver does not jump to zero (Task 5).
2. A decimal comma locale (de, fr): "4,5" is 4.5, not 45 (Task 5).
3. Apply on a fix when the lead it would take has since been changed by hand: the popover's fixes are recomputed from the scene now, never a stale list (Task 10).
4. A rig with thirty gear items and twelve weights at 2x text on a 360 wide phone: no overflow, every row reachable (Tasks 6, 7, 11).
5. A From a dive scene whose weights are all zero or absent, and a From your gear rig with no cylinder: the page shows its empty states and the bar still works (Tasks 6, 11).

---

### Task 0: Before screenshots

The PR must show before and after. The before shots have to exist before any code changes.

**Files:**
- Create (not committed): `test/features/trim_calculator/presentation/pages/zz_before_render_test.dart`
- Output: `<scratchpad>/shots/before/` (the session's scratchpad directory, not the repo)

- [ ] **Step 1:** Write a scratch render test that pumps `TrimCalculatorPage` with the harness of `test/features/trim_calculator/presentation/pages/trim_calculator_page_test.dart` (copy its imports and `pump`), loads Roboto and MaterialIcons from the Flutter SDK's `bin/cache/artifacts/material_fonts`, wraps the page in a `RepaintBoundary`, and writes a PNG per case. Cases: From your gear and From a dive, each at 1400 by 2600 and 420 by 4200, each in light and dark (`ThemeMode`), eight images named `before-<start>-<width>-<mode>.png`. Use a rig with two weights (4 kg hip pockets split, 2 kg trim pockets left).
- [ ] **Step 2:** Run it: `SCRATCH_OUT=<scratchpad>/shots/before flutter test test/features/trim_calculator/presentation/pages/zz_before_render_test.dart`. Expected: eight PNGs written.
- [ ] **Step 3:** Open two of the PNGs and confirm they show the page, not blank frames. Delete the scratch test file. `git status` shows no new tracked file.

---

### Task 1: One edit behind each fix

**Files:**
- Modify: `lib/features/trim_calculator/domain/trim_fixes.dart`
- Test: `test/features/trim_calculator/domain/trim_fixes_test.dart`

**Interfaces:**
- Produces:

```dart
/// What a fix changes, in terms both the suggestion and Apply run.
class TrimFixEdit {
  const TrimFixEdit({this.take = const {}, this.add, this.tankShiftM = 0});
  /// Kilos taken off each lead element, by element id.
  final Map<String, double> take;
  /// Lead put down somewhere, if any.
  final ({TrimSpot spot, TrimLateral lateral, double kg})? add;
  /// Metres added to a back cylinder's slide.
  final double tankShiftM;
}

/// [scene] with [edit] made: lead taken, lead added as one element, back
/// cylinders slid, and the model's net raised by the lead that left.
TrimScene applyTrimFixEdit(TrimScene scene, TrimFixEdit edit);
```

- `TrimFix` gains `final TrimFixEdit? edit;` (null for `lighterFins` and `heavierFins`).

- [ ] **Step 1: Write the failing tests** in `trim_fixes_test.dart`, using that file's existing scene builders:

```dart
test('each fix that can be applied carries the edit that produced it', () {
  for (final scene in [feetHeavyRig, headHeavyRig, overweightRig, rollingRig]) {
    for (final fix in suggestTrimFixes(scene, pose)) {
      final isFins = fix.kind == TrimFixKind.lighterFins ||
          fix.kind == TrimFixKind.heavierFins;
      expect(fix.edit == null, isFins, reason: '${fix.kind}');
      if (fix.edit case final edit?) {
        final after = applyTrimFixEdit(scene, edit).trimIn(pose);
        expect(after.pitchKgM, closeTo(fix.result.pitchKgM, 1e-9));
        expect(after.rollKgM, closeTo(fix.result.rollKgM, 1e-9));
      }
    }
  }
});

test('less lead raises the model net by what left; a move does not', () {
  final less = fixOf(overweightRig, TrimFixKind.lessLead);
  expect(
    applyTrimFixEdit(overweightRig, less.edit!).modelNetKg,
    closeTo(overweightRig.modelNetKg + less.kg!, 1e-9),
  );
  final move = fixOf(feetHeavyRig, TrimFixKind.moveLead);
  expect(
    applyTrimFixEdit(feetHeavyRig, move.edit!).modelNetKg,
    closeTo(feetHeavyRig.modelNetKg, 1e-9),
  );
});
```

Build the four rigs so that each of `lessLead`, `tankHeight`, `moveLead` and `moveAcross` appears at least once; assert that in a setup check.

- [ ] **Step 2:** Run `flutter test test/features/trim_calculator/domain/trim_fixes_test.dart`. Expected: compile failure, `TrimFixEdit` undefined.
- [ ] **Step 3:** Implement `TrimFixEdit` and `applyTrimFixEdit`, and rewrite `_lessLead`, `_tankHeight`, `_moveLead` and `_moveAcross` so each builds its `after` scene only through `applyTrimFixEdit` and stores the edit on the fix. The net rises by `sum(take) - (add?.kg ?? 0)`. The added element keeps the ids `fix:moved` and `fix:across` the functions use today.
- [ ] **Step 4:** Run the same file. Expected: all pass, including every test that was there before.
- [ ] **Step 5:** Commit `refactor(trim-calculator): give each fix the edit that produced it`.

---

### Task 2: The controller applies fixes, knows it changed, and holds the selection

**Files:**
- Modify: `lib/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart`
- Test: `test/features/trim_calculator/presentation/widgets/trim_tryout_controller_test.dart`

**Interfaces:**
- Consumes: `TrimFixEdit`, `TrimFix.edit` (Task 1).
- Produces on `TrimTryoutController`:

```dart
/// Makes [fix]'s change to the try-out. Does nothing for a fix with no edit.
void applyFix(TrimFix fix);
/// Whether anything differs from where the try-out started.
bool get isChanged;
/// The piece picked in the panel or on a diver, by element id.
String? get selectedId;
/// Picks [id]; the same id again, or null, clears it.
void select(String? id);
```

Row rules for `applyFix` (spec, "What Apply does to the Weights rows"):
- Each `take` entry lowers the row of that id; a row at or under 1e-9 kg is removed.
- `add` goes onto the first row with the same `spot` and `lateral`; with none, a new row is appended (id `weight:new-<n>`, empty label).
- `tankShiftM` adds to the current shift through `setTankShift`.
- One `notifyListeners` per apply.

The spec's rule that an uneven Split row becomes Left and Right rows has no path today: `_moveAcross` only takes from a row already on one side. Do not write code for it.

- [ ] **Step 1: Write the failing tests:**

```dart
test('after Apply the try-out is where the fix said it would be', () {
  for (final kind in [
    TrimFixKind.lessLead, TrimFixKind.tankHeight,
    TrimFixKind.moveLead, TrimFixKind.moveAcross,
  ]) {
    final c = controllerWithFix(kind);
    final fix = c.fixes(0.5).firstWhere((f) => f.kind == kind);
    c.applyFix(fix);
    expect(c.result.pitchKgM, closeTo(fix.result.pitchKgM, 1e-6), reason: '$kind');
    expect(c.result.rollKgM, closeTo(fix.result.rollKgM, 1e-6), reason: '$kind');
  }
});

test('moved lead joins a row at the same pocket and side', () {
  // 4 kg hip pockets split and 1 kg trim pockets split, feet-heavy.
  final c = controllerWithFix(TrimFixKind.moveLead);
  final before = c.leadRows.length;
  c.applyFix(c.fixes(0.5).firstWhere((f) => f.kind == TrimFixKind.moveLead));
  expect(c.leadRows, hasLength(before));
  expect(c.leadTotalKg, closeTo(5, 1e-9));
});

test('moved lead with no row to join adds one; an emptied row goes', () { ... });
test('only less lead changes the total', () { ... });
test('a fins fix does nothing', () { ... });

test('isChanged follows every kind of edit and Reset clears it', () {
  final c = controller();
  expect(c.isChanged, isFalse);
  for (final edit in <void Function()>[
    () => c.setLeadKg(c.leadRows.first.id, 9),
    () => c.setPose(TrimPose(armReach: 1, kneeBendDeg: 0)),
    () => c.setTankShift(0.05),
    () => c.addTestItem('Reel', 0.3),
    () => c.setTimestamp(120),
    c.addLeadRow,
  ]) {
    edit();
    expect(c.isChanged, isTrue);
    c.reset();
    expect(c.isChanged, isFalse);
  }
});

test('select picks, the same id again clears, and it notifies', () { ... });
test('Reset clears the selection', () { ... });
```

- [ ] **Step 2:** Run `flutter test test/features/trim_calculator/presentation/widgets/trim_tryout_controller_test.dart`. Expected: compile failure on `applyFix`.
- [ ] **Step 3:** Implement the four members. `isChanged` compares rows with the seed (id, kg, spot, lateral, in order), and checks moves, test items, shift, pose and timestamp against their starting values. `select` does not clear the cached scene or result.
- [ ] **Step 4:** Run the file. Expected: pass.
- [ ] **Step 5:** Commit `feat(trim-calculator): apply a fix to the try-out`.

---

### Task 3: One rule for what is named, and a rear view that follows it

**Files:**
- Modify: `lib/features/trim_calculator/presentation/widgets/trim_strings.dart`, `trim_figure.dart`, `trim_behind_view.dart`
- Modify: `lib/l10n/arb/app_*.arb` (add `trim_behind_lightHidden`)
- Test: `test/features/trim_calculator/presentation/widgets/trim_behind_view_test.dart`, `trim_figure_test.dart`

**Interfaces:**
- Produces in `trim_strings.dart`:

```dart
/// In-water weight under which gear is not named on either diver.
const double kTrimNamedMinKg = 0.2;
/// Whether [e] is named on the divers: lead and test items always, a
/// cylinder always, other gear from [kTrimNamedMinKg].
bool trimIsNamed(TrimElement e);
```

- `TrimFigure.minChipKg` is removed; `TrimFigure._chipped` uses `trimIsNamed` together with its existing `showAllChips` and `floatPoint` conditions.
- `TrimBehindView` labels only marks whose element `trimIsNamed`, and shows `l10n.trim_behind_lightHidden(count)` when `count > 0`. English: `{count, plural, =1{1 light item not shown} other{{count} light items not shown}}`.
- `TrimBehindView` gains `onSelect` handling in Task 9; here a tap still cycles.

- [ ] **Step 1: Write the failing tests** in `trim_behind_view_test.dart`:

```dart
testWidgets('gear too light to roll the diver gets no label', (tester) async {
  await pump(tester, rig: [
    lead('hip-l', TrimSpot.hipPockets, TrimLateral.left, 3),
    gear('cutter', TrimSpot.chestClip, TrimLateral.left, 0.0),
    gear('torch', TrimSpot.hipPockets, TrimLateral.right, 0.05),
    gear('light', TrimSpot.hand, TrimLateral.right, 0.6),
  ]);
  final ids = painter(tester).labels.keys.map((m) => m.elementId).toSet();
  expect(ids, {'hip-l', 'light'});
  expect(find.text('2 light items not shown'), findsOneWidget);
});

testWidgets('a light lead weight is still named', (tester) async { ... 0.1 kg lead labelled ... });
testWidgets('with nothing hidden the line is absent', (tester) async { ... });
```

and in `trim_figure_test.dart` keep the existing chip-threshold tests passing against `kTrimNamedMinKg`.

- [ ] **Step 2:** Run both files. Expected: the new tests fail (four labels, no line).
- [ ] **Step 3:** Implement. Add the string to all twelve arb files and run `flutter gen-l10n`.
- [ ] **Step 4:** Run both files. Expected: pass.
- [ ] **Step 5:** Commit `feat(trim-calculator): name only what can roll the diver from behind`.

---

### Task 4: Dark gear shows on a dark tile

**Files:**
- Modify: `lib/features/trim_calculator/presentation/widgets/trim_figure_painter.dart`
- Test: `test/features/trim_calculator/presentation/widgets/trim_figure_test.dart`

**Interfaces:**
- Consumes: `FigurePalette.needsRim(int color)` and `FigurePalette.rim` (existing, `lib/features/equipment/figure/domain/figure_palette.dart`).
- Produces: `TrimFigurePainter` strokes each gear path whose fill `palette.needsRim` with `palette.rim` before filling it, as `DiverFigurePainter` does (`rimWidth` 1.5, stroke width `rimWidth * 2 / scale`). Body pieces are never rimmed.

- [ ] **Step 1: Write the failing test.** Follow the approach of `test/features/equipment/figure/presentation/diver_figure_painter_test.dart` for observing a rim (read it first; reuse its helper if it has one):

```dart
test('a piece that blends into a dark tile is edged with the rim', () {
  final palette = figurePaletteFor(ThemeData.dark().colorScheme);
  expect(palette.needsRim(palette.gearDark), isTrue);
  final strokes = paintAndCollectStrokes(scene: rigWithBackplate, palette: palette);
  expect(strokes.where((p) => p.color == Color(palette.rim)), isNotEmpty);
});

test('nothing is edged when every fill reads on the tile', () { ... light scheme, gearDark only ... });
test('the body is never edged', () { ... });
```

- [ ] **Step 2:** Run `flutter test test/features/trim_calculator/presentation/widgets/trim_figure_test.dart`. Expected: the first test fails, no rim strokes.
- [ ] **Step 3:** Implement in the painter's piece loop.
- [ ] **Step 4:** Run the file. Expected: pass.
- [ ] **Step 5:** Commit `fix(trim-calculator): edge gear that blends into the tile`.

---

### Task 5: A weight you can type

**Files:**
- Create: `lib/features/trim_calculator/presentation/widgets/trim_weight_field.dart`
- Test: `test/features/trim_calculator/presentation/widgets/trim_weight_field_test.dart`

**Interfaces:**
- Produces:

```dart
/// A short field for one weight in the diver's unit (spec, "The weight field").
class TrimWeightField extends StatefulWidget {
  const TrimWeightField({
    super.key,
    required this.kg,
    required this.units,
    required this.onChanged,
    this.label,
  });
  final double kg;
  final UnitFormatter units;
  /// Called with kilograms on every valid keystroke.
  final ValueChanged<double> onChanged;
  final String? label;
  static const double maxKg = 50;
  static const double width = 96;
}
```

Built on the repo's `NumberField` (`lib/shared/widgets/forms/number_field.dart`) with `suffixText: units.weightSymbol` and `textAlign: TextAlign.end`.

- [ ] **Step 1: Write the failing tests:**

```dart
testWidgets('shows the weight to one decimal in the diver unit', ...);   // 2.0 kg -> "2.0"; pounds -> "4.4"
testWidgets('every valid keystroke reports kilograms', ...);            // type "4.5" in lbs -> onChanged(closeTo(2.041, 1e-3))
testWidgets('a decimal comma is read in a comma locale', ...);          // de: "4,5" -> 4.5
testWidgets('text that does not parse reports nothing and marks an error', ...); // "", "abc"
testWidgets('leaving the field restores the last valid text', ...);
testWidgets('a negative or over 50 kg entry is refused', ...);          // 51 kg, 111 lbs
testWidgets('a new kg from outside updates the text', ...);             // rebuild with kg: 3 -> "3.0"
testWidgets('typing is not overwritten while the text already means that weight', ...); // focused, "4." with kg 4 stays "4."
testWidgets('it is no wider than its width', ...);                      // tester.getSize(...).width <= TrimWeightField.width
```

- [ ] **Step 2:** Run `flutter test test/features/trim_calculator/presentation/widgets/trim_weight_field_test.dart`. Expected: compile failure.
- [ ] **Step 3:** Implement. Convert with `units.convertWeight` and its inverse; compare the parsed text with `kg` at 0.05 of the shown unit to decide whether an outside change replaces the text.
- [ ] **Step 4:** Run the file. Expected: pass.
- [ ] **Step 5:** Commit `feat(trim-calculator): a typed weight field`.

---

### Task 6: The Weights section

**Files:**
- Create: `lib/features/trim_calculator/presentation/widgets/trim_weights_section.dart`, `trim_side_switch.dart`
- Modify: `lib/l10n/arb/app_*.arb`
- Test: `test/features/trim_calculator/presentation/widgets/trim_weights_section_test.dart`

**Interfaces:**
- Consumes: `TrimWeightField` (Task 5); `TrimTryoutController.select`, `selectedId` (Task 2); `kTrimLeadSpots` (move it here from `trim_lead_card.dart`).
- Produces:

```dart
/// Left | Split | Right, or Left | Right when [canSplit] is false.
class TrimSideSwitch extends StatelessWidget {
  const TrimSideSwitch({super.key, required this.value, required this.onChanged, this.canSplit = true});
  final TrimLateral? value;            // null: none chosen yet
  final ValueChanged<TrimLateral> onChanged;
  final bool canSplit;
}

class TrimWeightsSection extends StatelessWidget {
  const TrimWeightsSection({super.key, required this.controller, required this.units, this.suggestedKg});
  static ValueKey<String> rowKey(String id);     // 'trim-weight-<id>'
  static ValueKey<String> fieldKey(String id);
  static ValueKey<String> spotKey(String id);
  static ValueKey<String> sideKey(String id);
  static ValueKey<String> removeKey(String id);
  static const addKey = ValueKey('trim-weight-add');
}
```

Strings: `trim_lead_title` becomes "Weights"; `trim_lead_splitEvenly` becomes "Split"; add `trim_weights_none` ("No weights yet."). Keep `trim_lead_total`, `trim_lead_need`, `trim_lead_weight`, `trim_lead_carriedIn`, `trim_lead_side`, `trim_lead_add`, `trim_lead_remove`.

Layout: a plain heading row (title, total), the suggested line when `suggestedKg != null`, then rows. A row is two lines: name (ellipsis, `Tooltip` with the full name), `TrimWeightField`, remove; then Carried in (`TrimFitDropdown<TrimSpot>`) and, for a sided pocket, `TrimSideSwitch`. Each control carries its label. Tapping a row's name line calls `controller.select(row.id)`; the selected row has a `secondaryContainer` wash.

- [ ] **Step 1: Write the failing tests:**

```dart
testWidgets('each weight is a field, with no plus or minus buttons', (tester) async {
  await pump(tester);
  expect(find.byType(TrimWeightField), findsNWidgets(2));
  expect(find.byIcon(Icons.add), findsOneWidget);       // Add a weight only
  expect(find.byIcon(Icons.remove), findsNothing);
});
testWidgets('typing a weight changes the row and the total', ...);
testWidgets('the section is called Weights and gives the total', ...);   // find.text('Weights')
testWidgets('the suggested total shows From your gear only', ...);
testWidgets('Side offers Left, Split and Right, only for a pocket with sides', ...);
testWidgets('choosing a pocket without sides hides Side', ...);
testWidgets('tapping a row selects it; again clears it', ...);
testWidgets('with no weights it says so above Add a weight', ...);
testWidgets('twelve weights with long names at 2x text in 328 wide do not overflow', ...);
testWidgets('each control has its label', ...);                          // 'Weight', 'Carried in', 'Side'
```

- [ ] **Step 2:** Run `flutter test test/features/trim_calculator/presentation/widgets/trim_weights_section_test.dart`. Expected: compile failure.
- [ ] **Step 3:** Implement both widgets; update the strings in all twelve arb files; `flutter gen-l10n`.
- [ ] **Step 4:** Run the file. Expected: pass.
- [ ] **Step 5:** Commit `feat(trim-calculator): the Weights section`.

---

### Task 7: The Gear section

**Files:**
- Create: `lib/features/trim_calculator/presentation/widgets/trim_gear_section.dart`
- Modify: `lib/features/trim_calculator/presentation/widgets/trim_test_item_form.dart`, `lib/l10n/arb/app_*.arb`
- Test: `test/features/trim_calculator/presentation/widgets/trim_gear_section_test.dart`, `trim_gear_card_test.dart` (delete in Task 12)

**Interfaces:**
- Consumes: `trimIsNamed` (Task 3), `TrimSideSwitch` and `TrimWeightField` (Tasks 5, 6), `controller.select`.
- Produces:

```dart
class TrimGearSection extends StatefulWidget {
  const TrimGearSection({super.key, required this.controller, required this.units});
  static ValueKey<String> rowKey(String id);    // 'trim-gear-<id>'
  static ValueKey<String> sideKey(String id);
  static ValueKey<String> spotKey(String id);
  static ValueKey<String> removeKey(String id);
  static const lightKey = ValueKey('trim-gear-light');
  static const tryKey = ValueKey('trim-gear-try');
}
```

Strings: `trim_gear_title` becomes "Gear"; add `trim_gear_light` (`{count, plural, =1{1 more light item} other{{count} more light items}}`) and `trim_gear_try` ("Try an item"). `TrimTestItemForm` becomes one line: a name field that expands and a `TrimWeightField`-width weight field, shown when Try an item is tapped.

Rows: every scene element that is not a weight row. A long name ends in an ellipsis with the full name as a tooltip, and the selected row has the same wash as a selected weight. Named ones (`trimIsNamed`) first, in scene order; the rest behind one collapsed row that opens in place (state held in the widget). Line 1: name, and `trim_weights_sinks` or `trim_weights_floats`. Line 2: where it is worn; `TrimSideSwitch(canSplit: false)` for gear on a sided spot (not cylinders); Carried in, Side (`canSplit: true`) and remove for a test item.

- [ ] **Step 1: Write the failing tests:**

```dart
testWidgets('gear says whether it sinks or floats, and by how much', ...);
testWidgets('gear on a pocket with sides swaps Left and Right, never Split', ...);
testWidgets('a cylinder shows where it is, with no controls', ...);
testWidgets('light items sit behind one row that opens in place', (tester) async {
  await pump(tester, rig: [named(2), light(6)]);
  expect(find.text('6 more light items'), findsOneWidget);
  expect(find.byKey(TrimGearSection.rowKey('light-0')), findsNothing);
  await tester.tap(find.byKey(TrimGearSection.lightKey));
  await tester.pump();
  expect(find.byKey(TrimGearSection.rowKey('light-0')), findsOneWidget);
});
testWidgets('Try an item adds a test item that can move, take a side and be removed', ...);
testWidgets('tapping a row selects that piece', ...);
testWidgets('thirty items with long names at 2x text in 328 wide do not overflow', ...);
```

- [ ] **Step 2:** Run the new file. Expected: compile failure.
- [ ] **Step 3:** Implement; strings in all twelve arb files; `flutter gen-l10n`.
- [ ] **Step 4:** Run the new file and `trim_tryout_view_test.dart` is left alone until Task 11. Expected: the new file passes.
- [ ] **Step 5:** Commit `feat(trim-calculator): the Gear section`.

---

### Task 8: A compact rig block

**Files:**
- Modify: `lib/features/weight_planner/presentation/widgets/rig_composer.dart`, `plan_rig_editor.dart`
- Create: `lib/features/weight_planner/presentation/widgets/plan_rig_profile_fields.dart`
- Delete: `lib/features/weight_planner/presentation/widgets/plan_rig_profile_sliders.dart` (and its export from `plan_rig_editor.dart`)
- Test: `test/features/weight_planner/presentation/widgets/rig_composer_test.dart` (create if absent), `plan_rig_profile_fields_test.dart`; update any test that names `PlanRigProfileSliders`

**Interfaces:**
- Produces:

```dart
// RigComposer
const RigComposer({..., this.framed = true});
/// False drops the Card and its padding, for a host that supplies its own.
final bool framed;
static const double bodyFieldWidth = 112;

// PlanRigEditor
const PlanRigEditor({super.key, this.showProfile = false, this.framed = true});

/// Depth and bottom time as two short typed fields.
class PlanRigProfileFields extends ConsumerStatefulWidget {
  const PlanRigProfileFields({super.key});
  static const depthKey = ValueKey('plan-rig-depth');
  static const bottomKey = ValueKey('plan-rig-bottom');
}
```

- Body weight, height (cm, or ft and in) and body fat sit in one `Wrap`, each `SizedBox(width: RigComposer.bodyFieldWidth)`, in both the Weight Calculator and the Trim Calculator. Their labels, units, the save-to-profile button, the body fat estimate and the BMI line stay.
- Each cylinder dropdown is as wide as its content (`isExpanded: false` inside a `Flexible`), not the row.
- `PlanRigProfileFields`: depth in the diver's unit, bounds 5 to 60 m (shown converted); bottom time 5 to 90 min, integer. A value outside the bounds marks the field and is not sent; a valid one calls `setMaxDepth` or `setBottomMinutes` on `planRigNotifierProvider.notifier`.

- [ ] **Step 1: Write the failing tests:**

```dart
testWidgets('body weight, height and body fat are short fields on one line', (tester) async {
  await pump(tester, width: 600);
  for (final label in ['Body Weight (optional)', 'Height (optional)', 'Body fat (%)']) {
    expect(tester.getSize(fieldWith(label)).width, lessThanOrEqualTo(RigComposer.bodyFieldWidth));
  }
  expect(tester.getTopLeft(fieldWith('Body Weight (optional)')).dy,
      tester.getTopLeft(fieldWith('Body fat (%)')).dy);
});
testWidgets('at 320 wide the body fields wrap without overflow', ...);
testWidgets('unframed, it draws no Card', ...);
testWidgets('a cylinder dropdown is no wider than its longest choice needs', ...);

// plan_rig_profile_fields_test.dart
testWidgets('typing a depth in feet sets the rig in metres', ...);   // "60" ft -> closeTo(18.29, 0.01)
testWidgets('a depth outside 5 to 60 m is marked and not sent', ...);
testWidgets('typing minutes sets the bottom time', ...);
testWidgets('a rig changed elsewhere updates the fields', ...);
```

- [ ] **Step 2:** Run both files. Expected: failures on width and on the missing class.
- [ ] **Step 3:** Implement. Replace `PlanRigProfileSliders` with `PlanRigProfileFields` where `showProfile` is true.
- [ ] **Step 4:** Run both files, plus `test/features/trim_calculator/presentation/pages/trim_calculator_page_test.dart` (it touches the depth and time controls; update its finders to the new keys). Expected: pass.
- [ ] **Step 5:** Commit `feat(weight-planner): short rig fields, typed depth and time`.

---

### Task 9: The stage

**Files:**
- Create: `lib/features/trim_calculator/presentation/widgets/trim_stage.dart`, `trim_stage_tile.dart`
- Modify: `trim_figure.dart`, `trim_behind_view.dart`, `trim_tryout_sliders.dart`, `lib/l10n/arb/app_*.arb`
- Test: `test/features/trim_calculator/presentation/widgets/trim_stage_test.dart`; update `trim_behind_view_test.dart`

**Interfaces:**
- Consumes: `controller.select`, `selectedId` (Task 2); `trimIsNamed` (Task 3).
- Produces:

```dart
/// The two divers, their gauges, the sliders and the try-out line.
class TrimStage extends StatefulWidget {
  const TrimStage({
    super.key,
    required this.controller,
    required this.moments,
    required this.units,
    this.stacked = false,       // phone: side view, Arms and Knees, rear view, the rest
    this.showSliders = true,    // false when a host pins only the tiles
    this.maxTileHeight = 520,
  });
  static const sideTileKey = ValueKey('trim-stage-side');
  static const rearTileKey = ValueKey('trim-stage-rear');
  static const double minTileHeight = 240;
  static const int sideFlex = 3;
  static const int rearFlex = 2;
}

/// The slider strip on its own, for a host that scrolls it apart from the tiles.
class TrimStageSliders extends StatelessWidget { ... same controller, moments, units ... }
```

- `TrimFigure.maxFigureHeight` default becomes `double.infinity`; `TrimStage` passes the tile's limit. The dive detail card does not use `TrimFigure` (confirm with a grep before changing the default).
- `TrimBehindView` loses its own title, gauge and hint (the tile supplies caption and gauge) and gains `final String? selectedElementId; final ValueChanged<String>? onSelect;`. Its width is whatever it is given.
- A tap (finger lifted within `kTouchSlop`) on a side-view chip or a rear-view mark calls `controller.select(id)`. It no longer calls `cycleSide`. Drags are unchanged.
- The drag code now in `_TrimTryoutViewState` (`_chipAt`, `_drop`, `_dragTargetAnchor`, `_dragGhostRect`, `_sideView`) moves into `TrimStage`.
- A tile: caption (`trim_stage_side` "From the side", existing `trim_behind_title`), the diver, its gauge (`TrimGauge.pitch`, `TrimGauge.roll`) under it, on `colorScheme.surfaceContainer`.
- Tile height: the diver's own height at the tile's width, clamped to `minTileHeight` and `maxTileHeight`; both tiles share the taller.
- Sliders: Arms and Knees under the side tile, Cylinder height under the rear tile when `controller.hasBackTank`, Time under both. At the opening moment the time value ends with `trim_stage_atStop` ("safety stop").
- Try-out line: `trim_stage_tryout` ("Try-out: nothing is saved."). Delete `trim_tryout_hint` and `trim_behind_hint`.

- [ ] **Step 1: Write the failing tests:**

```dart
testWidgets('the side tile is three parts wide to the rear tile two', ...);
testWidgets('at a stage 842 wide the side diver is at least 240 tall and the rear tile at least 300 wide', ...);
testWidgets('at a stage 1292 wide the side diver is at least 375 tall and the rear tile at least 480 wide', ...);
test('every pose at full tilt, with the largest hand-held piece, stays inside the viewport', () {
  // armReach 0, 0.5, 1 by kneeBendDeg 0, 90 by tilt -kMaxTiltDeg, 0, kMaxTiltDeg:
  // the crown, hand, ankle and fin tip, and the bounds of every artwork
  // piece on its segment, map inside TrimFigureGeometry.viewport.
});
testWidgets('a tile is no taller than its diver needs', ...);                        // tile height <= figure height + caption + gauge + padding
testWidgets('each tile carries its own gauge', ...);                                 // one TrimGauge inside each tile key
testWidgets('Arms and Knees sit under the side tile, Cylinder height under the rear', ...);
testWidgets('stacked, the order is side view, Arms and Knees, rear view, Cylinder and Time', ...);
testWidgets('tapping a chip selects the piece and leaves its side alone', (tester) async {
  await pump(tester);
  final before = sideOf('hip');
  await tester.tapAt(chipCentre(tester, 'hip'));
  await tester.pump();
  expect(controller.selectedId, 'hip');
  expect(sideOf('hip'), before);
});
testWidgets('tapping a rear mark selects the piece', ...);
testWidgets('tapping empty stage clears the selection', ...);
testWidgets('dragging a chip to another pocket still moves it', ...);
testWidgets('dragging a mark across the spine still changes its side', ...);
testWidgets('the selected piece is highlighted on both divers', ...);                // painter.selectedElementId on each
testWidgets('the time value says safety stop at the opening moment', ...);
testWidgets('it says nothing is saved', ...);
```

- [ ] **Step 2:** Run `flutter test test/features/trim_calculator/presentation/widgets/trim_stage_test.dart`. Expected: compile failure.
- [ ] **Step 3:** Implement; strings in all twelve arb files; `flutter gen-l10n`. Update `trim_behind_view_test.dart` for the removed title, gauge and hint and for tap-to-select.
- [ ] **Step 3b:** With the viewport test passing against today's `Rect.fromLTRB(-130, -40, 420, 240)`, measure the reach it checks (print the bounds once) and tighten `TrimFigureGeometry.viewport` to that reach plus 8 units a side, keeping it fixed. The test must still pass, and the two size tests should now clear their floors with room. Record the old and new viewport in the commit message. If the measured reach leaves under 5 percent to gain, leave the viewport alone and say so.
- [ ] **Step 4:** Run `trim_stage_test.dart`, `trim_behind_view_test.dart` and `trim_figure_test.dart`. Expected: pass.
- [ ] **Step 5:** Commit `feat(trim-calculator): the stage, two divers you can pick from`.

---

### Task 10: Level me

**Files:**
- Create: `lib/features/trim_calculator/presentation/widgets/trim_level_me.dart`
- Modify: `trim_fixes_list.dart` (becomes the list inside the popover), `lib/l10n/arb/app_*.arb`
- Test: `test/features/trim_calculator/presentation/widgets/trim_level_me_test.dart`; update `trim_fixes_list_test.dart`

**Interfaces:**
- Consumes: `controller.applyFix` (Task 2), `controller.fixes(step)`, `trimFixText`, `trimVerdictLine`.
- Produces:

```dart
/// The bar's Level me control and the fixes it opens.
class TrimLevelMe extends StatelessWidget {
  const TrimLevelMe({super.key, required this.controller, required this.units});
  static const buttonKey = ValueKey('trim-level-me');
  static ValueKey<int> applyKey(int index);     // 'trim-fix-apply-<index>'
  /// Under this width the fixes open as a bottom sheet.
  static const double sheetBelow = 600;
}
```

- The button: `FilledButton` with `trim_level_button` (`{count, plural, =1{Level me: 1 fix} other{Level me: {count} fixes}}`) when there are fixes. With none and both verdicts level: a non-button `trim_level_isLevel` ("Level") with a check icon. With none and not level: `trim_level_noFix` ("Nothing simple would level you").
- Opens a `MenuAnchor` or popup from 600 wide, `showModalBottomSheet` under it. The content listens to the controller, so it is rebuilt from `controller.fixes(...)` after every change.
- Header: `trimVerdictLine(result)` and the existing `trim_tryout_moments` line (the `_formatMoment` helper moves here from `trim_tryout_view.dart`).
- Each fix: icon, `trimFixText`, `trim_fix_then`, and Apply (`trim_fix_apply` "Apply") when `fix.edit != null`.
- `TrimFixesList` loses `framed`; it takes `onApply`.

- [ ] **Step 1: Write the failing tests:**

```dart
testWidgets('the button counts the fixes', ...);                          // 'Level me: 2 fixes'
testWidgets('level with no fix, it says Level and is not a button', ...);
testWidgets('Apply makes the fix and the list is worked out again', (tester) async {
  await pump(tester, feetHeavy);
  await tester.tap(find.byKey(TrimLevelMe.buttonKey));
  await tester.pumpAndSettle();
  final promised = controller.fixes(0.5).first.result;
  await tester.tap(find.byKey(TrimLevelMe.applyKey(0)));
  await tester.pumpAndSettle();
  expect(controller.result.pitchKgM, closeTo(promised.pitchKgM, 1e-6));
  expect(find.text(textOf(promisedFix)), findsNothing);
});
testWidgets('a weight changed by hand while it is open changes the fixes shown', ...);
testWidgets('a fins fix is advice, with no Apply', ...);
testWidgets('with nothing left it says the diver is level', ...);
testWidgets('the header gives the verdict and the moments in the diver unit', ...);
testWidgets('under 600 wide it opens as a bottom sheet', ...);
```

- [ ] **Step 2:** Run `flutter test test/features/trim_calculator/presentation/widgets/trim_level_me_test.dart`. Expected: compile failure.
- [ ] **Step 3:** Implement; strings in all twelve arb files; `flutter gen-l10n`.
- [ ] **Step 4:** Run that file and `trim_fixes_list_test.dart`. Expected: pass.
- [ ] **Step 5:** Commit `feat(trim-calculator): Level me, with Apply`.

---

### Task 11: The workbench: bar, panel and three layouts

**Files:**
- Create: `lib/features/trim_calculator/presentation/widgets/trim_workbench.dart`, `trim_workbench_bar.dart`
- Modify: `trim_gear_start.dart`, `trim_dive_start.dart`, `lib/features/trim_calculator/presentation/pages/trim_calculator_page.dart`, `lib/l10n/arb/app_*.arb`
- Test: `test/features/trim_calculator/presentation/widgets/trim_workbench_test.dart`; update `test/features/trim_calculator/presentation/pages/trim_calculator_page_test.dart`

**Interfaces:**
- Consumes: `TrimStage`, `TrimStageSliders` (Task 9); `TrimWeightsSection`, `TrimGearSection` (Tasks 6, 7); `TrimLevelMe` (Task 10); `PlanRigEditor(showProfile: true, framed: false)` (Task 8); `controller.isChanged` (Task 2).
- Produces:

```dart
class TrimWorkbench extends StatelessWidget {
  const TrimWorkbench({
    super.key,
    required this.startSwitch,     // the page's From your gear | From a dive control
    required this.units,
    this.controller,               // null until there is a scene
    this.moments = const [],
    this.suggestedLeadKg,
    this.header,                   // From a dive: the dive and Change dive
    this.rig,                      // From your gear: the rig editor
    this.placeholder,              // shown in the stage's place while controller is null
  });
  static const double wideFrom = 1100;
  static const double mediumFrom = 600;
  static const double panelWidth = 360;
  static const panelKey = ValueKey('trim-workbench-panel');
  static const stageKey = ValueKey('trim-workbench-stage');
  static const resetKey = ValueKey('trim-calculator-reset');
}

class TrimWorkbenchBar extends StatelessWidget {
  const TrimWorkbenchBar({super.key, required this.startSwitch, this.header, this.controller, required this.units});
}
```

- The bar is outside every scroll view: start switch, `header`, the verdict (`trimVerdictLine`), `TrimLevelMe`, Reset (enabled only when `controller.isChanged`) with `trim_bar_changed` ("Changed") beside it. It wraps to two rows when narrow.
- Wide (`>= wideFrom`): `Row` of an `Expanded` left column (the stage, in its own `SingleChildScrollView`) and a `SizedBox(width: panelWidth)` panel in its own `SingleChildScrollView`. Panel sections in order: `rig`, Weights, Gear, with a `Divider` between.
- The Rig section's heading is `trim_rig_title` changed to "Rig", with the existing `trim_rig_checkedAt` line under it.
- Medium (`mediumFrom` to `wideFrom`): the bar and `TrimStage(showSliders: false, maxTileHeight: 0.4 * height)` pinned; below, one scroll view with `TrimStageSliders`, then the sections, Weights and Gear side by side from 640.
- Phone (`< mediumFrom`): the bar pinned; one scroll view: `TrimStage(stacked: true)`, then `rig`, Weights, Gear.
- No `ConstrainedBox` with a maximum width anywhere. `kTrimCalculatorMaxContentWidth`, `TrimStartScroll` and `TrimCalculatorPage.maxContentWidth` go.
- In the wide layout, when `controller.selectedId` changes to a row's id, the panel scrolls it into view (`Scrollable.ensureVisible` on the row's key). In the other layouts nothing scrolls.
- `TrimGearStart` and `TrimDiveStart` build a `TrimWorkbench`. Their loading, error, missing-dive, cannot-model and need-a-cylinder messages become `placeholder`, with the wording they have today. From a dive, `header` is the dive's number and site, place, date and entry time (`_DiveHeader`'s content, without its card) and Change dive.
- `TrimCalculatorPage` passes its `SegmentedButton` down as `startSwitch` (through each start) and no longer lays it out itself.

- [ ] **Step 1: Write the failing tests:**

```dart
testWidgets('wide: the panel sits beside the stage and scrolls on its own', (tester) async {
  await pump(tester, size: const Size(1400, 800), rig: longRig);
  final stageTop = tester.getTopLeft(find.byKey(TrimWorkbench.stageKey)).dy;
  expect(tester.getTopLeft(find.byKey(TrimWorkbench.panelKey)).dx,
      greaterThan(tester.getTopRight(find.byKey(TrimWorkbench.stageKey)).dx - 1));
  await tester.drag(find.byKey(TrimWorkbench.panelKey), const Offset(0, -400));
  await tester.pump();
  expect(tester.getTopLeft(find.byKey(TrimWorkbench.stageKey)).dy, stageTop);
});
testWidgets('the page uses the whole width at 2400', ...);              // stage left edge + panel right edge span the window less padding
testWidgets('medium: the divers stay put while the sections scroll', ...);  // 800 by 900
testWidgets('medium: the pinned tiles take at most two fifths of the height', ...);
testWidgets('phone: one scroll, side view, Arms, rear view, then Weights and Gear', ...);  // 390 by 844
testWidgets('the bar stays put in every layout', ...);
testWidgets('the bar gives the verdict in words', ...);
testWidgets('Reset is off until something changes, then Changed shows', ...);
testWidgets('From a dive, Reset puts back the logged weights', ...);
testWidgets('picking a chip scrolls the wide panel to its row; on a phone nothing scrolls', ...);
testWidgets('with no scene the placeholder shows and the rig and bar still work', ...);
testWidgets('a scene with no weights and no gear shows its empty sections', ...);
testWidgets('thirty gear items and twelve weights at 2x text, 360 wide, no overflow', ...);
```

In `trim_calculator_page_test.dart`: replace the finders for the removed cards, steppers and section titles; keep every behaviour test (opens on the dive handed in, Change dive, error and missing-dive messages, each start keeps its edits, focus stays out of the hidden start).

- [ ] **Step 2:** Run `flutter test test/features/trim_calculator/presentation/widgets/trim_workbench_test.dart`. Expected: compile failure.
- [ ] **Step 3:** Implement; strings in all twelve arb files; `flutter gen-l10n`.
- [ ] **Step 4:** Run `trim_workbench_test.dart` and `trim_calculator_page_test.dart`. Expected: pass.
- [ ] **Step 5:** Commit `feat(trim-calculator): the workbench layout`.

---

### Task 12: Remove what the workbench replaced

**Files:**
- Delete: `trim_tryout_view.dart`, `trim_lead_card.dart`, `trim_gear_card.dart`, `trim_section_card.dart` under `lib/features/trim_calculator/presentation/widgets/`, and their tests (`trim_tryout_view_test.dart`, `trim_lead_card_test.dart`, `trim_gear_card_test.dart`)
- Modify: `lib/l10n/arb/app_*.arb`, `trim_tryout_controller.dart`

- [ ] **Step 1:** Before deleting each test file, list its test names and confirm each behaviour is asserted in a Task 6, 7, 9 or 11 test; add any that is not.
- [ ] **Step 2:** Delete the files. Remove `cycleSide` from the controller if nothing calls it (and its tests). `TrimMoment` moves to `trim_stage.dart` if it lived in `trim_tryout_view.dart`.
- [ ] **Step 3:** Delete from all twelve arb files every `trim_` key the code no longer reads (find them with `grep -rn "l10n\.<key>" lib` for each key in `app_en.arb` that starts `trim_`): at least `trim_section_diver`, `trim_section_trim`, `trim_tryout_hint`, `trim_behind_hint`, `trim_rig_title` if unused. Run `flutter gen-l10n`.
- [ ] **Step 4:** Run `flutter analyze`. Expected: no issues. Run the test files of Tasks 2, 6, 7, 9, 10 and 11 by path. Expected: pass.
- [ ] **Step 5:** Commit `refactor(trim-calculator): remove the card layout`.

---

### Task 13: Open as a full-window page

**Files:**
- Modify: `lib/features/planning/presentation/planning_tools.dart`, `lib/features/planning/presentation/pages/planning_page.dart`, `lib/features/trim_calculator/presentation/pages/trim_calculator_page.dart`
- Test: `test/features/planning/planning_page_test.dart`, `test/features/trim_calculator/presentation/pages/trim_calculator_page_test.dart`, `test/features/trim_calculator/presentation/trim_calculator_navigation_test.dart`

**Interfaces:**
- The Trim Calculator's `PlanningTool` gets `presentation: PlanningToolPresentation.pushedPage`.
- `PlanningPage._buildTool` drops its `kTrimCalculatorToolId` case, with a comment like the Gas Calculators one.
- `TrimCalculatorPage` loses `embedded` and its `PlanningToolPane` branch; it is always a `Scaffold` with an `AppBar`.

- [ ] **Step 1: Write the failing tests:**

```dart
// planning_page_test.dart
testWidgets('in split view, choosing the Trim Calculator leaves the hub for its own page', (tester) async {
  await pumpPlanning(tester, size: const Size(1500, 900));
  await tester.tap(find.text('Trim Calculator'));
  await tester.pumpAndSettle();
  expect(find.byType(TrimCalculatorPage), findsOneWidget);
  expect(find.byType(PlanningListContent), findsNothing);
  expect(find.byType(BackButton), findsOneWidget);
});
test('the Trim Calculator is a full-page tool', () { ... tool.isFullPage ... });
```

Follow how that file already tests the Dive Planner's `pushedPage` behaviour. In `trim_calculator_page_test.dart`, delete 'embedded, it wears the Planning pane header' and the `embedded` parameter of `pump`.

- [ ] **Step 2:** Run `planning_page_test.dart`. Expected: the new tests fail (the tool loads in the pane).
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the three test files, and `test/features/dive_log/presentation/widgets/dive_detail/dive_weights_buoyancy_card_test.dart` (its Check trim link). Expected: pass.
- [ ] **Step 5:** Commit `feat(planning): open the Trim Calculator full window`.

---

### Task 14: Check both ends, record it, and update the PR

**Files:**
- Modify: `docs/design/specs/2026-12-01-trim-calculator-workbench-design.md` (add "As built")
- Scratch (not committed): an after render test like Task 0's

- [ ] **Step 1:** Render after shots with Task 0's cases (same names with `after-`), plus: a wide window at 1250 and 1700, the Level me popover open, a rig of twelve weights and thirty gear items on a 390 wide phone at 2x text, and a right-to-left locale (ar) at 1400. Open every image. Fix anything that overflows, overlaps, or is unreadable in dark mode, with a failing test first.
- [ ] **Step 2:** Run the app (`flutter run -d macos`) and work the page by hand on a real logged dive: type weights, drag on both divers, select from each side, apply each kind of fix, Reset, switch starts, resize the window through all three layouts. Note anything a render cannot show (drag feel, scroll-to-row, focus order).
- [ ] **Step 3:** Add an "As built" section to the spec listing every call made while building that the spec did not settle, for Eric to check.
- [ ] **Step 4:** `dart format .`, `flutter analyze` (whole repo). Expected: no changes, no issues. Commit `docs(trim-calculator): the workbench as built`.
- [ ] **Step 5:** Open the redesign issue (`gh issue create`, title "Trim Calculator: rebuild the page as a workbench", body from the spec's Why and Goals; labels `enhancement`, `user interface`, `planner`). Set its tracker fields the way the project's `build-feature` skill does, release v1.8.7.
- [ ] **Step 6:** Push. Retitle PR #5250 `feat(trim-calculator): rebuild the page as a workbench`, and rewrite its description from the repo template: `Closes #5249`, `Closes #<new issue>`, the summary, the changes, the test plan, the Browser box, and the screenshots.
- [ ] **Step 7:** Attach the before and after shots through the project's secret gist (the steps in the user's global instructions: find or create the `PR screenshots: submersion-app/submersion` gist, check its size, add the images as `5250-<nn>-<screen>-<state>.png`, push, embed raw URLs pinned to the gist commit).
- [ ] **Step 8:** Call `mcp__ccd_pr__get_status` and report the PR's state. Do not poll CI.
