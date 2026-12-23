# Animal Groups Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A diver can log a group ("Turtle") from a translated built-in list or their own entry, and no species count includes it.

**Architecture:** A group is a `species` row with a new `is_group` column. One SQL fragment, `notGroupSql`, leaves groups out of every query that counts or ranks species; entities that list sightings carry `isGroup` so lists can badge, order and tally them. Matching rules live in `ImportedSpeciesResolver` and the repository, so imports, the picker and the shared site library agree.

**Tech Stack:** Flutter, Drift, Riverpod, flutter_test, ARB localisation.

**Spec:** `docs/design/specs/2026-12-23-animal-groups-design.md`

## Global Constraints

- One new column on `species`: `is_group`, bool, not null, default false. No existing row is rewritten; no existing catalogue entry becomes a group.
- Schema rung **470**. Before the first push, re-check main and the open PRs' diffs, and renumber if 470 is taken.
- `minimumCompatibleSchemaVersion` rises from 442 to the same number.
- `assets/data/species.json` goes to version **6** with the spec's 40 groups. Ids are `sp_group_<slug>` (`sp_group_turtle`, `sp_group_seal_or_sea_lion`).
- Rule: anything that counts or ranks species leaves groups out; anything that lists what was seen shows them, after the species. The picker is the exception: groups first within a category.
- Mixed lines read `3 species, 1 group`, or `1 group` alone.
- Every new string is in all 12 ARB files (ar de en es fr he hu it ja nl pt zh); `flutter gen-l10n` output is committed.
- Colours, type, spacing and radii come from `docs/developer/ui-conventions.md`.
- No additions to `database.dart` beyond the version, floor and rung list, or to `before_open.dart` (800-line guard).
- Tests run by file path only. `dart format .` and `flutter analyze` before each commit.

## Notes on the spec

- The dive editor no longer has its own "N species" summary. That string's only user is the data quality line, so changing it there covers both.
- `ExploreRepository.diveCountsBySubject` also ranks species. The spec does not name it, but its rule covers it: groups are left out.
- A category that holds only logged groups keeps its chip on the Species page, without a number. Otherwise the chip would vanish and those groups could not be filtered to.
- `watchOutingChanges` does not follow the `species` table, so it must, or Home would keep an old count after the switch is flipped.

## Review Focus

- A diver flips the switch on an entry with years of sightings: every count changes at once, and flipping back restores it (Task 4, `flipping the flag moves its past sightings`; Task 4, `outings tick when an entry becomes a group`).
- A custom group keeps a scientific name that arrived from another device: a sync apply must not fold it into the catalogue species (Task 1, `a group is never folded into a catalogue twin`).
- The diver renames the built-in Turtle group or resets the catalogue: it stays a group (Task 2, `reset keeps an in-use group a group`).
- Two entries share the name "Turtle", one species and one group: each import and each picker choice attaches to the right one (Task 3 tests).
- A dive, site or life list with groups only: no "0 species", no empty state, no "0" pin (Task 5, `groups only reads 1 group`; Task 7, `only groups shows the section`; Task 8, `a groups-only pin has no number`).

## File map

| File | Responsibility |
| --- | --- |
| `lib/core/database/migrations/helpers/species_group_migrations.dart` (new) | Adds the column, for rung and backstop |
| `lib/features/marine_life/data/species_group_sql.dart` (new) | `notGroupSql`, the one exclusion fragment |
| `lib/features/marine_life/presentation/species_tally_label.dart` (new) | "3 species, 1 group" |
| `lib/features/marine_life/presentation/widgets/species_group_badge.dart` (new) | The Group badge |
| `lib/features/marine_life/presentation/widgets/species_groups_section.dart` (new) | The Species page's Groups section |
| `tool/data/species_batches/groups_2026_12_localized.json` (new) | 40 names and descriptions in 12 languages |

---

### Task 1: The flag, its rung and sync

**Files:**
- Create: `lib/core/database/migrations/helpers/species_group_migrations.dart`
- Modify: `lib/core/database/tables/marine_life_tables.dart`, `lib/core/database/database.dart`, `lib/core/database/migrations/app_database_migrations.dart` (part), `ladder/rungs_v454_onward.dart`, `before_open_child_columns.dart`, `lib/features/marine_life/domain/entities/species.dart`, `species_repository.dart` (mappers, create, update, seed, reset), `seen_species_repository.dart`, `custom_species_twins.dart`, `species_seed_service.dart`, `species_edit_save_service.dart`, `lib/features/media/data/services/scratch_keeper.dart`, `lib/features/settings/presentation/conflicts/catalogue/site_trip_fields.dart`, `sql_column_notes.generated.dart` (run `tool/generate_sql_column_notes.dart`)
- Test: `test/core/database/migration_v470_species_group_test.dart`, `test/core/services/sync/sync_species_group_test.dart`, `test/core/services/sync/cross_version_roundtrip_test.dart`, `species_repository_test.dart`, `species_seed_service_test.dart`

**Interfaces:**
- Produces: `Species.isGroup` (`bool`, default false, in `copyWith` and `props`); `SpeciesRepository.createSpecies({..., bool isGroup = false})`; `updateSpecies` writes `isGroup`. Both store null scientific name and class when `isGroup` is true. `parseCatalog` reads JSON key `isGroup`, absent meaning false. `AppDatabase._assertSpeciesGroupColumn()`.

- [ ] **Step 1: Write the failing tests**

```dart
// migration_v470_species_group_test.dart, shaped like migration_v460
test('v470 is in the ladder and raised the floor', () {
  expect(AppDatabase.migrationVersions, contains(470));
  expect(AppDatabase.minimumCompatibleSchemaVersion, greaterThanOrEqualTo(470));
});
test('upgrading from v469 adds the flag as false and keeps the row', ...);   // is_group == 0, common_name kept
test('a database already carrying the flag keeps its value', ...);           // is_group == 1
test('beforeOpen adds the column when the rung was passed without it', ...); // user_version 470, no column

// sync_species_group_test.dart, through SyncDataSerializer.upsertRecord
test('a payload without the flag is a species when new here', ...);  // isGroup false
test('a payload without the flag keeps this device\'s flag', ...);   // isGroup stays true
test('a payload with the flag sets it', ...);                        // isGroup true
test('an edited built-in group exports its flag', ...);
test('a group is never folded into a catalogue twin', ...);          // custom row, isGroup true, scientific_name 'Chelonia mydas' survives foldCustomSpeciesTwins

// species_repository_test.dart
test('a group stores no scientific name or class', () async {
  final g = await repository.createSpecies(
    commonName: 'Spanish Lobster', scientificName: 'Scyllarides aequinoctialis',
    taxonomyClass: 'Malacostraca', category: SpeciesCategory.invertebrate, isGroup: true);
  final stored = (await repository.getSpeciesById(g.id))!;
  expect(stored.isGroup, isTrue);
  expect(stored.scientificName, isNull);
  expect(stored.taxonomyClass, isNull);
});
```

- [ ] **Step 2: Run them.** `flutter test test/core/database/migration_v470_species_group_test.dart test/core/services/sync/sync_species_group_test.dart test/features/marine_life/data/repositories/species_repository_test.dart`. Expected: compile failure on `isGroup`.
- [ ] **Step 3: Add `BoolColumn get isGroup => boolean().withDefault(const Constant(false))();`**, the helper (`_addColumnIfMissing('species', 'is_group', 'INTEGER NOT NULL DEFAULT 0')`), the rung, the backstop call, version 470, the rung list entry and the floor with a doc paragraph naming #5692. Run `dart run build_runner build --delete-conflicting-outputs`.
- [ ] **Step 4: Carry the flag** through the entity, both row mappers, `getSeenSpecies`, `_seedRows`, the reset's in-use update, `SpeciesEditSaveService.create` and the scratch keeper, which copies an Identify viewer's custom species into the logbook. `customSpeciesTwins` adds `AND is_group = 0`. The serializer needs no code: `_withLocalForOmitted` and `_withSchemaDefaults` already do both cases, and the tests prove it.
- [ ] **Step 5: Label the field** `isGroup` in the conflict catalogue with `settings_conflict_field_isGroup` ("Is a group"), and extend the projection and the floor comment in `cross_version_roundtrip_test.dart`.
- [ ] **Step 6: Run the tests again plus** `cross_version_roundtrip_test.dart`. Expected: PASS.
- [ ] **Step 7: Commit** `feat(marine-life): store whether a species entry is a group`

### Task 2: The 40 built-in groups

**Files:**
- Create: `tool/data/species_batches/groups_2026_12_localized.json`
- Modify: `assets/data/species.json`, `tool/src/species_tool_support.dart` (`renderScientificNames`), the 12 ARB files, the four generated lookups, `test/features/marine_life/data/species_catalog_asset_test.dart`, `test/features/marine_life/presentation/species_lookup_coverage_test.dart`, `test/features/reef/domain/services/species_gbif_keys_asset_test.dart`, `scripts/datasets/species_names/check_catalogue_names.py`
- Test: those, `test/tool/species_tool_support_test.dart`, `species_repository_seed_test.dart`

**Interfaces:**
- Produces: 40 rows with `"isGroup": true`, `"scientificName": null`, `"taxonomyClass": null`. `renderScientificNames` skips rows with no scientific name.

- [ ] **Step 1: Write the failing tests**

```dart
// species_catalog_asset_test.dart
test('the catalogue carries the 40 groups', () {
  final groups = catalog.where((r) => r['isGroup'] == true).toList();
  expect(raw['version'], 6);
  expect(groups, hasLength(40));
  for (final g in groups) {
    expect(g['id'], startsWith('sp_group_'));
    expect(g['scientificName'], isNull);
    expect((g['description'] as String).trim(), isNotEmpty);
  }
});
test('no group repeats another entry\'s name', ...);           // folded names unique against all rows
test('group counts per category match the design', ...);       // fish 15, shark 1, ray 3, turtle 1, mammal 3, invertebrate 12, coral 2, plant 2, other 1
test('every group is named in all 12 languages', ...);         // builtInSpeciesName non-empty per locale; Turtle in de is 'Meeresschildkröte'

// species_repository_seed_test.dart
test('an upgrade adds the groups and changes no edited row', ...);
test('reset keeps an in-use group a group', ...);
```

- [ ] **Step 2: Run them.** Expected: FAIL, version 5 and no groups.
- [ ] **Step 3: Write the batch file** (same shape as `bowmouth_2026_12_localized.json`), add the rows to the asset at version 6, then run `dart run tool/generate_species_arb_keys.dart tool/data/species_batches/groups_2026_12_localized.json`, `dart run tool/generate_species_lookups.dart` and `flutter gen-l10n`. Names are the everyday word a diver uses in each language, not a family name.
- [ ] **Step 4: Teach the catalogue checks about groups.** The scientific-name test, the GBIF 90% floor and `check_catalogue_names.py` skip rows with `isGroup`.
- [ ] **Step 5: Run the tests.** Expected: PASS.
- [ ] **Step 6: Commit** `feat(marine-life): add 40 built-in animal groups`

### Task 3: Names that clash: matching, imports, exports, agent access

**Files:**
- Modify: `species_repository.dart` (`findSpeciesByCommonName`, `findSpeciesByScientificName`, new `getOrCreateGroup`), `imported_species_resolver.dart`, `uddf_export_builders.dart`, `uddf_import_parsers.dart`, `uddf_sighting_species.dart`, `uddf_entity_importer.dart`, `site_document_bridge.dart`, `species_writes.dart`, `training_documents.dart`
- Test: `species_repository_lookup_test.dart`, `imported_species_resolver_test.dart`, `test/core/services/export/uddf/uddf_species_group_round_trip_test.dart`, the existing site document bridge and species writes tests, `test/features/species_id/data/services/` acceptor test

**Interfaces:**
- Consumes: `Species.isGroup`, `createSpecies(isGroup:)`.
- Produces: `Future<Species> SpeciesRepository.getOrCreateGroup({required String commonName, required SpeciesCategory category})`; `ImportedSpeciesResolver.resolve({..., bool? isGroup})`. UDDF element `<isgroup>true|false</isgroup>` inside `<spec>`, parsed to `spec['isGroup']` and `sighting['speciesIsGroup']`. Site document species key `isGroup`, written only when true. Agent document field `is_group`.

- [ ] **Step 1: Write the failing tests**

```dart
// species_repository_lookup_test.dart
test('namesakes read built-in species, own entries, then built-in groups', () async {
  // rows named 'Turtle': built-in group, custom species, built-in species
  final ids = (await repository.findSpeciesByCommonName('turtle')).map((s) => s.id);
  expect(ids, ['builtin-species', 'own', 'builtin-group']);
});
test('getOrCreateGroup reuses a group of that name', ...);
test('getOrCreateGroup makes a group beside a species of that name', ...);

// imported_species_resolver_test.dart
test('a scientific name never matches a group', () async {
  // built-in group 'Dolphin'; import 'Dolphin' / 'Coryphaena hippurus'
  expect(resolved.id, isNot('sp_group_dolphin'));
  expect(resolved.scientificName, 'Coryphaena hippurus');
});
test('a bare name prefers the diver\'s own entry over a built-in group', ...);
test('a bare name falls back to the built-in group', ...);
test('a file that says group matches only a group, else creates one', ...);
test('a file that says not a group never matches a group', ...);

// uddf_species_group_round_trip_test.dart
test('a custom group survives export and import', ...);          // isGroup true, no scientificname element
test('a species writes isgroup false', ...);
test('a file without isgroup leaves the flag unset', ...);       // spec has no 'isGroup' key

// site document bridge
test('a shared site keeps a custom group a group', ...);
test('a shared species with a scientific name skips a group namesake', ...);

// species writes
test('is_group is refused on a built-in entry', ...);            // BlockReason.notPermitted
test('making an entry a group clears its scientific name', ...);

// suggestion acceptor
test('a suggestion never resolves to a group', ...);
```

- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** Order namesakes by `CASE WHEN is_built_in = 1 AND is_group = 0 THEN 0 WHEN is_built_in = 0 THEN 1 ELSE 2 END, rowid`, which also corrects the Suunto import through `getOrCreateSpecies`. `findSpeciesByScientificName` adds `AND is_group = 0`. The bridge resolves through `ImportedSpeciesResolver` in place of its own two maps.
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(marine-life): match imported names to groups safely`

### Task 4: Leave groups out of every species count

**Files:**
- Create: `lib/features/marine_life/data/species_group_sql.dart`
- Modify: `insights_repository.dart` (3 queries), `insights_repository_home.dart` (2), `insights_repository_outings.dart` (select and stream), `insights_repository_map_measures.dart`, `observation_inputs_loader.dart`, `species_map_repository.dart` (`getSitePins`), `connections_membership_sql.dart`, `entity_search_field.dart`, `explore_repository.dart`, `species_gallery_repository.dart` (`practicePool`), `species_practice_page.dart`, `life_list_summary.dart`, `newest_species.dart`, `species_chip_counts.dart`
- Test: `test/features/marine_life/data/species_group_counts_test.dart` (new) and the existing test beside each file above

**Interfaces:**
- Produces: `String notGroupSql(String speciesIdSql)` returning `'$speciesIdSql NOT IN (SELECT id FROM species WHERE is_group = 1)'`. `SpeciesChipCounts.groupOnlyCategories` (`Set<SpeciesCategory>`).

- [ ] **Step 1: Write the failing test.** One logbook, every count, so no two screens can disagree: dive 1 at site A logs species X and group G; dive 2 at site B logs group G only.

```dart
test('every count reads one species', () async {
  expect(await insights.getUniqueSpeciesCount(), 1);
  expect((await insights.getMostCommonSightings()).map((r) => r.id), ['x']);
  expect((await insights.getBestSitesForMarineLife()).map((r) => (r.id, r.count)), [('a', 1)]);
  expect(await insights.getSpeciesFirstSeenSince(since: DateTime(2000)), 1);
  expect((await insights.getRecentSpeciesSightings(recentDives: 10, limit: null)).map((s) => s.id), ['x']);
  expect((await insights.getOutingDives()).expand((d) => d.speciesIds).toSet(), {'x'});
  expect(await insights.getSiteMapSpecies(), {'a': {'x'}});
  expect({for (final p in await map.getSitePins()) p.siteId: p.speciesCount}, {'a': 1, 'b': 0});
  expect(await explore.diveCountsBySubject(ParsedSubject.species, null), {'x': 1});
});
test('flipping the flag moves its past sightings', ...);         // count 2 with G a species, 1 as a group, 2 again
test('outings tick when an entry becomes a group', ...);         // watchOutingChanges emits on updateSpecies
```

  In the existing files: `summarizeLifeList`, `newestSpecies` and `countSpeciesChips` ignore groups; `groupOnlyCategories` names a category holding only groups; the observation loader yields no group; Connections' species nodes and translated search have no group; `practicePool` has no group even with tagged photos.
- [ ] **Step 2: Run them.** Expected: FAIL with G counted.
- [ ] **Step 3: Implement.** SQL reads use `notGroupSql`. `getSitePins` keeps its join and counts `COUNT(DISTINCT CASE WHEN <not a group> THEN s.species_id END)`, so site B keeps its pin at 0. The life list functions filter inside themselves, so every caller agrees. `watchOutingChanges` adds `_db.species`.
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(marine-life): leave groups out of species counts`

### Task 5: Lists that show groups, and lines that name both

**Files:**
- Create: `lib/features/marine_life/presentation/species_tally_label.dart`
- Modify: `species.dart` (`Sighting`, `SiteSpeciesSummary`, `SiteSpeciesEntry`), `species_repository.dart` (sighting and site reads select `sp.is_group`), every place that builds a `Sighting` from a `Species` (`sightings_editor.dart`, `apply_edited_sighting.dart`, `dive_sightings_sitting.dart`), `species_display.dart`, `site_species_suggestions.dart`, `site_species_chip_groups.dart`, `site_marine_life_section.dart`, `dive_detail_sightings_section.dart`, `itinerary_day_card.dart`, `trip_day_sections.dart`, `diver_data_sql.dart`, `diver_data_summary.dart` and `diver_data_description.dart`
- Test: `test/features/marine_life/presentation/species_tally_label_test.dart`, `species_display_test.dart`, `site_species_suggestions_test.dart`, `dive_detail_sightings_list_test.dart`, `itinerary_day_card_test.dart`, `trip_day_sighting_chips_test.dart`, the data quality description and SQL tests

**Interfaces:**
- Produces: `isGroup` (default false) on `Sighting`, `SiteSpeciesSummary`, `SiteSpeciesEntry`, `SiteSpeciesSuggestion`, `SiteSpeciesChipData`. `String speciesTallyLabel(AppLocalizations l10n, {required int species, required int groups})`. `DiverDataSummary.groups`. Keys `marineLife_groupsCount` (`{count, plural, =1{1 group} other{{count} groups}}`) and `marineLife_speciesAndGroups` (`{species}, {groups}`).

- [ ] **Step 1: Write the failing tests**

```dart
test('both are named', () => expect(speciesTallyLabel(en, species: 3, groups: 1), '3 species, 1 group'));
test('groups only reads 1 group', () => expect(speciesTallyLabel(en, species: 0, groups: 1), '1 group'));
test('species only reads as before', () => expect(speciesTallyLabel(en, species: 1, groups: 0), '1 species'));
test('groups follow every species of the dive', ...);         // sightingsInDisplayOrder: [coral species, fish species, fish group]
test('suggestions put groups after species', ...);            // within sighted, and within expected only
```

  Widget and data tests: the dive heading reads `3 species, 1 group`; the day card reads `2 photos · 1 species, 1 group` and counts a group seen on two dives once; day chips and site chips draw groups last (site chips: last within their category); the data quality line reads `1 group` for a dive with only a group; changing a sighting from group to species updates the heading before Save.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** The three lines use `speciesTallyLabel`, whose species part reuses `trips_day_speciesCount`. `sighting_count` in the data quality SQL becomes species only, beside a new `group_count`; the summary is empty only when both are 0.
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(marine-life): name groups beside species in summaries`

### Task 6: Picking and creating a group

**Files:**
- Create: `lib/features/marine_life/presentation/widgets/species_group_badge.dart`
- Modify: `species_display.dart`, `species_picker_sheet.dart`, `species_picker_dialog.dart`, `species_catalog_tile.dart`, `species_lookup.dart`, `species_lookup_sheet.dart`
- Test: `species_picker_sheet_test.dart`, `species_picker_sheet_lookup_test.dart`, `species_picker_dialog_test.dart`, `species_lookup_sheet_test.dart`, `edit_sighting_change_species_test.dart`, `species_display_test.dart`

**Interfaces:**
- Consumes: `getOrCreateGroup`.
- Produces: `SpeciesGroupBadge` (const, label `marineLife_groupBadge` "Group"); `SpeciesLookupCreateGroup extends SpeciesLookupOutcome`; button key `lookup_create_group`, label `marineLife_lookup_createGroup` "Create as a group".

- [ ] **Step 1: Write the failing tests**

```dart
test('groups lead their category', ...);                       // speciesInDisplayOrder and withLocalizedSpeciesMatches: Turtle, then Green Sea Turtle, Hawksbill Turtle
testWidgets('a group row shows the badge, not a scientific name', ...);
testWidgets('Create as a group adds a group and offers the sighting', ...);  // 'Spanish Lobster', isGroup true
testWidgets('Create as a group is hidden with no typed name', ...);          // allowCreateWithout false
testWidgets('changing a sighting to a group is accepted', ...);
testWidgets('the expected species picker badges a group', ...);
```

- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** `speciesInDisplayOrder` groups by `(category, isGroup)` with groups first. `SpeciesCatalogTile` shows the badge as its subtitle, which also covers the manage page and Global Search. The new group's category is `other`, as create without lookup.
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(marine-life): pick and create groups when logging`

### Task 7: The Species page, a group's page and its editor

**Files:**
- Create: `lib/features/marine_life/presentation/widgets/species_groups_section.dart`
- Modify: `species_master_pane.dart`, `species_grouped_view.dart`, `species_category_chips.dart`, `species_card.dart`, `seen_species_tile.dart`, `species_page.dart`, `life_list_summary_pane.dart`, `species_detail_page_layout.dart`, `species_edit_fields.dart`, `species_header_card_editor.dart`
- Test: `species_page_test.dart`, `species_card_test.dart`, `seen_species_tile_test.dart`, `species_category_chips_test.dart`, `species_detail_page_layout_test.dart`, `species_detail_page_unlock_test.dart`, `species_detail_page_new_test.dart`, `species_practice_page_test.dart`, `life_list_summary_pane_test.dart`

**Interfaces:**
- Consumes: `SpeciesGroupBadge`, `SpeciesChipCounts.groupOnlyCategories`.
- Produces: `SpeciesGroupedView.groupEntries` (`List<SeenSpecies>`, default empty), drawn last by a sliver section with key `species_groups_section`, heading `marineLife_speciesPage_groupsTitle` "Groups" and note `marineLife_speciesPage_groupsNote` "Not counted as species". `speciesIsGroupField` (`EditField<Species, bool>`, id `isGroup`, header card), switch key `species_header_is_group`, label `marineLife_speciesEdit_isGroupLabel` "This is a group, not a species".

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('groups sit after the species with their note', ...);
testWidgets('no group logged, no section', ...);
testWidgets('only groups shows the section', ...);               // not the empty state, not the no-match text
testWidgets('search, category and without photo apply to groups', ...);
testWidgets('grouped by trip, groups stay in one last section', ...);
testWidgets('a group only category keeps a chip without a number', ...);
testWidgets('a group card reads Group, never New', ...);         // and says so to a screen reader
testWidgets('a group page shows no rarity chip or class', ...);
testWidgets('the switch is absent on a built-in entry', ...);
testWidgets('the switch hides scientific name, class and lookup', ...);
testWidgets('switching off before saving restores the typed values', ...);
testWidgets('saving a group stores neither name nor class', ...);
testWidgets('practice skips a group with tagged photos', ...);
```

- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** The pane splits its filtered entries by `isGroup`. The editor hides fields and leaves the session's typed values alone; the repository drops them on save (Task 1).
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(marine-life): show groups in their own section`

### Task 8: The species map

**Files:**
- Modify: `species_map_markers.dart`, `species_map_page.dart`, `species_map_list_pane.dart`, the site card
- Test: `species_map_page_test.dart`, `test/features/marine_life/presentation/widgets/species_map/`

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('a groups-only pin has no number', ...);             // one SiteSpeciesMarker, its Icon(MdiIcons.fish), no Text('0')
testWidgets('the side list badges groups after the species', ...);
testWidgets('a site card lists its groups after its species', ...);
testWidgets('picking a group maps its sites', ...);
```

- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** `SiteSpeciesMarker` with `speciesCount` 0 draws its circle at the smallest size with `MdiIcons.fish` and no number.
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(marine-life): keep groups on the species map`

### Task 9: User guide

**Files:** Modify `docs/user/marine-life-and-photos.md`, `docs/user/agent-access.md` (the `is_group` field) and `docs/user/statistics.md` (one line: groups are not counted).

- [ ] **Step 1: Write a "Groups" section**: what a group is, logging one, making your own, changing it to a species later, and why it is not counted.
- [ ] **Step 2: Run** `python3.14 scripts/checks/check_docs_links.py`. Expected: ok on all rules.
- [ ] **Step 3: Commit** `docs(marine-life): explain animal groups`
