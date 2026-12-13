# A trip's own visibility scale Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans
> to implement this plan task-by-task, inline in one session. Steps use
> checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a trip carry a visibility scale that every dive on it (and on
its scale-less side trips) reads on, with an offer to re-rate chip-rated
dives when the scale changes.

**Architecture:** Four nullable `trips` columns hold a preset and custom
thresholds, as `diver_settings` does. One pure resolver decides a dive's
scale (trip, else valid parent trip, else the diver's per-water-type scale);
a batch reader resolves trip scales from the database for repositories, and
a provider serves widgets. `VisibilityBandSql` gains trip and parent
branches whose thresholds are SQL expressions generated from the Dart preset
constants.

**Tech Stack:** Flutter, Riverpod, Drift (SQLite), ARB l10n.

**Spec:** `docs/design/specs/2026-12-12-trip-visibility-scale-design.md`

## Global Constraints

- Schema rung **v438** (main holds 437). Check open PRs for a claimed 438
  before pushing; take the next free number if claimed, and update every
  "438" in this plan's code.
- New table columns go in `lib/core/database/tables/trip_tables.dart`, the
  rung helper in `lib/core/database/migrations/helpers/trip_migrations.dart`,
  never in `database.dart` beyond `currentSchemaVersion`.
- Column, not data: no backfill, the sync floor does not move.
- A trip scale replaces all three water-type scales.
- "Valid parent" is exactly the side-trip rule: parent exists, has no parent
  of its own, is not the trip itself.
- An invalid or incomplete custom trip scale counts as no trip scale at that
  level (own trip falls through to parent, parent falls through to the
  diver's water-type scale).
- Re-rate offers only the active profile's own dives; never another
  profile's.
- Colours, type and spacing from `docs/developer/ui-conventions.md` APIs.
- Strings in `app_en.arb` and translated into every locale ARB, inserted
  beside a neighbouring key of the same feature group.
- Paths built with `p.join`; tests restore any global state they replace.
- No em-dash characters anywhere.

## Review Focus

1. **A side trip whose parent link is broken** (parent deleted on another
   device, or the parent is itself a side trip): the side trip's dives read
   the diver's scale, never a stale parent's. Test in Task 3 and Task 4.
2. **A custom trip scale with a blank threshold** (synced from a peer mid
   edit): falls through, never an unreachable band. Test in Task 2 and
   Task 4 (SQL guard).
3. **Picking a different trip in the same dive sitting**: chips and source
   line switch to the new trip's scale before Save. Test in Task 5.
4. **Re-rate on a trip with hundreds of dives and mixed water types**: old
   scale per dive follows its own water type when the trip had no scale.
   Test in Task 8.
5. **Imperial diver**: custom thresholds typed in feet store metres; the
   re-rate dialog shows feet. Test in Task 7 and Task 8.

---

### Task 1: Trip columns, rung and entity

**Files:**
- Modify: `lib/core/database/tables/trip_tables.dart`
- Modify: `lib/core/database/migrations/helpers/trip_migrations.dart`
- Modify: `lib/core/database/migrations/ladder/rungs_v340_onward.dart`
- Modify: `lib/core/database/migrations/before_open_child_columns.dart`
- Modify: `lib/core/database/database.dart` (`currentSchemaVersion = 438`)
- Modify: `lib/features/trips/domain/entities/trip.dart`
- Modify: `lib/features/trips/data/repositories/trip_row_mapper.dart` (both
  `tripFromRow` and the map reader)
- Modify: `lib/features/trips/data/repositories/trip_repository.dart`
  (insert and update companions)
- Test: `test/core/database/migration_v438_trip_visibility_scale_test.dart`,
  `test/features/trips/data/repositories/trip_repository_visibility_scale_test.dart`,
  `test/features/trips/domain/entities/trip_test.dart`

**Interfaces:**
- Produces: columns `visibility_scale TEXT`, `visibility_excellent_m REAL`,
  `visibility_good_m REAL`, `visibility_moderate_m REAL`, all nullable.
  `Trip.visibilityScalePreset` (`VisibilityScalePreset?`),
  `Trip.visibilityExcellentM`, `Trip.visibilityGoodM`,
  `Trip.visibilityModerateM` (`double?`), each in `copyWith` (nullable via
  the existing sentinel) and in `==`/`hashCode`/`props`.

- [ ] **Step 1: Write failing tests.** Migration: a v437 database upgraded
  to v438 has the four columns, and an existing trip reads all four null.
  Repository: create a trip with `coldWater`, read it back equal; update to
  `custom` with 8/4/1.5, read back; update preset to `tropical` keeps the
  custom values. Row mapper: an unknown stored preset string (`'abyssal'`)
  reads as null preset. Entity: `copyWith(visibilityScalePreset: null)`
  clears it.
- [ ] **Step 2: Run them, expect FAIL** (no such columns or fields).
  Run: `flutter test <the three files>`
- [ ] **Step 3: Implement.** `_assertTripVisibilityScaleColumns()` in the
  trip migrations helper via `_addColumnIfMissing`; rung
  `if (from < 438) await _assertTripVisibilityScaleColumns();` plus
  `reportProgress`, with a comment in the house style naming issue #5543;
  the same call in the beforeOpen child-columns backstop next to
  `_assertTripParentColumn`. Preset parsed with
  `VisibilityScalePreset.values.asNameMap()[s]`.
- [ ] **Step 4: Run codegen in the background** (`dart run build_runner
  build --delete-conflicting-outputs`, unfiltered), then the tests: PASS.
- [ ] **Step 5: Commit** `feat(trips): store a visibility scale on a trip`.

### Task 2: The resolver

**Files:**
- Create: `lib/core/domain/visibility/effective_visibility_scale.dart`
- Modify: `lib/features/trips/domain/entities/trip.dart` (getter)
- Test: `test/core/domain/visibility/effective_visibility_scale_test.dart`

**Interfaces:**
- Produces:
  - `VisibilityScale? Trip.visibilityScale` getter: preset scale; custom
    only when all three present and `isValid`; else null.
  - `VisibilityScale? tripVisibilityScale(Trip? trip, {Trip? validParent})`:
    `trip?.visibilityScale ?? validParent?.visibilityScale`. The caller
    passes `validParent` only when it is valid.
  - `VisibilityScale effectiveVisibilityScale({required VisibilityScales
    diverScales, required WaterType? waterType, required VisibilityScale?
    tripScale})`: `tripScale ?? diverScales.forWaterType(waterType)`.
  - `enum VisibilityScaleSource { trip, parentTrip, diver }` and
    `VisibilityScaleSource visibilityScaleSource(Trip? trip, {Trip?
    validParent})` for the form's source line.

- [ ] **Step 1: Failing tests:** no trip gives `forWaterType(fresh)`; trip
  `tropical` overrides a fresh dive; custom 8/4/1.5 resolves to those; custom
  with `goodM == null` falls to parent, then to diver; custom 4/8/1.5
  (not descending) falls through; side trip with no scale takes the
  parent's; side trip with its own scale ignores the parent; source enum for
  each case.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** the getter and the three functions.
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(trips): resolve a dive's visibility scale from its trip`.

### Task 3: Reading trip scales from the database

**Files:**
- Create: `lib/features/trips/data/trip_visibility_scales.dart`
- Modify: `lib/features/trips/presentation/providers/trip_providers.dart`
  (or a new `trip_visibility_scale_providers.dart` beside it)
- Test: `test/features/trips/data/trip_visibility_scales_test.dart`

**Interfaces:**
- Produces:
  - `Future<Map<String, VisibilityScale>> readTripVisibilityScales(AppDatabase
    db, Iterable<String> tripIds)`: for each id, the resolved trip scale
    (own, else valid parent's); ids with none are absent. One query, chunked
    at 500 like `readDiveWaterTypes`, LEFT JOIN of the parent using
    `validParentIdSql` semantics; resolution goes through
    `tripVisibilityScale` on mapped rows so Dart holds the one rule.
  - `tripVisibilityScaleProvider`: `FutureProvider.family<VisibilityScale?,
    String>` over `readTripVisibilityScales`, re-reading when `trips`
    changes (watch the trip stream the trip providers already use).

- [ ] **Step 1: Failing tests** against an in-memory database: own preset;
  side trip inheriting; side trip with own; parent that is itself a side
  trip reads as none; parent id pointing nowhere reads as none; self link
  reads as none; 1200 ids (chunking).
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(trips): read trip visibility scales with side-trip inheritance`.

### Task 4: Insights SQL

**Files:**
- Modify: `lib/features/insights/data/repositories/visibility_band_sql.dart`
- Modify: `lib/features/insights/data/repositories/insights_repository_focus.dart`,
  `insights_repository_chart_dives.dart`, `insights_repository.dart`
  (each query using `whenBranches`)
- Test: `test/features/insights/data/repositories/visibility_band_sql_trip_test.dart`

**Interfaces:**
- Produces:
  - `static String tripJoins(String dive)`: `LEFT JOIN trips vt ON vt.id =
    $dive.trip_id LEFT JOIN trips vp ON vp.id = vt.parent_trip_id AND
    vp.parent_trip_id IS NULL AND vp.id <> vt.id`.
  - `whenBranches(prefix, {required waterType, bool withTrips = false})`:
    with `withTrips`, emits the `vt` branch, then the `vp` branch guarded
    by `vt` having no usable scale, before the existing three. `params`
    unchanged (trip thresholds are column expressions, not placeholders).
  - Private `_threshold(String alias, String band)`:
    `CASE $alias.visibility_scale WHEN 'tropical' THEN <n> WHEN 'temperate'
    THEN <n> WHEN 'coldWater' THEN <n> WHEN 'custom' THEN
    $alias.visibility_<band>_m END`, numbers read from
    `VisibilityScale.tropical`/`temperate`/`coldWater`.
  - Private `_usable(String alias)`: preset in the three names, or custom
    with all three non-null and `moderate > 0 AND good > moderate AND
    excellent > good`.
  - Refactor `_branches` to take threshold expressions (the `?` form passes
    `'?'`), so one shape serves both.

- [ ] **Step 1: Failing tests** with a seeded database: a 20 m measured
  dive on a Cold water trip keys `excellent`, the same dive off-trip with a
  Tropical salt scale keys `good`; a 6-12 m range on a Tropical trip keys
  `moderate` (inside 5-15) and a 4-12 m range keys
  `visibilityRangeSpanningKey`; side trip inherits; broken custom falls through;
  broken parent link falls through. Parity: for a grid of measured values
  and ranges, the SQL key equals the Dart band from `effectiveVisibilityScale`
  plus `bandForRange` (or `visibilityRangeSpanningKey` when null).
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** and switch the three callers to
  `withTrips: true` plus `tripJoins`.
- [ ] **Step 4: Run** the new test and the existing Insights repository
  tests that cover these queries (by file path): PASS.
- [ ] **Step 5: Commit** `feat(insights): band visibility on each dive's trip scale`.

### Task 5: Dive form row and dive detail

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/dive_detail/editing/dive_visibility_row.dart`
- Modify: `lib/features/dive_log/presentation/widgets/visibility_input/` (the
  `VisibilityInput` widget: a `scaleLine` String parameter rendered under the
  chips in `bodySmall`, secondary colour)
- Modify: `lib/features/dive_log/presentation/widgets/dive_detail/dive_detail_details_section.dart`
- Test: `dive_visibility_row_test.dart`, `dive_detail_details_section` test
  (existing files, new cases)

**Interfaces:**
- Consumes: `tripVisibilityScaleProvider`, `effectiveVisibilityScale`,
  `visibilityScaleSource`, `visibilityPresetLabel`.
- Produces: l10n `diveLog_visibility_scaleFromTrip(scale)` "{scale} scale
  (from trip)", `diveLog_visibility_scaleFromParentTrip(scale)`
  "{scale} scale (from {trip})", `diveLog_visibility_scaleOwn(scale)`
  "{scale} scale". For a scale that is not a named preset (custom), the
  `{scale}` is the Custom preset label.

- [ ] **Step 1: Failing tests:** Cold water diver, dive on a Tropical trip:
  tapping Good stores 15-30 m and the line reads "Tropical scale (from
  trip)"; picking a no-scale trip in the same sitting switches chips back
  and the line to "Cold water scale"; side trip line names the parent;
  dive detail labels 20 m as Good on a Tropical trip.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.** The row watches
  `tripVisibilityScaleProvider(session.valueOf(diveTripField)!.id)` when a
  trip is set; while loading it uses the diver's scale. Detail uses
  `dive.tripId`.
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-log): read a dive's visibility on its trip's scale`.

### Task 6: Bulk edit and Suunto import

**Files:**
- Modify: `lib/features/dive_log/data/repositories/dive_water_types.dart`
  (select `d.trip_id`; return it in the record)
- Modify: `lib/features/dive_log/domain/bulk_edit/bulk_visibility_scale.dart`
- Modify: `lib/features/dive_log/data/services/bulk_dive_edit_service.dart`
- Modify: bulk edit page rows/save callers that build `bulkVisibilityScale`
- Modify: `lib/features/import_wizard/data/adapters/suunto_journal_writer.dart`
- Test: existing `bulk_visibility_scale_test.dart`,
  `bulk_dive_edit_service` visibility test, `suunto_journal_writer` test

**Interfaces:**
- Consumes: `readTripVisibilityScales`, `effectiveVisibilityScale`.
- Produces: `DiveWaterTypes` gains `String? tripId`.
  `bulkVisibilityScale(scales, selection, {..., Map<String, VisibilityScale>
  tripScales = const {}, bool setsTrip = false, VisibilityScale?
  newTripScale})`: a dive's scale after the edit is `newTripScale` when
  `setsTrip` (null meaning the diver's), else `tripScales[tripId]`, else the
  water-type scale.

- [ ] **Step 1: Failing tests:** selection of one Tropical-trip dive and one
  no-trip Cold water dive claims no scale; both on the trip claims Tropical;
  a Trip row setting a no-scale trip makes them Cold water; the service
  writes 15-30 m for the trip dive and 6-12 m for the other; the Suunto
  writer fills a trip dive's Good as 15-30 m.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-log): bulk edit and Suunto import use the trip's visibility scale`.

### Task 7: Editing a trip's scale

**Files:**
- Modify: `lib/features/trips/presentation/editing/trip_edit_fields.dart`
- Modify: `lib/features/trips/presentation/editing/trip_header_card_editor.dart`
  (editor row after Location; read-only line when set)
- Modify: `lib/features/settings/presentation/widgets/visibility_scale_picker.dart`
  (`VisibilityScalePresetList` gains `({String title, String subtitle})?
  inheritRow`, listed first and ticked when `selected == null`)
- Modify: `lib/features/trips/domain/constants/trip_field.dart` (label)
- Test: `trip_header_card_editor_test.dart`, `trip_edit_fields_test.dart`,
  `visibility_scale_picker` test

**Interfaces:**
- Produces: `tripVisibilityScaleField`: `EditField<Trip,
  TripVisibilityScaleChoice>` on the header card, where
  `TripVisibilityScaleChoice` is a small value class `(preset, excellentM,
  goodM, moderateM)` with equality; write copies all four onto the trip.
  l10n `trips_edit_label_visibilityScale` "Visibility scale",
  `trips_visibilityScale_useDefault` "Use my default",
  `trips_visibilityScale_useDefaultSubtitle` "Your scales from Settings, by
  water type".

- [ ] **Step 1: Failing tests:** open header card, tap the Visibility scale
  row, pick Tropical, Save: saved trip has `tropical`; pick Custom, enter
  25/12/4 ft for an imperial diver, Save: stored metres equal the feet
  converted; pick "Use my default": preset null, custom values kept; the
  locked header shows "Visibility scale: Tropical" only when set.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.** The row opens a dialog with
  `VisibilityScalePresetList(inheritRow: ...)`; Custom opens
  `CustomVisibilityScaleForm` seeded from the trip's retained custom values,
  else the diver's salt scale.
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(trips): pick a trip's visibility scale`.

### Task 8: Re-rate after a scale change

**Files:**
- Create: `lib/features/trips/domain/services/trip_visibility_rerate.dart`
- Create: `lib/features/trips/data/services/trip_visibility_rerate_service.dart`
- Create: `lib/features/trips/presentation/helpers/offer_visibility_rerate.dart`
- Modify: `lib/features/trips/presentation/editing/trip_sitting_host.dart`
  (after a successful save, beside `offerSiteReviewAfterImport`)
- Test: one test file per created file

**Interfaces:**
- Produces:
  - `typedef ReRateDive = ({String diveId, WaterType? waterType,
    VisibilityRange range, VisibilityScale? ownSideTripScale})`.
  - `List<ReRateMove> reRateMoves({required List<ReRateDive> dives,
    required VisibilityScales diverScales, required VisibilityScale?
    oldTripScale, required VisibilityScale? newTripScale})` where
    `ReRateMove = ({String diveId, VisibilityBand band, VisibilityRange
    from, VisibilityRange to})`. A dive on a side trip with its own scale is
    skipped (its scale did not change). Old/new per dive via
    `effectiveVisibilityScale`.
  - `TripVisibilityReRateService.candidates(String tripId, String
    activeDiverId, {required VisibilityScale? oldTripScale, required
    VisibilityScale? newTripScale, required VisibilityScales diverScales})`
    reads the active diver's dives on the trip and its valid side trips
    that have a range and no measured distance; `apply(List<ReRateMove>)`
    writes through the dive repository's update path (fresh HLC each).
  - `Future<void> offerVisibilityReRate(BuildContext, WidgetRef, {required
    Trip before, required Trip after})`: no-op when the trip's own resolved
    scale did not change or there are no moves; else an `AlertDialog`
    grouped by band, "Re-rate dives" / "Keep as logged".
  - l10n `trips_visibilityReRate_title` "Re-rate visibility?",
    `trips_visibilityReRate_body(scale)` "Some dives were rated with chips
    on the old scale. Re-rate them on the {scale} scale?",
    `trips_visibilityReRate_line(band, from, to, count)` "{band}: {from}
    becomes {to} ({count, plural, one{1 dive} other{{count} dives}})",
    `trips_visibilityReRate_apply` "Re-rate dives",
    `trips_visibilityReRate_keep` "Keep as logged",
    `trips_visibilityReRate_done(count)` snackbar.

- [ ] **Step 1: Failing tests:** domain: Cold water to Tropical moves 6-12
  Good to 15-30; a typed 7-11 range stays; a measured dive is not passed in;
  null old scale uses each dive's water type (fresh dive judged on the
  diver's fresh scale); a side trip with its own scale is skipped; a band
  that maps to the same range is skipped. Service: another profile's dive
  on a shared trip is never a candidate; apply bumps each dive's HLC.
  Widget: no dialog when no moves; dialog lines in feet for an imperial
  diver; "Keep as logged" writes nothing.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(trips): offer to re-rate dives when a trip's visibility scale changes`.

### Task 9: Sync conflicts, backup, export, agent access

**Files:**
- Modify: `lib/features/settings/presentation/conflicts/catalogue/site_trip_fields.dart`
  (four entries; preset with an enum labeler from
  `conflict_enum_labels_settings.dart`'s visibility preset labeler)
- Modify: `lib/core/services/export/uddf/uddf_export_builders.dart`,
  `uddf_import_parsers.dart`,
  `lib/features/dive_import/data/services/uddf_entity_importer.dart`
  (elements `visibilityscale`, `visibilityexcellent`, `visibilitygood`,
  `visibilitymoderate` in the trip extension, written only when set)
- Modify: `lib/core/services/export/csv/csv_export_service.dart`
  (`Visibility Scale` column: preset name, or `custom 8/4/1.5 m`; blank when
  unset)
- Modify: `lib/features/agent_access/data/documents/trip_documents.dart`,
  `lib/features/agent_access/data/writes/families/trip_writes.dart`
- Regenerate: `lib/features/agent_access/data/resources/sql_column_notes.generated.dart`
  via `dart run tool/generate_sql_column_notes.dart`
- Test: UDDF trip round trip test, CSV trip export test, conflict catalogue
  test, trip documents/writes tests (existing files, new cases)

- [ ] **Step 1: Failing tests:** UDDF export then import of a custom trip
  restores all four; a trip with no scale writes no element; CSV row has
  the column; conflict catalogue labels the four keys; trip document has
  `visibility_scale`; a write of `visibility_scale: 'tropical'` updates the
  trip and an unknown value is refused.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(trips): sync, back up and export a trip's visibility scale`.

### Task 10: Locales, checks and after screenshots

- [ ] **Step 1:** Translate every key added in Tasks 5, 7 and 8 into all
  locale ARBs (ar plurals need two, few, many), run `flutter gen-l10n`.
- [ ] **Step 2:** `dart format .`, `flutter analyze` (zero issues), and every
  test file touched in this plan, by path.
- [ ] **Step 3:** After screenshots with the throwaway goldens: trip header
  editor with the row, the picker dialog, the dive visibility row with
  "Tropical scale (from trip)", the re-rate dialog; light and dark.
- [ ] **Step 4: Commit** `feat(trips): translate trip visibility scale strings`.
