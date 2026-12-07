# Home Latest Profile Chart Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, in one session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Home "Latest profile" panel draws the newest dive with the dive details page's chart, in a compact read-only mode and a fixed set of curves, on a tall card.

**Architecture:** `DiveProfileChart` gains a `showLegend` flag; `DiveProfileChartHost` gains a `compact` flag that turns the legend, zoom controls and safety findings lane off. The panel scopes its own legend through a `ProviderScope`, as the planner's logged-dive chart does, and wraps the host in `IgnorePointer` so a tap opens the dive. `homeLatestProfileProvider` stops downsampling and becomes `homeLatestDiveProvider`.

**Tech Stack:** Flutter, Riverpod, fl_chart (inside `DiveProfileChart`).

**Spec:** `docs/design/specs/2026-12-05-home-latest-profile-chart-design.md`

## Global Constraints

- Issue #5401, release v1.8.8.
- Home curve set: depth, NDL as right-axis metric, deco stops, ceiling, events (computed events by the dive page's own rule), gas switch markers, photo markers. Every other curve off; max-depth and pressure-threshold pins off.
- The dive details chart's legend state must not change because of Home, nor Home's because of the dive page.
- Panel height: `HomePanelHeight.tall` (260).
- Header summary unchanged: depth, runtime, water temperature, site or dive name.
- No new strings.

## Review Focus

1. A tap on the chart area itself (not the header) still opens the dive: the chart must not swallow it. Test in Task 4.
2. Turning a curve on for Home leaves the dive page's `profileLegendProvider` at its own defaults. Test in Task 3.
3. A dive with fewer than two samples shows "No profile data for this dive", not an empty chart. Test in Task 4.
4. The newest dive deleted between reads collapses to the empty state, not a stale chart. Test in Task 4 (provider).
5. Phone width (390) at text scale 1.5 lays out without overflow at 260 high. Test in Task 4.

---

### Task 1: `DiveProfileChart.showLegend`

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/dive_profile_chart.dart` (constructor near line 910; legend `Row` near line 3497)
- Test: `test/features/dive_log/presentation/widgets/dive_profile_chart_show_legend_test.dart`

**Interfaces:**
- Produces: `DiveProfileChart({..., bool showLegend = true})`. When false the legend row (with `legendLeading` and zoom controls) is not built; the plot fills the height.

- [ ] **Step 1: Write the failing test.** Pump `DiveProfileChart(profile: <4 points>, diveDuration: 3 min)` in a 600x300 box with `getBaseOverrides()`. `showLegend: false` → `find.byType(DiveProfileLegend)` finds nothing; default → finds one.
- [ ] **Step 2: Run it, expect a compile failure** (`showLegend` undefined): `flutter test test/features/dive_log/presentation/widgets/dive_profile_chart_show_legend_test.dart`
- [ ] **Step 3: Add the field** with a doc comment and gate the row on `!widget.depthAndPressureOnly && widget.showLegend`.
- [ ] **Step 4: Run the test, expect PASS.**

### Task 2: `DiveProfileChartHost.compact`

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/dive_profile_chart_host.dart`
- Test: `test/features/dive_log/presentation/widgets/dive_profile_chart_host_compact_test.dart`

**Interfaces:**
- Consumes: `DiveProfileChart.showLegend` (Task 1).
- Produces: `DiveProfileChartHost({..., bool compact = false})`. When true: `showLegend: false`, `showZoomControls: false`, `safetyFindings: null`.

- [ ] **Step 1: Write the failing test,** following `dive_profile_chart_host_combine_test.dart`'s overrides (dive, data sources empty, source profiles empty, gas switches empty, analysis null). `compact: true` → the `DiveProfileChart` widget has `showLegend == false`, `showZoomControls == false`, `safetyFindings == null`. Default → `showLegend == true`, `showZoomControls == true`.
- [ ] **Step 2: Run it, expect a compile failure.**
- [ ] **Step 3: Add the field** (doc comment: the Home preview) and pass it through.
- [ ] **Step 4: Run the test, expect PASS.**
- [ ] **Step 5: Commit** Tasks 1 and 2: `feat(dive-log): compact read-only mode for the profile chart host`.

### Task 3: Home legend scope

**Files:**
- Create: `lib/features/dashboard/presentation/panels/latest_profile_chart_scope.dart`
- Test: `test/features/dashboard/presentation/panels/latest_profile_chart_scope_test.dart`

**Interfaces:**
- Produces: `final latestProfileChartOverrides` (a list of overrides like `loggedDiveChartOverrides`): `profileLegendProvider.overrideWith(_HomeLatestProfileLegend.new)`, `showMaxDepthMarkerProvider.overrideWithValue(false)`, `showPressureThresholdMarkersProvider.overrideWithValue(false)`.
- `_HomeLatestProfileLegend extends ProfileLegend`, `build()` returns `super.build().copyWith(...)` with: `rightAxisMetric: ProfileRightAxisMetric.ndl`, `showNdl`, `showDecoStops`, `showCeiling`, `showEvents`, `showGasSwitchMarkers`, `showPhotoMarkers` true; every other `show*` false (including `showAnnotations`, `showPlannedProfile`, `showBuoyancy`, `showDecoZone`, `showAvelo*`, `showComputerRmv`, `showTrim`, `showTankPressure: const {}`). `showComputedEvents` is left to the base, so the chart's "follows the dive" rule applies.

- [ ] **Step 1: Write the failing tests** (container style, as `logged_dive_chart_legend_test.dart`): with the overrides, `rightAxisMetric == ndl`; `showNdl`, `showDecoStops`, `showCeiling`, `showEvents`, `showGasSwitchMarkers`, `showPhotoMarkers` are true; `showTemperature`, `showPressure`, `showAnnotations`, `showPlannedProfile`, `showSac`, `showMaxDepthMarker` are false; `showMaxDepthMarkerProvider` reads false. Second test (Review Focus 2): with `AppSettings(showNdlOnProfile: false)`, the scoped legend still reads `showNdl == true` while a container WITHOUT the overrides reads `showNdl == false`, `showTemperature == true` (the dive page shows NDL by default, so only a diver who turned it off tells the two apart).
- [ ] **Step 2: Run, expect compile failure.**
- [ ] **Step 3: Implement the file.**
- [ ] **Step 4: Run, expect PASS.**

### Task 4: The panel, its provider and its height

**Files:**
- Modify: `lib/features/dashboard/presentation/providers/home_panel_providers.dart:233-257` (rename and simplify)
- Modify: `lib/features/dashboard/presentation/panels/latest_profile_panel.dart`
- Modify: `lib/features/dashboard/presentation/home_panels.dart` (latestProfile spec height)
- Modify: `lib/features/dashboard/presentation/pages/dashboard_page.dart:302` (invalidate the renamed provider)
- Modify tests: `test/features/dashboard/presentation/panels/logbook_panels_test.dart`, `test/features/dashboard/presentation/providers/home_panel_providers_test.dart`, `test/features/dashboard/presentation/providers/home_panel_providers_db_test.dart`, `test/features/dashboard/presentation/home_layout_test.dart`

**Interfaces:**
- Consumes: `DiveProfileChartHost(compact: true)` (Task 2), `latestProfileChartOverrides` (Task 3).
- Produces: `final homeLatestDiveProvider = FutureProvider<Dive?>`: the newest dive from `recentDivesProvider`, hydrated through `diveProvider`; null with no dives or when the newest was deleted between reads. The `downsample` import goes if unused.

- [ ] **Step 1: Update the tests first.**
  - `logbook_panels_test.dart` latest profile group, overriding `homeLatestDiveProvider` with a dive carrying a 4-sample profile, and `diveProvider`, `gasSwitchesProvider`, `mediaForDiveProvider`, `sourceProfileAnalysisProvider` as the host tests do:
    - shows `DiveProfileChartHost` with `compact == true`, under an `IgnorePointer`; header still contains the site name.
    - tapping the centre of the chart (`tester.getCenter(find.byType(DiveProfileChartHost))`) navigates to `/dives/d3` (Review Focus 1).
    - a dive with one sample shows "No profile data for this dive" and no `DiveProfileChartHost` (Review Focus 3).
    - at width 390, height 260, `textScale: 1.5`, `tester.takeException()` is null (Review Focus 5).
    - drop the sparkline test.
  - provider tests: rename to `homeLatestDiveProvider`; the db test expects `latest?.id == 'd0'`; the unit test keeps its null case, plus a deleted-newest case where `diveProvider` returns null → provider null (Review Focus 4).
  - `home_layout_test.dart`: `homePanelSpec(HomePanelType.latestProfile).height == HomePanelHeight.tall`.
- [ ] **Step 2: Run those files, expect failures.**
- [ ] **Step 3: Implement.** Provider as above. Panel: same header (`trailing` summary from the dive), `HomePanelAsync(value: latest, isEmpty: (d) => d == null || d.profile.length < 2, ...)`, builder `ProviderScope(overrides: latestProfileChartOverrides, child: IgnorePointer(child: DiveProfileChartHost(dive: d, compact: true)))`. Update the class doc comment. Spec height to `tall`. Dashboard refresh invalidates `homeLatestDiveProvider`.
- [ ] **Step 4: Run the changed test files, expect PASS.** Then `dart format .`, `flutter analyze`, and the architecture test for new lib files: `flutter test test/architecture/<the file that checks new files>` (pick by name; do not run the folder).
- [ ] **Step 5: Commit** Tasks 3 and 4: `feat(dashboard): draw the Latest profile panel with the dive page's chart`.

### Task 5: After screenshots

- [ ] Re-run the throwaway golden `test/features/dashboard/presentation/panels/tmp_latest_profile_shot_test.dart` with `SHOT_TAG=after SHOT_HEIGHT=260`, inspect each image, then delete the throwaway test before any commit.
