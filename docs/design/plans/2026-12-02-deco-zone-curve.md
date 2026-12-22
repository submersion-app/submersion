# Deco Zone Curve Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Draw the deco zone on planned and logged profile graphs, with an entry marker and figure, behind a saved show/hide switch.

**Architecture:** One core function turns tissue tensions into the deco zone depth. The planner's existing ceiling replay and the dive log's existing analysis call it and carry the result. The charts only draw.

**Tech Stack:** Flutter, Riverpod, Drift, fl_chart (logged chart), CustomPainter (planner chart), ARB l10n.

**Spec:** `docs/design/specs/2026-12-01-deco-zone-curve-design.md`

## Global Constraints

- Other gases: 102 mmHg, `102 / 760 * 1.01325` bar.
- Zone depths are stored unclamped in meters; clamp at 0 only when drawing.
- Nothing shows on a dive that never owed deco (the traces and curves are empty).
- Switch default off. The planner graph follows `profileLegendProvider.showDecoZone`; the plan figures ignore the switch.
- Every depth shown goes through `UnitFormatter`.
- Every new string exists in all 12 ARB files, then `flutter gen-l10n`.
- Schema v410, additive: the sync floor does not move.
- No deco zone on compare overlays, the Dive Lab, the PDF slate or contingency tables.
- No attribution lines in commits. Run only affected tests. `dart format` the files you touched.

## Review Focus

- A long O2 stop where tissues clear past the diver: the marker stays at the deep entry (Task 1).
- A repetitive dive starting with the zone already below the surface: the descent is not an entry (Task 1).
- A bailout plan whose loop part owed no deco: gated by its own trace (Task 2).
- Computer-sourced NDL or ceiling that says "deco" when the calculated dive had none: nothing shows (Task 4).
- A marker label beside a stop tag or the graph edge, on a phone: the text stays inside the plot (Tasks 5 and 6).

---

### Task 1: Core maths and the entry rule

**Files:**
- Create: `lib/core/deco/deco_zone.dart`, `lib/features/dive_log/domain/services/deco_zone_entry.dart`
- Modify: `lib/core/deco/deco_model.dart`, `lib/core/deco/vpm_b.dart`, `lib/core/deco/vpm_b_algorithm.dart`, `lib/features/dive_log/domain/services/bottom_time_calculator.dart`
- Test: `test/core/deco/deco_zone_test.dart`, `test/features/dive_log/domain/services/deco_zone_entry_test.dart`

**Interfaces:**
- Produces, in `deco_zone.dart`:
  - `const double decoZoneOtherGasesBar`
  - `double decoZoneMetersFor(Iterable<double> inertTensionsBar, DiveEnvironment environment)`
  - `double decoZoneMeters(Iterable<TissueCompartment> compartments, DiveEnvironment environment)`
- Produces: `double DecoModel.decoZoneMeters(TissueState state)`
- Produces, in `deco_zone_entry.dart`:
  - `typedef DecoZoneSample = ({int seconds, double depthMeters, double zoneMeters})`
  - `typedef DecoZoneEntry = ({double seconds, double depthMeters})`
  - `DecoZoneEntry? decoZoneEntry(List<DecoZoneSample> samples)`
- Produces: `static double BottomTimeCalculator.ascentThresholdMeters(double maxDepth, {...the three existing options})`, extracted from `secondsFromSamples` with no change in behaviour.

- [ ] **Step 1: Write the failing core tests**

```dart
test('the zone is where the most loaded compartment meets ambient', () {
  // 5.0 + 0.13599 bar at 1 bar surface and 10 m/bar.
  expect(decoZoneMetersFor([1.0, 5.0, 3.0], DiveEnvironment.standard),
      closeTo(41.36, 0.01));
});
test('surface equilibrium is above the surface', () {
  final model = BuhlmannGf(gfLow: 0.3, gfHigh: 0.7);
  expect(model.decoZoneMeters(model.initial()), lessThan(0));
});
test('gradient factors do not move the zone', ...);   // 20/50 and 90/95, same state, equal
test('VpmB uses its stored tensions', ...);           // equals decoZoneMetersFor on the state's pN2+pHe
test('the ascent crosses the zone within 1 m of the VPM-B port', ...);
```

Use the real constructor of `BuhlmannGf`. For the last test, dive 60 m for 25 min on Tx18/45 in both models, then step the Bühlmann ascent at 9 m/min in 1 s slices to the crossing.

- [ ] **Step 2: Write the failing entry tests**, building samples from `(seconds, depth, zone)` lists:

| Profile | Expected |
|---|---|
| square 40 m, one crossing between 30 m and 28 m with zone 29 at both | 29.0 m |
| 60 m, in at 45.3 m, out at 6 m, in at 5.1 m | 45.3 m |
| 60 m then 30 m, in at 42.6 m, out at 30 m, in at 22.7 m | 22.7 m |
| yo-yo: in at 45 m, descend, in at 47 m | 47 m |
| only crossing shallower than the threshold (20 m dive, in at 5 m) | 5 m |
| repetitive: zone 3 m at time 0, diver descends from 0 and never ascends | null |
| diver never shallower than the zone, or fewer than 2 samples | null |

- [ ] **Step 3: Run both, see them fail**

Run: `flutter test test/core/deco/deco_zone_test.dart test/features/dive_log/domain/services/deco_zone_entry_test.dart`
Expected: FAIL, targets not defined.

- [ ] **Step 4: Implement**

An entry is a sample pair where `depth - zone` goes from `>= 0` to `< 0`, with time and depth interpolated on that difference. Pick the last entry at or deeper than `ascentThresholdMeters(max sample depth)`, else the deepest entry. `VpmBState` has no environment: pass one with surface pressure 1.01325 bar and the port's msw scale, matching `_barometricPressure`. Expose the port's `_depthStartOfDecoZone` with a `@visibleForTesting` getter.

- [ ] **Step 5: Run the two tests, plus `test/core/deco/deco_model_test.dart`, the bottom time calculator test and `test/features/planner/bailout_solver_air_break_test.dart`** (it has its own `DecoModel`). Expected: PASS.

- [ ] **Step 6: Commit** `feat(deco): compute the deco zone and where the ascent enters it (#5275)`

### Task 2: Planner and bailout traces

**Files:**
- Modify: `lib/features/planner/domain/services/plan_engine.dart`, `bailout_chart_support.dart`, `bailout_solver.dart` (same folder), `lib/features/planner/domain/entities/plan_outcome.dart`, `lib/features/planner/presentation/chart/plan_chart_backdrop_painter.dart`
- Test: `test/features/planner/plan_engine_deco_zone_test.dart`, `test/features/planner/bailout_chart_support_test.dart`

**Interfaces:**
- Consumes: Task 1's types and `DecoModel.decoZoneMeters`.
- Produces: on `PlanOutcome` and `BailoutOutcome`, `List<DecoZoneSample> decoZoneTrace` (default `const []`) and `double? get decoZoneEntryMeters`; `static const double PlanEngine.clearCeilingEpsilon = 0.05`, which the painter's constant now points to.
- `worstCaseCeilingTrace` returns `({List<(int, double)> ceiling, List<DecoZoneSample> decoZone})`.

- [ ] **Step 1: Write the failing tests**

```dart
test('a deco plan traces the zone at every ceiling sample', () {
  expect(o.decoZoneTrace.map((s) => s.seconds), o.ceilingTrace.map((c) => c.$1));
  expect(o.decoZoneEntryMeters, closeTo(45, 1.5)); // 60 m 25 min Tx18/45, EAN50, O2, 30/70
});
test('a no-deco plan has no trace and no entry', ...);        // 12 m, 40 min, air
test('withIssues keeps the trace', ...);
test('the zone ignores gradient factors up to the ascent', ...);
test('a CCR plan loads the zone from the loop', ...);         // setpoint 1.3 is shallower at the bottom than 0.7
test('the bailout trace is gated by its own ceiling', ...);   // loop part in no-deco, bailout owes deco: not empty
test('a bailout that owes nothing is empty', ...);
```

- [ ] **Step 2: Run, see them fail.** Run: `flutter test test/features/planner/plan_engine_deco_zone_test.dart test/features/planner/bailout_chart_support_test.dart`
- [ ] **Step 3: Implement.** Append a sample where `trace.add` runs; its depth is `legEnd` (bailout bottom part: `points[i].depthMeters`). Return an empty list when no ceiling value exceeds `clearCeilingEpsilon`. Carry the field through `withIssues`.
- [ ] **Step 4: Run Step 2's tests and `flutter test test/features/planner`.** Expected: PASS apart from failures already on main.
- [ ] **Step 5: Commit** `feat(planner): trace the deco zone for plans and bailouts (#5275)`

### Task 3: The saved switch and colour

**Files:**
- Create: `lib/core/database/migrations/helpers/deco_zone_migrations.dart`, `test/core/database/migration_v410_deco_zone_test.dart`
- Modify: `database.dart` (409 to 410 and `migrationVersions`), `tables/diver_tables.dart`, `migrations/app_database_migrations.dart`, `migrations/before_open_settings_columns.dart`, `migrations/ladder/rungs_v340_onward.dart` (all under `lib/core/database/`)
- Modify, for every place `git grep -n "ShowTrim\|showTrim\|profileColorTrim\|ProfileMetric.trim"` lists, the deco zone equivalent: settings provider, repository, colour columns, conflict catalogue, default visible metrics page, colours page, appearance page count, legend provider, swatches, label, test fakes. Skip the right-axis entries: the deco zone is a depth line and has none.
- Regenerate: build_runner, `dart run tool/generate_sql_column_notes.dart`, gen-l10n

**Interfaces:**
- Produces: `AppSettings.defaultShowDecoZone`, `setDefaultShowDecoZone(bool)`, `ProfileMetric.decoZone`, `ProfileMetricColors.decoZone`, `ProfileLegendState.showDecoZone`, `ProfileLegend.toggleDecoZone()`
- Columns: `default_show_deco_zone` (bool, default 0, same CHECK as trim), `profile_color_deco_zone` (int, null)
- Strings: `diveLog_legend_label_decoZone` ("Deco zone"), `settings_conflict_field_defaultShowDecoZone` and the default-metrics page title and subtitle, named as trim's are.

- [ ] **Step 1: Write the failing tests**, each the trim test of the same file with the new names: migration v410 (in the ladder, floor kept, upgrade from 409, boolean check, existing values kept), sync payload without the two keys, legend seed and toggle, the default-metrics switch, the every-setter test, swatch and colour counts.
- [ ] **Step 2: Run them, see them fail.**
- [ ] **Step 3: Implement.** Colour: a teal from the Material palette that no swatch already uses; add it to `profileMetricSwatches`.
- [ ] **Step 4: Run** `flutter test test/core/database test/core/services/sync/sync_diver_settings_fallback_test.dart test/features/settings test/features/dive_log/presentation/providers test/features/dive_log/presentation/profile_colors test/architecture`. Expected: PASS apart from failures already on main.
- [ ] **Step 5: Commit** `feat(settings): a saved switch and colour for the deco zone (#5275)`

### Task 4: The logged dive's curve

**Files:**
- Modify: `lib/features/dive_log/data/services/profile_analysis_service.dart`
- Test: `test/features/dive_log/data/services/profile_analysis_deco_zone_test.dart`

**Interfaces:**
- Produces: `ProfileAnalysis.decoZoneCurve` (`List<double>`, default `const []`) and `ProfileAnalysis.decoZoneEntry` (`DecoZoneEntry?`), both kept by `copyWith`. Seconds are sample timestamps.

- [ ] **Step 1: Write the failing tests**

```dart
test('one value per sample on a deco dive', () {
  expect(a.decoZoneCurve, hasLength(depths.length));
  expect(a.decoZoneEntry!.depthMeters, inInclusiveRange(25, 33)); // 40 m 30 min air
});
test('empty on a 12 m reef dive', ...);
test('empty when tissue loading is withheld', ...);
test('computer NDL of -1 on a no-deco dive does not bring it back', ...); // copyWith(ndlCurve: [-1...])
test('fresh water and altitude use the dive environment', ...);           // equals decoZoneMeters(status.compartments, env)
```

- [ ] **Step 2: Run, see them fail.**
- [ ] **Step 3: Implement** from `decoStatuses` and `_environment`, only when `ndlCurve.any((n) => n < 0)`. `analysisEngineVersion` stays: no deco answer changes.
- [ ] **Step 4: Run** the new test and `flutter test test/features/dive_log/data/services`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): work out the deco zone of a logged dive (#5275)`

### Task 5: The logged dive graph

**Files:**
- Create: `lib/features/dive_log/presentation/widgets/profile_deco_zone_line.dart`
- Modify, under `lib/features/dive_log/presentation/`: `widgets/dive_profile_chart.dart`, `widgets/chart_options_dialog.dart`, `widgets/profile_legend_config.dart`, `widgets/active_legend_entries.dart`, `widgets/compact_deco_status_card.dart`, `widgets/dive_detail/dive_detail_deco_sections.dart`, `info/dive_profile_info.dart`; pass the curve in `dive_profile_chart_host.dart`, `dive_profile_panel.dart`, `pinned_profile/pinned_profile_strip.dart`, `pages/fullscreen_profile_page.dart`
- Modify: `lib/shared/widgets/info_sheet/dive_terms.dart`, ARB files
- Test: `test/features/dive_log/presentation/widgets/dive_profile_chart_deco_zone_test.dart`, `chart_options_deco_zone_test.dart`, `compact_deco_status_card_test.dart`

**Interfaces:**
- Consumes: Tasks 3 and 4.
- Produces: `DiveProfileChart.decoZoneCurve` (`List<double>?`) and `.decoZoneEntry`, `ProfileLegendConfig.hasDecoZone`, `ChartOnlyMetric.decoZone`, `DiveTerm.decoZone`, `CompactDecoStatusCard.decoZoneMeters` (`double?`; null hides the tile).
- Strings: `diveLog_chart_decoZoneEntry` ("Deco zone {depth}", shared with Task 6), `info_term_decoZone_label`, `info_term_decoZone_body`: "The depth where the most loaded tissue is exactly at the pressure around you. Shallower than this, you are decompressing."

- [ ] **Step 1: Write the failing tests:** switch off draws no line; on, the line has no spot above the surface and its values match the curve in the diver's unit (meters and feet); the marker label reads "Deco zone 29 m"; an empty or null curve offers no toggle row, legend entry, tooltip row or info term; the toggle sits after Ceiling in the Decompression section and flips `showDecoZone`; the tooltip shows "-" while the zone is above the surface; the card shows the fifth tile only with a value and does not overflow at 320 px with text scale 2; the label stays inside the plot at 320 px with the entry in the first and the last minute.
- [ ] **Step 2: Run, see them fail.**
- [ ] **Step 3: Implement.** A solid 1 px line with no fill, built like `buildCeilingLine`; the marker is built the way `_buildMarkerLines` builds the max depth marker.
- [ ] **Step 4: Run** the new tests and `flutter test test/features/dive_log/presentation test/shared/widgets/info_sheet`. Expected: PASS apart from failures already on main.
- [ ] **Step 5: Commit** `feat(dive-log): draw the deco zone on the profile graph (#5275)`

### Task 6: The planner graph and figures

**Files:**
- Create: `lib/features/planner/presentation/chart/plan_deco_zone_painter.dart` (a plain drawing helper the series painter calls)
- Modify, under `lib/features/planner/presentation/`: `providers/plan_canvas_providers.dart`, `chart/plan_profile_chart.dart`, `chart/plan_chart_series_painter.dart`, `chart/plan_chart_palette.dart`, `widgets/plan_results_sheet.dart`; ARB files
- Test: `test/features/planner/chart/plan_deco_zone_test.dart`, `test/features/planner/plan_results_widgets_test.dart`, `test/features/planner/plan_canvas_bailout_series_test.dart`

**Interfaces:**
- Consumes: Tasks 2, 3 and 5 (`diveLog_chart_decoZoneEntry`).
- Produces: `PlanCanvasSeries.decoZone` (`List<CanvasPoint>`, clamped at 0, default empty) and `PlanCanvasSeries.decoZoneEntry` (`CanvasPoint?`).
- String: `plannerCanvas_results_decoZoneFrom` ("Deco zone from {depth}").

- [ ] **Step 1: Write the failing tests:** the series carries the outcome's trace; a ghost replaces the live curve, as with the ceiling; the bailout series uses the bailout trace; the painter receives an empty curve while the switch is off; the figure shows above the runtime table and in the bailout section with the switch off too; no figure on a no-deco plan or on a bailout with a gas gap; feet for an imperial diver; the marker label does not overlap a stop tag on a 100 m trimix plan at 320 px and 1200 px.
- [ ] **Step 2: Run, see them fail.**
- [ ] **Step 3: Implement.** Line colour is the diver's `ProfileMetric.decoZone` colour, dashed like the ceiling. Where the label would hit a stop tag, draw it on the other side of its dot.
- [ ] **Step 4: Run** `flutter test test/features/planner test/features/dive_planner`. Expected: PASS apart from failures already on main.
- [ ] **Step 5: Commit** `feat(planner): draw the deco zone and show where it starts (#5275)`

### Task 7: Docs and a look at the real thing

**Files:**
- Modify: `docs/user/dive-profiles.md` (row after Ceiling in the table near line 86), `docs/user/planning.md` (near line 142), `docs/user/glossary.md`

- [ ] **Step 1: Write the docs text.**
- [ ] **Step 2: Render screenshots** with a scratch test outside the repo: the planner at 60 m trimix, bailout view, a 40 m logged deco dive, a 12 m reef dive (nothing shown), the 100 m plan; light and dark, phone and desktop. Look at each one and fix what is wrong.
- [ ] **Step 3: Run** `dart format .`, `flutter analyze`, `python scripts/checks/check_docs_links.py` and every test folder from Tasks 1 to 6. Expected: clean.
- [ ] **Step 4: Commit** `docs(deco): explain the deco zone line (#5275)`
