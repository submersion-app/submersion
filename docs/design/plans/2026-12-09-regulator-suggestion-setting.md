# Regulator Suggestion Setting Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, not subagents). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A synced per-diver switch, "Suggest regulator from last dive", that stops the tank editor prefilling a regulator when a cylinder size is chosen.

**Architecture:** A new boolean `diver_settings` column (default on) flows through the usual settings path (Drift table, migration rung and beforeOpen backstop, `AppSettings`, repository, notifier setter, sync serializer default, conflict catalogue). The Cylinder Presets page (`TankPresetsPage`) shows the switch; `_prefillRegulatorFor` in the tank editor reads it and returns early when it is off.

**Tech Stack:** Flutter, Riverpod, Drift, ARB localization.

**Spec:** `docs/design/specs/2026-12-09-regulator-suggestion-setting-design.md` (issue #5569)

## Global Constraints

- Default `true`; no backfill. Existing and fresh databases keep today's behaviour.
- Schema version 434 (main holds 432; open PRs claim 431 and 433). The floor (`minimumCompatibleSchemaVersion`) does not move.
- Column: `diver_settings.suggest_regulator_from_last_dive INTEGER NOT NULL DEFAULT 1 CHECK (suggest_regulator_from_last_dive IN (0, 1))`; Dart name `suggestRegulatorFromLastDive`.
- The repository lookup `getLastRegulatorsForPreset` is unchanged (fallback kept).
- English copy: title "Suggest regulator from last dive", subtitle "Choosing a cylinder size fills in the regulator used with it on your last dive", conflict label "Suggest regulator from last dive". Every locale gets a translation.

## Review Focus

- Switch off, then a cylinder size is chosen on a tank that already has a regulator: the regulator stays (already true; the early return must not clear it).
- Switch off while a lookup is already in flight (diver flips it, then picks fast): not reachable from one screen; no test.
- A sync from a peer on an older build that lacks the field: the serializer default (`true`) fills it, so the peer's row does not turn the switch off.
- Upgrade from v432 with an existing settings row: the row reads `true`.
- Settings not loaded when the size is chosen: the default is `true`, matching today; no test beyond the default.

---

### Task 1: Schema column, rung and backstop

**Files:**
- Modify: `lib/core/database/tables/diver_settings_tables.dart` (after `applyDefaultTankToImports`)
- Create: `lib/core/database/migrations/helpers/regulator_suggestion_migrations.dart` (part file, `_assertRegulatorSuggestionColumn()` via `_addColumnIfMissing`)
- Modify: `lib/core/database/migrations/app_database_migrations.dart` (part directive), `lib/core/database/migrations/ladder/rungs_v340_onward.dart` (v434 rung), `lib/core/database/migrations/before_open_settings_columns.dart` (backstop), `lib/core/database/database.dart` (`currentSchemaVersion = 434`, `migrationVersions` gains 434)
- Test: `test/core/database/migration_v434_regulator_suggestion_test.dart`

- [ ] **Step 1: Write the failing test**, modelled on `migration_v432_dive_removed_cylinders_test.dart`: `v434 is in the migration ladder` (`migrationVersions` contains 434), `the new column kept the floor` (`minimumCompatibleSchemaVersion` is not 434), `a fresh database has the column, defaulted on` (`PRAGMA table_info('diver_settings')`: `notnull` 1, `dflt_value` `'1'`), `an existing settings row upgrades to on` (raw DB at user_version 432 with a minimal `diver_settings` row; after open, `suggest_regulator_from_last_dive` reads 1).
- [ ] **Step 2: Run** `flutter test test/core/database/migration_v434_regulator_suggestion_test.dart`; expect FAIL.
- [ ] **Step 3: Implement** the column (`boolean().withDefault(const Constant(true))()`), helper, rung, backstop and version bump; run `dart run build_runner build --delete-conflicting-outputs`.
- [ ] **Step 4: Run** the test; expect PASS.
- [ ] **Step 5: Commit** `feat(settings): add the suggest-regulator column (v434)`.

### Task 2: Settings model, repository, sync and conflict field

**Files:**
- Modify: `lib/features/settings/presentation/providers/settings_providers.dart` (key constant, `AppSettings` field default `true`, constructor, `copyWith`, `setSuggestRegulatorFromLastDive(bool)`)
- Modify: `lib/features/settings/data/repositories/diver_settings_repository.dart` (the three sites that carry `applyDefaultTankToImports`)
- Modify: `lib/core/services/sync/sync_data_serializer.dart` (default `'suggestRegulatorFromLastDive': true` next to `applyDefaultTankToImports`)
- Modify: `lib/features/settings/presentation/conflicts/catalogue/diver_settings_fields.dart` (`ConflictField(..., FieldKind.boolean)`, alphabetical)
- Modify: `lib/l10n/arb/app_en.arb` and every other locale (`settings_conflict_field_suggestRegulatorFromLastDive`)
- Modify: `test/helpers/mock_providers.dart` (`MockSettingsNotifier` override of the new setter), plus any other test notifier that the analyzer flags as missing it
- Test: `test/features/settings/presentation/providers/settings_providers_test.dart`, `test/features/settings/presentation/providers/every_setter_waits_for_load_test.dart`

**Interfaces:**
- Produces: `AppSettings.suggestRegulatorFromLastDive` (bool, default true); `SettingsNotifier.setSuggestRegulatorFromLastDive(bool value)`.

- [ ] **Step 1: Write failing tests:** `has suggestRegulatorFromLastDive true as default`; `copyWith updates suggestRegulatorFromLastDive` (false); add `n.setSuggestRegulatorFromLastDive(!d.suggestRegulatorFromLastDive)` to the every-setter list.
- [ ] **Step 2: Run** both files; expect FAIL (compile).
- [ ] **Step 3: Implement** the field through every site above; `flutter gen-l10n`.
- [ ] **Step 4: Run** both files plus any repository round-trip or serializer key test the analyzer or a grep for `applyDefaultTankToImports` under `test/` points at; expect PASS.
- [ ] **Step 5: Commit** `feat(settings): carry the suggest-regulator setting through sync`.

### Task 3: Switch on the Cylinder Presets page and the editor check

**Files:**
- Modify: `lib/features/tank_presets/presentation/pages/tank_presets_page.dart` (a `SwitchListTile` after the imports switch, key `Key('suggest-regulator-switch')`)
- Modify: `lib/features/dive_log/presentation/widgets/tank_editor.dart` (`_prefillRegulatorFor`: return when `!ref.read(settingsProvider).suggestRegulatorFromLastDive`, before the lookup)
- Modify: `lib/l10n/arb/app_*.arb` (`tankPresets_suggestRegulator`, `tankPresets_suggestRegulator_subtitle`)
- Test: `test/features/dive_log/presentation/widgets/tank_editor_regulator_test.dart`, the Cylinder Presets page test (`test/features/tank_presets/presentation/pages/`)

- [ ] **Step 1: Write failing tests.** In the tank editor test, let `_pump` take `AppSettings? settings` and seed the mock notifier with it. `with suggestions off, a preset leaves the regulator empty`: `_LastRegulators(['reg-a'])`, settings off, pick AL80; expect the repository saw no lookup (`diverIds` empty) and `changed?.regulatorIds ?? []` is empty. On the page: `the suggest-regulator switch reflects and sets the setting`: shows on by default; tapping it calls the setter with false.
- [ ] **Step 2: Run** both; expect FAIL.
- [ ] **Step 3: Implement** the switch and the early return; `flutter gen-l10n`.
- [ ] **Step 4: Run** both; expect PASS. Existing prefill tests stay green (default on).
- [ ] **Step 5:** `dart format .`, `flutter analyze`; commit `feat(dive-log): stop suggesting a regulator when the diver turns it off`.
