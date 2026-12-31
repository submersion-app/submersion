# Visibility Scale per Water Type Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a diver set separate visibility scales for salt, fresh and
brackish water, and label every dive on the scale for its water type.

**Architecture:** Eight nullable `diver_settings` columns hold the fresh and
brackish scales (the existing four are salt). A `VisibilityScales` value
object resolves a `WaterType?` to a `VisibilityScale`. Every consumer of the
old single `AppSettings.visibilityScale` getter moves to
`visibilityScales.forWaterType(...)`, and the getter is removed. The Insights
SQL picks thresholds per row. Bulk edit resolves a band pick per dive inside
the service transaction.

**Tech Stack:** Flutter, Riverpod, Drift (SQLite), ARB l10n (12 locales).

**Spec:** `docs/design/specs/2026-12-07-visibility-scale-per-water-type-design.md`

## Global Constraints

- New columns are nullable, with no default, no data rung and no backfill.
  The sync floor (`minimumCompatibleSchemaVersion`) does not move.
- A null fresh or brackish preset means Same as salt. Never write salt's
  values into the fresh or brackish columns.
- A null water type resolves to salt. The effective water type is the dive's
  own, else its site's.
- An invalid or incomplete custom fresh or brackish scale resolves to the
  salt scale.
- Every new string goes into all 12 ARB files, inserted next to the existing
  `settings_visibilityScale_*` keys (the ARBs are feature-grouped), then
  `flutter gen-l10n`.
- Styling comes from `docs/developer/ui-conventions.md`, never literals.
- No em-dashes in code, comments, strings or commits.
- Run only the test files you changed, by path.

## Review Focus

1. A dive whose water type is on its site only: dive details, the edit form
   and Insights must all use the site's water type (tests in Tasks 4 and 5).
2. A `water_type` stored as `''` must read as unknown (salt) in SQL, as the
   Focus query already does with `NULLIF` (Task 5 test).
3. Bulk edit that sets a site whose water type the snap copies onto the dives:
   the band must resolve on the snapped water type (Task 6 test).
4. A custom fresh scale with one threshold missing, or out of order, must
   resolve to salt, not Tropical (Task 1 test).
5. An imperial diver: the new page's subtitles and the Same as salt row must
   show feet (Task 8 test).

---

### Task 1: `VisibilityScales` domain object

**Files:**
- Create: `lib/core/domain/visibility/visibility_scales.dart`
- Test: `test/core/domain/visibility/visibility_scales_test.dart`

**Interfaces:**
- Produces:
  - `class VisibilityScales { final VisibilityScale salt, fresh, brackish; const VisibilityScales({required salt, required fresh, required brackish}); VisibilityScale forWaterType(WaterType? type); bool get isUniform; }`
    (`isUniform` is true when fresh == salt and brackish == salt.)
  - `static VisibilityScale VisibilityScales.resolveOverride({required VisibilityScale salt, required VisibilityScalePreset? preset, double? excellentM, double? goodM, double? moderateM})`:
    null preset gives `salt`; custom with a missing or invalid threshold gives
    `salt`; a named preset gives that preset's scale. Value equality and
    `hashCode` over the three scales (Riverpod `select` relies on it).

- [ ] **Step 1: Write the failing tests**
  - `forWaterType(null)` and `forWaterType(WaterType.salt)` return `salt`;
    `fresh` and `brackish` return their own.
  - `resolveOverride(salt: VisibilityScale.tropical, preset: null)` is
    `tropical`.
  - `preset: coldWater` gives `VisibilityScale.coldWater`.
  - `preset: custom, excellentM: 10, goodM: 5, moderateM: null` gives
    `salt` (here `VisibilityScale.temperate`), not tropical.
  - `preset: custom, excellentM: 5, goodM: 10, moderateM: 2` (out of order)
    gives `salt`.
  - `preset: custom, 10/5/2` gives `VisibilityScale(10, 5, 2)`.
  - Equality: two instances built from equal scales are `==` with equal
    `hashCode`.
  - `isUniform` is true for three equal scales, false when fresh differs.
- [ ] **Step 2: Run** `flutter test test/core/domain/visibility/visibility_scales_test.dart`. Expected: FAIL (file missing).
- [ ] **Step 3: Implement** the class, reusing `VisibilityScale.forPreset`
  for named presets and `isValid` for custom.
- [ ] **Step 4: Run** the test file again. Expected: PASS.
- [ ] **Step 5: Commit** `feat(settings): VisibilityScales resolves a scale per water type`.

### Task 2: Schema v422, the eight columns

> Renumbered to v424 when main took v422 and v423 before this merged; the
> test is `migration_v424_visibility_scale_water_type_test.dart`, and the
> `DiverSettings` table moved to `diver_settings_tables.dart` to keep each
> table library under 800 lines.

**Files:**
- Modify: `lib/core/database/tables/diver_tables.dart` (after `visibilityScaleModerateM`)
- Create: `lib/core/database/migrations/helpers/visibility_scale_water_type_migrations.dart` (a `part of '../app_database_migrations.dart'` extension, same shape as `dive_type_order_migrations.dart`, using `_addColumnIfMissing`)
- Modify: `lib/core/database/migrations/app_database_migrations.dart` (add the `part`)
- Modify: `lib/core/database/migrations/ladder/rungs_v340_onward.dart` (rung `if (from < 422)`, then `reportProgress()`)
- Modify: `lib/core/database/migrations/before_open_settings_columns.dart` (backstop call)
- Modify: `lib/core/database/database.dart` (`currentSchemaVersion = 422`; add `422` to `migrationVersions` with a comment naming issue #5212)
- Modify: `lib/features/agent_access/data/documents/profile_documents.dart` (`kUnitlessSettings` gains the six threshold columns)
- Regenerate: `lib/core/database/database.g.dart` (build_runner, unfiltered, in the background) and `lib/features/agent_access/data/resources/sql_column_notes.generated.dart` (`dart run tool/generate_sql_column_notes.dart`)
- Test: `test/core/database/migration_v422_visibility_scale_water_type_test.dart`

**Interfaces:**
- Produces Drift columns (getter: SQL name):
  `visibilityScaleFreshPreset`: `visibility_scale_fresh_preset` TEXT,
  `visibilityScaleFreshExcellentM` / `GoodM` / `ModerateM`: REAL,
  `visibilityScaleBrackishPreset`: TEXT,
  `visibilityScaleBrackishExcellentM` / `GoodM` / `ModerateM`: REAL. All
  `.nullable()()`, with a doc comment naming v422 and saying that null preset
  means Same as salt.

- [ ] **Step 1: Write the failing migration test,** modelled on
  `migration_v420_dive_type_order_test.dart`:
  - `422` is in `migrationVersions`.
  - The floor is not 422.
  - Upgrading from v421 adds all eight columns as null and keeps the row's
    `visibility_scale_preset`.
  - A v421 or v422 database already carrying the columns keeps its values
    (rung re-run plus backstop).
- [ ] **Step 2: Run** it. Expected: FAIL.
- [ ] **Step 3: Implement** the table columns, the helper, the rung, the
  backstop, the version bump and `kUnitlessSettings`; then run build_runner
  and the notes generator.
- [ ] **Step 4: Run** the migration test and
  `test/features/agent_access/data/records/profile_records_test.dart`.
  Expected: PASS.
- [ ] **Step 5: Commit** `feat(settings): schema v422 adds fresh and brackish visibility scale columns`.

### Task 3: Settings model, repository, notifier and conflict fields

**Files:**
- Modify: `lib/features/settings/presentation/providers/settings_providers.dart`
- Modify: `lib/features/settings/data/repositories/diver_settings_repository.dart` (both write sites, around lines 283 and 718, and the read at 1033)
- Modify: `lib/features/settings/presentation/conflicts/catalogue/diver_settings_fields.dart`
- Modify: all 12 `lib/l10n/arb/app_*.arb`
- Test: `test/features/settings/data/repositories/diver_settings_repository_visibility_scale_test.dart` (extend), `test/features/settings/visibility_scale_setting_test.dart` (extend)

**Interfaces:**
- Consumes: Task 1, Task 2 columns.
- Produces:
  - `AppSettings` fields `VisibilityScalePreset? visibilityScaleFreshPreset`,
    `double? visibilityScaleFreshExcellentM`, `...FreshGoodM`,
    `...FreshModerateM`, and the four Brackish twins; `copyWith` handles them,
    plus `clearVisibilityScaleFreshPreset` and
    `clearVisibilityScaleBrackishPreset` bools (a preset must be able to go
    back to null).
  - `VisibilityScales get visibilityScales` on `AppSettings`.
  - The old `VisibilityScale get visibilityScale` **stays for now**; Task 7
    removes it.
  - `SettingsNotifier.setVisibilityScale({WaterType waterType = WaterType.salt, required VisibilityScalePreset? preset, double? excellentM, double? goodM, double? moderateM})`.
    For salt, a null preset is an `ArgumentError`. For fresh and brackish, a
    null preset clears the preset and leaves that type's thresholds as they
    are.
  - `VisibilityScale? retainedCustomVisibilityScale(AppSettings s, {WaterType waterType = WaterType.salt})`
    in `visibility_scale_picker.dart`, reading that type's thresholds.
  - Conflict fields `visibilityScaleFreshPreset` and
    `visibilityScaleBrackishPreset` (`FieldKind.enumValue`, labeler: the
    existing preset labeler, where null shows the new "Same as salt" string),
    and the six threshold fields (`FieldKind.distance`).
  - ARB keys: `settings_visibilityScale_sameAsSalt` "Same as salt",
    `settings_conflict_field_visibilityScaleFreshPreset` "Fresh water
    visibility scale", `..._visibilityScaleBrackishPreset` "Brackish
    visibility scale",
    `..._visibilityScaleFresh{Excellent,Good,Moderate}M` "Fresh water:
    excellent visibility from" (and good, moderate), and the Brackish twins.

- [ ] **Step 1: Write the failing tests**
  - Repository: saving fresh `coldWater` and brackish null with custom
    thresholds round-trips every field. A row with null columns reads null
    presets.
  - Model: `visibilityScales.fresh` is `coldWater` when the fresh preset is
    `coldWater`, and equals `salt` when it is null.
  - Notifier: `setVisibilityScale(waterType: fresh, preset: null)` clears
    the fresh preset and keeps the fresh thresholds.
  - `conflict_labels_complete_test.dart` already fails for unlabelled
    columns; run it to confirm the new fields are needed.
- [ ] **Step 2: Run** those files. Expected: FAIL.
- [ ] **Step 3: Implement** the fields, mapping, notifier and catalogue;
  add the ARB strings in every locale; `flutter gen-l10n`.
- [ ] **Step 4: Run** the files from Step 1 plus
  `test/features/settings/presentation/conflicts/conflict_labels_complete_test.dart`
  and `conflict_enum_labels_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(settings): store a visibility scale per water type`.

### Task 4: Dive details and the dive edit form

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/dive_detail/dive_detail_details_section.dart:119-127`
- Modify: `lib/features/dive_log/presentation/widgets/dive_detail/editing/dive_visibility_row.dart` (the build, the caption at 163)
- Test: `test/features/dive_log/presentation/pages/dive_detail_visibility_row_test.dart`, `test/features/dive_log/presentation/widgets/dive_detail/editing/dive_visibility_row_test.dart` (extend)

**Interfaces:**
- Consumes: `AppSettings.visibilityScales`.
- Details: `visibilityScales.forWaterType(dive.effectiveWaterType)`.
- Edit row: the water type is `session.valueOf(diveWaterTypeField) ?? session.valueOf(diveSiteField)?.waterType`.

- [ ] **Step 1: Write the failing tests**
  - Details: with salt Tropical and fresh Cold water, a dive of 10 m on a
    fresh site (no water type of its own) shows Good; the same dive on a salt
    site shows Moderate.
  - Edit row: with water type set to fresh in the sitting, tapping Good saves
    the range 6 to 12 m. Changing the water type to salt afterwards keeps
    6 to 12 m, and no chip shows selected.
- [ ] **Step 2: Run** them. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): label visibility on the dive's water type scale`.

### Task 5: Insights per-row scale

**Files:**
- Modify: `lib/features/insights/data/repositories/visibility_band_sql.dart`
- Modify: `lib/features/insights/data/repositories/insights_repository_chart_dives.dart` (distribution and drill-down query: add `LEFT JOIN dive_sites s ON s.id = dives.site_id`, qualify columns)
- Modify: `lib/features/insights/data/repositories/insights_repository_focus.dart`, `insights_repository.dart` (signatures)
- Modify: `lib/features/insights/presentation/providers/insights_providers.dart:379`, `insights_focus_providers.dart:132`, `insights_conditions_page.dart:142`
- Modify: `test/features/insights/presentation/recording_insights_repository.dart` (signature)
- Test: `test/features/insights/visibility_distribution_test.dart`, `test/features/insights/data/repositories/focus_factor_rows_test.dart` (extend)

**Interfaces:**
- Produces:
  - `VisibilityBandSql.whenBranches(String prefix, {required String waterType})`:
    an outer `CASE` on `waterType` (a SQL expression) choosing the fresh,
    brackish or salt block of the existing branches.
  - `VisibilityBandSql.params(VisibilityScales s)`: the 27 values in the
    order fresh, brackish, salt.
  - `VisibilityBandSql.waterTypeExpr(String diveAlias, String siteAlias)` returns
    `COALESCE(NULLIF(<d>.water_type, ''), NULLIF(<s>.water_type, ''))`.
  - Repository methods take `VisibilityScales scales` where they took
    `VisibilityScale scale`.

- [ ] **Step 1: Write the failing tests**
  - Distribution: salt Tropical, fresh Cold water. A 10 m fresh dive counts
    as good, a 10 m salt dive as moderate, a 10 m dive with
    `water_type = ''` and no site as moderate, and a 10 m dive whose site is
    fresh as good.
  - Focus rows: the same fresh dive's visibility key is `good`.
  - A fresh dive with range 6 to 12 m buckets as good, not `range_spanning`.
- [ ] **Step 2: Run** them. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** those files plus
  `test/features/insights/data/repositories/insights_repository_chart_dives_test.dart`.
  Expected: PASS.
- [ ] **Step 5: Commit** `feat(insights): bin visibility on each dive's water type scale`.

### Task 6: Bulk edit resolves a band per dive

**Files:**
- Modify: `lib/features/dive_log/domain/entities/bulk_edit_request.dart` (`BulkEditRequest` gains `VisibilityBandPick? visibilityBand`)
- Modify: `lib/features/dive_log/data/services/bulk_dive_edit_service.dart` (inside the transaction, after the site op and `bulkUpdateFields`, before `markHandSetChanges`)
- Modify: `lib/features/dive_log/data/repositories/dive_repository*.dart` (one new method, below)
- Modify: `lib/features/dive_log/presentation/pages/bulk_dive_edit_page_save.dart`, `bulk_dive_edit_page_form.dart`, `bulk_dive_edit_page_rows.dart`
- Test: `test/features/dive_log/data/services/bulk_dive_edit_service_visibility_band_test.dart` (new), plus the bulk edit page visibility test if one exists (else a focused widget test in `test/features/dive_log/presentation/pages/bulk_dive_edit_visibility_scale_test.dart`)

**Interfaces:**
- Produces:
  - `class VisibilityBandPick { final VisibilityBand band; final VisibilityScales scales; }`
    in `bulk_edit_request.dart`.
  - `DiveRepository.effectiveWaterTypes(List<String> diveIds) -> Future<Map<String, WaterType?>>`
    (the dive's own, else its site's; read inside the transaction).
  - `DiveRepository.setVisibilityRange(String diveId, VisibilityRange range)`,
    which writes `visibility_min_meters`/`max`, nulls `visibility_meters`
    and `visibility`, and records the change as `bulkUpdateFields` does.
- Behaviour:
  - When Range mode has a band, the page sends `visibilityBand` and leaves
    the three visibility columns out of `scalars`. Precise metres still go
    through `scalars`.
  - The service resolves each dive's range from `effectiveWaterTypes`
    **after** the site snap and the scalar write, so a water type set or
    snapped in this edit is the one used.
  - Caption: the page loads `effectiveWaterTypes(widget.diveIds)` once. If
    the Water type row is enabled, every dive resolves to that value (null
    means the site's, as below). Else, if the Site row is enabled, each dive
    resolves to the selected site's water type (none when the site is
    cleared). Else each dive uses its loaded value. With one distinct scale,
    the caption shows the range as today; with more than one, the band name
    alone.

- [ ] **Step 1: Write the failing tests**
  - Service: two dives, one fresh and one salt (salt Tropical, fresh Cold
    water), with band Good. The fresh dive gets 6 to 12, the salt dive
    15 to 30.
  - Service: a dive with no water type, bulk-moved to a fresh site whose
    snap copies `fresh`, gets 6 to 12.
  - Service: undo restores both dives' prior visibility.
  - Page: a mixed selection shows the caption "Good" with no range; a
    uniform one shows "Good 15-30 m".
- [ ] **Step 2: Run** them. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the new files plus
  `test/features/dive_log/data/services/bulk_dive_edit_service_test.dart`
  and `bulk_dive_edit_service_hand_set_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): bulk edit resolves a visibility band on each dive's scale`.

### Task 7: Suunto journal and removing the single-scale getter

**Files:**
- Modify: `lib/features/import_wizard/data/adapters/suunto_dive_import_core.dart:463`, `suunto_journal_writer.dart` (takes `VisibilityScales`; reads the dive's effective water type at fill time through the fill helper)
- Modify: `lib/features/settings/presentation/providers/settings_providers.dart` (delete `visibilityScale`)
- Modify: any remaining caller `flutter analyze` reports
- Test: `test/features/import_wizard/data/adapters/suunto_journal_writer_test.dart` (extend)

- [ ] **Step 1: Write the failing test:** a journal band Good for a dive
  with no water type fills salt's range. For a dive merged onto one whose
  site is fresh, it fills fresh's range.
- [ ] **Step 2: Run** it. Expected: FAIL.
- [ ] **Step 3: Implement,** delete the getter, and run `flutter analyze` until clean.
- [ ] **Step 4: Run** the writer test and
  `suunto_dive_import_core_workout_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(import-wizard): Suunto journal visibility uses the dive's water type scale`.

### Task 8: Settings UI

**Files:**
- Create: `lib/features/settings/presentation/pages/visibility_scales_page.dart`
- Modify: `lib/features/settings/presentation/widgets/visibility_scale_picker.dart`
- Modify: `lib/features/settings/presentation/pages/settings_page.dart:613-621`
- Modify: `lib/core/router/app_router.dart` (route `visibility-scales`, name `visibilityScales`, under `/settings`)
- Modify: 12 ARB files
- Test: `test/features/settings/presentation/pages/visibility_scales_page_test.dart` (new), `visibility_scale_picker_test.dart` and `settings_page_visibility_scale_test.dart` (extend)

**Interfaces:**
- `showVisibilityScalePicker(BuildContext, WidgetRef, AppSettings, {WaterType waterType = WaterType.salt})`.
  For fresh and brackish, `VisibilityScalePresetList` gets a leading Same as
  salt tile (`showSameAsSalt: true`, `selected` nullable), with the salt
  scale's band ranges as its subtitle.
- `showCustomVisibilityScaleDialog(..., {WaterType waterType = WaterType.salt})`
  seeds from that type's retained thresholds, else from that type's active
  scale.
- `VisibilityScalesPage`: an intro line and three `ListTile`s (Salt water,
  Fresh water, Brackish). The title is the water type name, the trailing
  value is the preset label (or Same as salt), and the subtitle is the band
  ranges (Same as salt: "Uses the salt water scale").
- Settings tile value: `visibilityPresetLabel(salt preset)` when
  `visibilityScales.isUniform` and both overrides are null; else "Per water
  type". The tile pushes `/settings/visibility-scales`.
- ARB keys: `settings_visibilityScales_title` "Visibility scales",
  `settings_visibilityScales_intro` "Each dive is labelled on the scale for
  its water type. Dives with no water type use the salt water scale.",
  `settings_visibilityScale_perWaterType` "Per water type",
  `settings_visibilityScale_usesSalt` "Uses the salt water scale". Water type
  names come from the existing localized water type labels (find the helper
  the dive form uses for `WaterType`).

- [ ] **Step 1: Write the failing tests**
  - Page: three rows. Fresh Same as salt shows "Uses the salt water scale".
    Picking Cold water for Fresh calls
    `setVisibilityScale(waterType: fresh, preset: coldWater)`.
  - Picker for fresh: the first tile is Same as salt and is checked when the
    preset is null.
  - Imperial: the Salt row's subtitle is in ft.
  - Settings tile: reads "Tropical" by default and "Per water type" once
    fresh is set.
- [ ] **Step 2: Run** them. Expected: FAIL.
- [ ] **Step 3: Implement;** `flutter gen-l10n`.
- [ ] **Step 4: Run** the test files from Step 1. Expected: PASS.
- [ ] **Step 5: Commit** `feat(settings): Visibility scales page with a scale per water type`.

### Task 9: Finish

- [ ] `dart format .`, then `flutter analyze` (clean).
- [ ] Take the after screenshots (widget goldens, as the before shots).
- [ ] Delete the throwaway `test/_pr_shots/` folder before pushing.
