# Trim Calculator: two starts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, in this session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rebuild the Trim Calculator as one page with two starts (From your gear, From a dive), labelled lead rows, a rear silhouette, a gauge under each view, and a rig shared with the Weight Calculator.

**Architecture:** The Weight Calculator's rig moves out of its page into a Riverpod notifier, edited by one `PlanRigEditor` that both pages host. From your gear turns that rig into a planned `Dive` plus a buoyancy outcome, so the existing `TrimSceneBase` builds its scene; From a dive keeps today's path. The try-out controller gains lead rows (the calculator's own copy of the lead) and the gear rules; the page shows them as cards.

**Tech Stack:** Flutter, Riverpod (`lib/core/providers/provider.dart`), the buoyancy twin (`lib/core/buoyancy/`), the trim model (`lib/core/buoyancy/trim/`).

**Spec:** `docs/design/specs/2026-11-29-trim-calculator-two-starts-design.md`

## Global Constraints

- Every string in all 12 ARB files (`lib/l10n/arb/app_*.arb`); English only while tasks are local, all 12 before the first push (Task 9).
- Units follow the diver's settings; lead steps 0.5 kg, or 1 lb (`trimLeadStepKg(units)`).
- Colours from `Theme.of(context).colorScheme` roles; padding, gaps and radii from `Spacing` and `Radii` (`lib/core/theme/spacing.dart`).
- No file over 800 lines; new widgets in their own files.
- No em-dashes in code, comments, strings or docs.
- TDD; run only the test files a task writes or changes, by path.
- No code-review rounds (instruction of 2026-11-28).

## Review Focus

1. From your gear with no cylinder in the rig: the page shows "Add a cylinder to see your trim" and no figure, never an error. (Task 5)
2. Every lead row at 0, or none at all: the verdict still shows (a light diver), no division by zero. (Task 3)
3. A diver who weighs in pounds: steppers move a whole pound and every amount reads in lb. (Task 6)
4. A dive with built-in ballast (a weighted backplate) and legacy `weightAmount`: the ballast is listed under Gear on this rig and counted once. (Tasks 3 and 4)
5. Switching starts and back keeps each start's edits; Reset clears only the shown start's trim edits and never the shared rig. (Task 5)

---

### Task 0: Bring back the stash

- [ ] `git stash apply 4cd7002643785fc3a050c1c06411cbe703dd3799` (the entry tagged `trim-redesign-wip-5031`); resolve against HEAD, keeping the stash's controller rules (`canMove`, `canSplit`, gear side swap), `TrimSliderGroup`, `trim_side_split` and the geometry tests. Do not drop the entry until Task 9.
- [ ] Run the controller and tryout-view tests; the geometry test stays red until Task 7. Commit as `wip(trim-calculator): gear side rules and pose slider group`.

### Task 1: The shared rig

**Files:**
- Create: `lib/features/weight_planner/presentation/providers/plan_rig_provider.dart`
- Create: `lib/features/weight_planner/data/services/plan_rig_buoyancy.dart`
- Test: `test/features/weight_planner/presentation/providers/plan_rig_provider_test.dart`, `test/features/weight_planner/data/plan_rig_buoyancy_test.dart`

**Interfaces:**
- Produces: `class PlanRig` (immutable: `gear` `List<EquipmentItem>`, `provenance` `List<GearProvenance>`, `tanks` `List<TankPresetEntity>`, `water` `WaterType`, `maxDepthM` double = 18, `bottomMinutes` int = 45, `bodyWeightText`, `heightCmText`, `heightFeetText`, `heightInchesText`, `bodyFatText` String = '', seeded flags `bodyWeightSeeded`, `heightSeeded`, `bodyFatSeeded`, `tanksSeeded` bool; `copyWith`).
- Produces: `final planRigNotifierProvider = NotifierProvider<PlanRigNotifier, PlanRig>(...)` (not auto-dispose: lives for the app run) with `addGear(List<EquipmentItem>, List<GearProvenance>)`, `removeGear(EquipmentItem)`, `addTank`, `removeTank(int)`, `setTank(int, TankPresetEntity)`, `setWater`, `setMaxDepth(double)`, `setBottomMinutes(int)`, `setBodyText({String? weight, String? heightCm, String? heightFeet, String? heightInches, String? bodyFat})`, `markSeeded({...})`.
- Produces: `({double? weightKg, double? heightCm, double? bodyFatPercent}) planRigBody(PlanRig rig, UnitFormatter units)` (the page's `_bodyWeightKg`, `_heightCm`, `_bodyFatPercent`, moved).
- Produces: `String planTankId(int index)` = `'plan-tank-$index'`.
- Produces: `WeightPrediction? predictPlanRig(FittedWeightModel? model, PlanRig rig, UnitFormatter units)` and `BuoyancyTwinOutcome? planRigOutcome(FittedWeightModel model, PlanRig rig, UnitFormatter units, {required double leadKg, Map<String, double>? placement})`: the page's `_predict` and `_buoyancyOutcome`, moved; tank inputs use `planTankId(i)`; null without tanks; `leadKg` may be 0.

- [ ] Tests first: `adding gear and a cylinder updates the shared rig`; `body text parses to kg and cm in the diver's units` (imperial weight 176 lb gives 79.8 kg); `planRigOutcome is null without a cylinder`; `planRigOutcome weighs the lead it is given, 0 included` (outcome's `result.input.leadKg` equals the argument); `tank inputs are named plan-tank-0, plan-tank-1`.
- [ ] Run them red; implement; run green; commit `feat(weight-planner): a shared plan rig and its buoyancy`.

### Task 2: One rig editor, two hosts

**Files:**
- Create: `lib/features/weight_planner/presentation/widgets/plan_rig_editor.dart`
- Modify: `lib/features/weight_planner/presentation/pages/weight_planner_page.dart` (state moves to the provider; the body-field seeding moves into the editor; the prediction delta compares predictions before and after each provider change, via `ref.listen`)
- Test: `test/features/weight_planner/presentation/plan_rig_editor_test.dart`; existing `weight_planner_page_test.dart` and `rig_composer_*_test.dart` must stay green

**Interfaces:**
- Consumes: Task 1.
- Produces: `PlanRigEditor({Key? key, bool showProfile = false})`: `RigComposer` plus, when `showProfile`, the Max depth and Bottom time sliders, all reading and writing `planRigNotifierProvider`; it owns the five text controllers, filled from the rig and writing back on change.

- [ ] Tests first: `two editors share one rig` (two `PlanRigEditor`s in one `ProviderScope`: change water in the first, the second shows it); `a body weight typed in one editor shows in the other`; `showProfile adds the depth and bottom time sliders`.
- [ ] Red; implement; refactor the Weight Calculator onto it; run the new test and the weight planner test files green; commit `refactor(weight-planner): the rig lives in a shared provider`.

### Task 3: Lead rows and the gear rules in the controller

**Files:**
- Create: `lib/features/trim_calculator/domain/trim_lead_row.dart`
- Modify: `lib/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart`
- Test: `test/features/trim_calculator/domain/trim_lead_row_test.dart`, `test/features/trim_calculator/presentation/widgets/trim_tryout_controller_test.dart`

**Interfaces:**
- Produces: `class TrimLeadRow` (`id`, `label`, `WeightType? weightType`, `kg`, `TrimSpot spot`, `TrimLateral lateral`; `copyWith`; `TrimElement toElement()` with id `'weight:$id'`); `static List<TrimLeadRow> fromScene(TrimScene)`: lead elements with no `itemId` (logged weights; built-in ballast stays a scene element).
- Produces on the controller: `TrimTryoutController({required sceneAt, required openingTimestamp, List<TrimLeadRow>? seedLeadRows})`; `leadRows`, `leadTotalKg`, `setLeadKg(id, kg)` (never below 0), `setLeadSpot(id, spot)` (side to centre on an unsided spot), `setLeadSide(id, lateral)`, `String addLeadRow()` (0 kg, hip pockets, split), `removeLeadRow(id)`, `removeTestItem(id)`. The scene is the base scene without its row-sourced lead, plus the rows; its `modelNetKg` moves by the change in lead total from the base. `move` on a row's element sets that row's spot. `reset()` restores the seed rows. Built-in ballast (`kind == lead && itemId != null`) follows the gear rules: no move, no split, sides swap.

- [ ] Tests first: `rows start as the logged weights, not the built-in ballast`; `seed rows replace the logged lead`; `adding 1 kg makes the diver 1 kg heavier` (modelNetKg drops by 1); `every row at 0 still gives a verdict`; `a row cannot go below 0`; `moving a row to an unsided spot centres it`; `dragging a row's chip moves the row`; `built-in ballast swaps sides only`; `reset restores the seed rows`; `a test item can be removed`.
- [ ] Red; implement; green; commit `feat(trim-calculator): lead rows in the try-out`.

### Task 4: From your gear's scene

**Files:**
- Create: `lib/features/trim_calculator/domain/plan_trim_source.dart`
- Create: `lib/features/trim_calculator/presentation/providers/plan_trim_source_provider.dart`
- Test: `test/features/trim_calculator/domain/plan_trim_source_test.dart`

**Interfaces:**
- Consumes: Task 1 (`PlanRig`, `planRigOutcome`, `planTankId`), Task 3 (`TrimLeadRow`).
- Produces: `Dive planTrimDive(PlanRig rig)` (id `'plan'`, `dateTime` now, `gear` from `provenance` as `GearLink`s, `equipment` the rig's gear, one `DiveTank` per preset with id `planTankId(i)`, no weights).
- Produces: `List<TrimLeadRow> seedPlanLeadRows({required List<WeightPresetEntry> presetEntries, required double suggestedKg, required double builtInKg, required double stepKg})`: one row per entry placed by `trimPlacementForWeight(type, side)`; with none, one row of `suggestedKg - builtInKg` rounded to `stepKg` (never below 0) in the hip pockets, split.
- Produces: `class PlanTrimSource { Dive dive; BuoyancyTwinOutcome outcome; double suggestedKg; List<TrimLeadRow> seedRows; }` and `final planTrimSourceProvider = FutureProvider.autoDispose<PlanTrimSource?>(...)`: null without a cylinder; presets from the set of the first `provenance` entry with a `viaSetId` (`equipmentSetProvider`, then `weightPresetsProvider`); outcome computed with `leadKg` = the seed rows' total.

- [ ] Tests first: `the planned dive's cylinders match the outcome's tanks` (scene has one tank element per preset); `presets seed one row each, on their side`; `no preset seeds the suggestion less built-in ballast, split in the hip pockets`; `a suggestion smaller than the ballast seeds 0`; `rounded to whole pounds for an imperial diver`.
- [ ] Red; implement; green; commit `feat(trim-calculator): From your gear builds a planned dive`.

### Task 5: The page and its two starts

**Files:**
- Modify: `lib/features/trim_calculator/presentation/pages/trim_calculator_page.dart` (split if it passes 400 lines: `trim_gear_start.dart`, `trim_dive_start.dart` under `presentation/widgets/`)
- Test: `test/features/trim_calculator/presentation/pages/trim_calculator_page_test.dart`

**Interfaces:**
- Consumes: Tasks 2, 3, 4.
- Produces: `enum TrimStart { gear, dive }`; `TrimCalculatorPage({diveId, embedded})` opens on `gear` unless `diveId` is given; keys `TrimCalculatorPage.startKey`, `resetKey`, `changeDiveKey`. Both starts stay built (an `IndexedStack`) so each keeps its edits. From your gear: a Your rig card (`PlanRigEditor(showProfile: true)`, Reset in its header, the line "Checked at the safety stop, cylinders at {pressure}"), then the try-out (its time slider runs over the planned outcome's samples, opening at the safety stop: `openingTimestamp` null), or "Add a cylinder to see your trim" when `planTrimSourceProvider` is null. From a dive: the dive card of today (site, place, date and entry time, Change dive) with Reset in its header.

- [ ] Tests first: `opens on From your gear, at the safety stop`; `a dive link opens From a dive on that dive`; `no cylinder asks for one`; `switching starts and back keeps each start's lead edits`; `Reset clears the trim edits and leaves the shared rig` (a gear item added stays in `planRigNotifierProvider`).
- [ ] Red; implement; green; commit `feat(trim-calculator): From your gear and From a dive`.

### Task 6: Your lead card

**Files:**
- Create: `lib/features/trim_calculator/presentation/widgets/trim_lead_card.dart`
- Delete: `lib/features/trim_calculator/presentation/widgets/trim_weights_list.dart` and its test (gear rows move to Task 8)
- Test: `test/features/trim_calculator/presentation/widgets/trim_lead_card_test.dart`

**Interfaces:**
- Consumes: Task 3.
- Produces: `TrimLeadCard({controller, units, double? suggestedKg})`; keys `rowKey(id)`, `minusKey(id)`, `plusKey(id)`, `spotKey(id)`, `sideKey(id)`, `removeKey(id)`, `addKey`; `const kTrimLeadSpots = [hipPockets, trimPockets, waist, backplate, ankles, thigh, chestClip]` in that order for Carried in. Each row: the name (`trimElementName`), then the labelled Weight (minus, amount, plus), Carried in (a dropdown) and, on a sided spot, Side (Left, Right, Split evenly). The header gives the total and, with `suggestedKg`, "you need about {weight}".

- [ ] Tests first: `each row has labelled Weight, Carried in and Side`; `plus adds one step, 1 lb for a diver in pounds`; `Side shows only for a pocket with sides`; `Split evenly carries it on both sides`; `Add a weight adds a row; remove takes it away`; `the header gives the total and what you need`; `a long rig at phone width does not overflow` (12 rows, 390 wide).
- [ ] Red; implement; green; commit `feat(trim-calculator): Your lead, a row per weight with labelled fields`.

### Task 7: Your diver card

**Files:**
- Modify: `trim_behind_geometry.dart`, `trim_behind_painter.dart`, `trim_behind_view.dart`, `trim_gauges.dart`, `trim_tryout_view.dart` (all under `lib/features/trim_calculator/presentation/widgets/`)
- Test: the matching test files, plus the stash's geometry tests

**Interfaces:**
- Produces: `TrimBehindGeometry.silhouette` (`TrimBehindSilhouette`: `Rect head`, `List<Offset> leftFin`, `rightFin`, `leftLeg`, `rightLeg`, `points`), as the stash's test asks: fins out past the torso, head above the spine; halves only for lead and test items; gear with no side one mark on the spine.
- Produces: `TrimGauge.pitch(TrimResult)` and `TrimGauge.roll(TrimResult)`, each with its reading as text ("Slightly feet-heavy", "Rolls left", "Level"). The side view column: figure, pitch gauge, Arms and Knees. The rear view: silhouette, roll gauge; no Left and Right totals. Body, legs and fins in `colorScheme.onSurface` at reduced alpha (0.22 fill, 0.7 edge, 0.45 fins).

- [ ] Tests first: the stash's silhouette and gear-mark tests; `the pitch gauge sits under the side view, the roll gauge under the rear view`; `the rear view shows no weight totals`; `the body is drawn in onSurface, not a container colour`.
- [ ] Red; implement; green; commit `feat(trim-calculator): a rear silhouette, and a gauge under each view`.

### Task 8: Trim and Gear on this rig

**Files:**
- Create: `lib/features/trim_calculator/presentation/widgets/trim_gear_card.dart`
- Modify: `trim_tryout_view.dart` (cards in the spec's order: Your lead, Your diver, Trim, Gear on this rig)
- Test: `test/features/trim_calculator/presentation/widgets/trim_gear_card_test.dart`, `trim_tryout_view_test.dart`

**Interfaces:**
- Consumes: Tasks 3, 6, 7.
- Produces: `TrimGearCard({controller, moments, units})`: every element that is not a lead row, each saying whether it sinks or floats; gear and built-in ballast on a sided spot get a labelled Side dropdown (Left, Right); cylinders show their spot with no control; then `TrimTryoutSliders(group: TrimSliderGroup.rig)`, the test item form, and each test item with a remove button. The Trim card holds the overall verdict, the moments and `TrimFixesList`.

- [ ] Tests first: `gear swaps between Left and Right only`; `a cylinder shows where it is with no control`; `built-in ballast is listed with its weight`; `a test item can be removed`; `the cards come in the spec's order`; wide-window layout tests updated to the new cards.
- [ ] Red; implement; green; commit `feat(trim-calculator): Trim and Gear on this rig`.

### Task 9: Strings, cleanup, screenshots

- [ ] All new keys in the 11 other ARB files; drop keys no longer used (`trim_weights_*` where unused, `trim_behind_left`, `trim_behind_right`, `trim_behind_summary` if unused); `flutter gen-l10n`; run the language guards by file.
- [ ] `dart format`, whole-repo `flutter analyze`, every changed test file by path.
- [ ] Drop the stash entry tagged `trim-redesign-wip-5031` (find its current index by tag first).
- [ ] Spec: add an "As built" note for anything the build changed.
- [ ] Before shots exist (PR images 39 to 42); render after shots headlessly at phone and desktop, light and dark; add them to the gist and the PR description.
- [ ] Push.
