# Dive Center Country Flags Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show a country flag on dive center rows and the detail header, behind a fifth per-section switch.

**Architecture:** A new synced `diver_settings` boolean, wired the way #5001 wired the dive, buddy and trip switches, feeds a new `FlagSection.diveCenters`. The dive center widgets draw `LocationWithFlag` from the center's free-text `country`; no `dive_centers` schema change.

**Tech Stack:** Flutter, Riverpod, Drift, ARB l10n (11 languages).

**Spec:** `docs/design/specs/2026-12-04-dive-center-country-flags-design.md`

## Global Constraints

- Column `diver_settings.show_dive_center_country_flags`, `INTEGER NOT NULL DEFAULT 1 CHECK (show_dive_center_country_flags IN (0, 1))`; wire key `showDiveCenterCountryFlags`.
- Schema v413 (open PR #5326 claims 412). The floor (`minimumCompatibleSchemaVersion`, 411) does not move.
- The rung copies `show_country_flags` into the new column only when it created it; no `updated_at` or HLC stamp. `beforeOpen` asserts the column, never copies.
- Subtitle: "Show a small flag beside each dive center's location". Conflict label: "Country flags (dive centers)". All 11 ARB files.
- No rungs or tables in `database.dart` beyond the version constant and the `migrationVersions` entry; helpers in `migrations/helpers/`.
- No em-dashes anywhere; tests restore process-wide state.

## Review Focus

- A center whose country text names no known country ("Atlantis", empty): no flag, and the detailed row and header keep the pin.
- Switch off: no flag anywhere, pin back on detailed row and header.
- Detail header showing a city only: the country must still reach screen readers when the flag is drawn.
- A settings row from a v396 to v412 peer (has the other switches, lacks the new key) arriving new on this device: takes `showCountryFlags`, not the default.
- Upgrade where the column already exists (a backstop ran first): the rung must not overwrite it.

---

### Task 1: Store the switch

**Files:**
- Modify: `lib/core/database/tables/diver_tables.dart` (column after `showTripCountryFlags`)
- Modify: `lib/core/database/migrations/helpers/country_flag_switches_migrations.dart` (new assert and seed for the one column)
- Modify: `lib/core/database/migrations/ladder/rungs_v340_onward.dart` (v413 rung), `lib/core/database/migrations/before_open_settings_columns.dart` (backstop), `lib/core/database/database.dart` (`currentSchemaVersion = 413`, `migrationVersions` entry)
- Modify: `lib/features/settings/data/repositories/diver_settings_repository.dart` (insert, update, read)
- Modify: `lib/features/settings/presentation/providers/settings_providers.dart` (`AppSettings.showDiveCenterCountryFlags`, constructor default `true`, `copyWith`, `setShowDiveCenterCountryFlags`, `showDiveCenterCountryFlagsProvider`)
- Modify: test fakes overriding `setShowTripCountryFlags`: `test/helpers/mock_providers.dart`, `test/features/insights/presentation/pages/records_page_test.dart`, `test/features/settings/presentation/pages/settings_page_test.dart`
- Regenerate: `tool/generate_sql_column_notes.dart` output
- Test: `test/core/database/migration_v413_dive_center_country_flags_test.dart` (new, modelled on the v396 test), `test/features/settings/data/repositories/diver_settings_repository_country_flags_test.dart`, `test/features/settings/presentation/providers/country_flags_setter_test.dart`, `test/features/settings/presentation/providers/every_setter_waits_for_load_test.dart`

**Interfaces:**
- Produces: `AppSettings.showDiveCenterCountryFlags: bool`, `SettingsNotifier.setShowDiveCenterCountryFlags(bool)`, `showDiveCenterCountryFlagsProvider: Provider<bool>`, Drift getter `showDiveCenterCountryFlags`.

- [ ] **Step 1: Write failing tests.** Migration test: `v413 is in the ladder and keeps the floor` (413 in `migrationVersions`, floor 411); `copies the sites switch when the rung adds the column` (from 412 with `show_country_flags = 0` gives 0, with 1 gives 1); `keeps a column that is already there` (carried value 0 with sites switch 1 stays 0); `a fresh database defaults it on`. Repository test: a saved `false` reads back `false`. Setter test and every-setter row for the new setter.
- [ ] **Step 2: Run them, expect failures** (`flutter test <those files>`; compile errors count).
- [ ] **Step 3: Implement**, then `dart run build_runner build --delete-conflicting-outputs` and `dart run tool/generate_sql_column_notes.dart`.
- [ ] **Step 4: Run the tests, expect PASS.**
- [ ] **Step 5: Commit** `feat(settings): store a dive center country flags switch`.

### Task 2: Sync and conflicts

**Files:**
- Modify: `lib/core/services/sync/diver_settings_flag_switches.dart` (add the key to `diverSettingsFlagSwitchKeys`; update its doc: a pre-v413 peer lacks it too)
- Modify: `lib/core/services/sync/sync_data_serializer.dart` (`'showDiveCenterCountryFlags': true` in the diver settings defaults)
- Modify: `lib/features/settings/presentation/conflicts/catalogue/diver_settings_fields.dart` (entry with `settings_conflict_field_showDiveCenterCountryFlags`)
- Modify: all 11 `lib/l10n/arb/app_*.arb` (conflict label), then `flutter gen-l10n`
- Test: `test/core/services/sync/sync_diver_settings_flag_switches_test.dart`, `test/features/settings/presentation/conflicts/profile_color_fields_test.dart`

**Interfaces:**
- Consumes: Task 1 column.

- [ ] **Step 1: Failing tests.** `withDerivedFlagSwitches` on `{'showCountryFlags': false, 'showDiveCountryFlags': true, 'showBuddyCountryFlags': true, 'showTripCountryFlags': true}` yields `showDiveCenterCountryFlags: false` and leaves the others; a payload carrying the key keeps it. Catalogue label test expects `'showDiveCenterCountryFlags': 'Country flags (dive centers)'`. A new-row apply test in the same file, if it has one for the trip key, gains the new key.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(sync): carry the dive center flags switch to and from older peers`.

### Task 3: Settings tile

**Files:**
- Modify: `lib/shared/widgets/country_flag.dart` (`FlagSection.diveCenters` mapped to `showDiveCenterCountryFlagsProvider`)
- Modify: `lib/features/settings/presentation/widgets/section_country_flags_tile.dart` (`'diveCenters' => FlagSection.diveCenters`; subtitle `settings_appearance_countryFlags_subtitle_diveCenters`, saver `setShowDiveCenterCountryFlags`; doc comment names five sections)
- Modify: 11 ARB files (subtitle), `flutter gen-l10n`
- Test: `test/features/settings/presentation/widgets/section_country_flags_tile_test.dart`, `test/shared/widgets/country_flag_test.dart`

- [ ] **Step 1: Failing tests.** `flagSectionFor('diveCenters') == FlagSection.diveCenters`; the tile for that section shows the subtitle and toggling it sets `showDiveCenterCountryFlags` to false; `shownFlagCode` for `diveCenters` with country "Mexico" gives `'MX'` when on and null when off.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.** The page already renders `SectionCountryFlagsTile` for any section `flagSectionFor` maps, so check `section_appearance_page.dart` needs no change.
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(settings): a country flags switch on the dive centers appearance page`.

### Task 4: Flags on dive center rows and header

**Files:**
- Modify: `lib/features/dive_centers/presentation/widgets/dive_center_list_content.dart` (`DiveCenterListTile` location row: `LocationWithFlag`, pin as `fallbackLeading`, keep `Expanded` and ellipsis)
- Modify: `lib/features/dive_centers/presentation/widgets/compact_dive_center_list_tile.dart` (line 2)
- Modify: `lib/features/dive_centers/presentation/widgets/dense_dive_center_list_tile.dart` (location column, `Align(centerEnd)` as `dense_site_list_tile.dart` does)
- Modify: `lib/features/dive_centers/presentation/pages/dive_center_detail_page.dart` (`_HeaderSection`: flag height 14, gap 8, pin fallback; it becomes a widget that can read the switch through `LocationWithFlag`; a `Semantics` label `"<displayLocation>, <country>"` when a flag is drawn and `displayLocation != country`)
- Test: `test/features/dive_centers/presentation/widgets/dive_center_country_flags_test.dart` (new)

**Interfaces:**
- Consumes: `FlagSection.diveCenters`, `showDiveCenterCountryFlagsProvider` (override in tests).

- [ ] **Step 1: Failing tests**, each pumping the real widget with the switch provider overridden: detailed, compact and dense rows for a center with country "Mexico" find one `CountryFlag(code: 'MX')`; with the switch off, none, and the detailed row finds `Icons.location_on_outlined`; a center with country "Atlantis" finds no flag and keeps the pin; the detail header for city "Cozumel", country "Mexico" finds the flag and a semantics label containing "Mexico", and with the switch off finds the pin.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the new test and the existing tests of the four touched widgets, expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-centers): show the country flag on dive center rows and header`.

### Task 5: Docs and checks

- [ ] Add one sentence on the flag and its switch to `docs/user/buddies-and-dive-centers.md` (dive centers part).
- [ ] `dart format .`, `flutter analyze` (whole repo), the test files changed above by path.
- [ ] Commit `docs(dive-centers): country flags in the user guide`.
