# Buddy Name Suffix Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (native, in session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An optional per-buddy suffix (`Test Buddy` + `Egypt`) shown in muted brackets wherever a buddy is displayed or picked, never where the real name is needed, with initials from the name only.

**Architecture:** A nullable `buddies.name_suffix` column (v447) mapped to `Buddy.nameSuffix`. Display goes through one widget (`BuddyName`) for styled text and one string helper (`Buddy.labelWithSuffix` / `buddyLabel(name, suffix)`) for plain strings; SQL-backed lists select the column. Real-name sites keep reading `name` and are not touched.

**Tech Stack:** Flutter, Riverpod, Drift (SQLite), xml (UDDF), flutter_test.

**Spec:** `docs/design/specs/2026-12-16-buddy-name-suffix-design.md`

## Global Constraints

- Column: `buddies.name_suffix TEXT NULL`, schema v447 (`currentSchemaVersion` 446 -> 447), additive, floor does not move, re-asserted in beforeOpen.
- Stored value is trimmed; blank is stored as null. Max 60 characters (editor and agent API).
- Label format, exactly: `'$name ($suffix)'`; just `name` when the suffix is null or blank.
- Avatar initials stay `Buddy.initialsOf(name)`.
- Real name only (never the suffix): UDDF `<name>`, CSV, Excel, PDF, signature signer name and the name shown to the signer, certificate instructor name, credential rules, planner mission member, equipment location name, query name index, refine-people autocomplete, and every name match (`resolveByName`, duplicate checker, Suunto/MacDive mappers, `buddy_name_matcher`, legacy conversion planner, profile link, dive mirror match, card matcher).
- Buddy cards (swap codec) never carry the suffix.
- All new UI copy is localized in every arb file; colours, type and spacing from `docs/developer/ui-conventions.md`. No em-dashes anywhere.
- Run only the test files you add or change, by path. `dart format .` and `flutter analyze` before each commit.

## Review Focus

1. **An edit that never touches the suffix must keep it**: every whole-entity rebuild (`buddy_edit_fields._with`, merge `_merged`, merge repository update and undo re-insert, `clearPhoto`, `clearLinkedDiver`) carries `nameSuffix`. Tests in Tasks 1, 4 and 5.
2. **A whitespace-only suffix** (`"  "`) shows no brackets and is stored as null. Tests in Tasks 1 and 4.
3. **A long name plus a long suffix in a narrow tile** truncates without overflow. Test in Task 3 (phone width, 60-char suffix).
4. **A name that is only brackets** (`(Egypt)`) or has nested brackets never offers "Move to suffix". Test in Task 4.
5. **An old peer that omits `name_suffix` in a sync payload** keeps the local value. Test in Task 1.

---

### Task 1: Column, entity, persistence and sync

**Files:**
- Modify: `lib/core/database/tables/buddy_tables.dart` (column after `name`, `///` doc comment: "An optional label shown after the name to tell buddies with the same name apart (v447, issue #5795). Never part of the name.")
- Modify: `lib/core/database/database.dart` (`currentSchemaVersion = 447`; `migrationVersions` gets `447` with a comment)
- Modify: `lib/core/database/migrations/helpers/buddy_migrations.dart` (`_assertBuddyNameSuffixColumn()` -> `_addColumnIfMissing('buddies', 'name_suffix', 'TEXT')`)
- Modify: `lib/core/database/migrations/ladder/rungs_v340_onward.dart` (`if (from < 447) ...; reportProgress();` after v446)
- Modify: `lib/core/database/migrations/before_open_child_columns.dart` (call beside `_assertBuddyCountryColumns`)
- Modify: `lib/features/buddies/domain/entities/buddy.dart`
- Modify: `lib/features/buddies/data/repositories/buddy_repository.dart` (create, update, `_mapRowToBuddy`)
- Modify: `lib/features/buddies/data/repositories/buddy_merge_repository.dart` (`_mapRowToBuddy`, undo re-insert, `_updateBuddyRow`)
- Modify: `lib/features/dive_log/data/services/dive_mirror_service.dart` (copied buddy carries the suffix; match stays on name)
- Modify: `lib/features/settings/presentation/conflicts/catalogue/people_planning_fields.dart` (`'nameSuffix'` as `FieldKind.shortText`) + arb key `settings_conflict_field_nameSuffix` ("Name suffix")
- Test: `test/core/database/migration_v447_buddy_name_suffix_test.dart`, `test/features/buddies/domain/entities/buddy_name_suffix_test.dart`, `test/features/buddies/data/repositories/buddy_repository_name_suffix_test.dart`, `test/core/services/sync/sync_buddy_name_suffix_old_peer_test.dart`

**Interfaces:**
- Produces: `Buddy.nameSuffix` (`String?`); `Buddy.copyWith({String? nameSuffix, bool clearNameSuffix = false})`; `String get labelWithSuffix`; top-level `String buddyLabel(String name, String? suffix)` in `buddy.dart` (the one formatter, also used by SQL-backed lists); `static String? normalizeNameSuffix(String? raw)` (trim, blank -> null).

- [ ] **Step 1: Write failing tests**
  - Entity: `buddyLabel('Test Buddy', 'Egypt') == 'Test Buddy (Egypt)'`; `buddyLabel('Test Buddy', '  ') == 'Test Buddy'`; `buddyLabel('Test Buddy', null) == 'Test Buddy'`; `Buddy(name: 'Test Buddy', nameSuffix: 'Egypt').initials == 'TB'`; `copyWith(notes: 'x')` keeps `nameSuffix`; `copyWith(clearNameSuffix: true).nameSuffix == null`; `clearPhoto()` and `clearLinkedDiver()` keep it; two buddies differing only in suffix are not equal; `normalizeNameSuffix('  Egypt ') == 'Egypt'`, `normalizeNameSuffix(' ') == null`.
  - Migration (copy `migration_v446_plan_overhead_test.dart`): a v446 database gains `name_suffix`, existing rows read null, beforeOpen re-adds it if missing.
  - Repository (in-memory DB): create with `nameSuffix: ' Egypt '` stores `'Egypt'`; update with `'  '` stores null; read maps it back; merge repository update and undo keep it.
  - Sync (copy `sync_buddy_country_old_peer_test.dart`): a payload without the key keeps the local `name_suffix`; one with it applies.
- [ ] **Step 2: Run them, expect failures** (`flutter test <each file>`; compile errors on `nameSuffix`).
- [ ] **Step 3: Implement** the column, rung, backstop, entity field everywhere `Buddy(` is built in `buddy.dart` plus `props`, repository and merge-repository mapping (normalize on write), mirror copy, conflict catalogue entry and arb key in every locale; regenerate Drift (`dart run build_runner build --delete-conflicting-outputs`, unfiltered, background) and l10n (`flutter gen-l10n`).
- [ ] **Step 4: Run the four test files and `test/features/settings/presentation/conflicts/conflict_field_catalogue_coverage_test.dart`, expect PASS.**
- [ ] **Step 5: Commit** `feat(buddies): store an optional name suffix per buddy` (stage explicit paths; never `test/_pr_shots/`).

### Task 2: Search matches the suffix

**Files:**
- Modify: `lib/features/buddies/data/repositories/buddy_repository.dart` (`searchBuddies` WHERE and bound variables; `getAllBuddiesWithDiveCount` search conditions and variables)
- Modify: `lib/features/buddies/query/buddy_query_entity.dart` (`textSearchSql` adds `search_fold({r}.name_suffix) LIKE ? ESCAPE '\\'`)
- Modify: `lib/features/dive_log/query/dive_query_entity.dart:315-317` (dive text search over buddy names also folds `name_suffix`)
- Modify: `lib/features/buddies/presentation/widgets/buddy_pick_sheet.dart:53`, `lib/features/media/presentation/widgets/people_tags/person_picker_sheet.dart:70` (client filters fold `labelWithSuffix`)
- Test: `test/features/buddies/data/repositories/buddy_repository_name_suffix_test.dart` (extend), `test/features/buddies/query/buddy_query_name_suffix_test.dart`, existing `buddy_pick_sheet_test.dart`

**Interfaces:** Consumes `Buddy.labelWithSuffix` (Task 1).

- [ ] **Step 1: Failing tests:** `searchBuddies('egypt')` returns the buddy named `Test Buddy` with suffix `Egypt` and not the one with `Mexico`; same for the with-dive-count search; the buddy query text search and a dive text search for `egypt` find the buddy / its dive; the pick sheet filter `egy` keeps the Egypt buddy.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** (keep placeholder counts in step with the new `?`).
- [ ] **Step 4: Run the files plus `test/features/query/query_registry_guards_test.dart`, expect PASS.**
- [ ] **Step 5: Commit** `feat(buddies): find buddies by their name suffix`.

### Task 3: BuddyName widget and the buddy screens

**Files:**
- Create: `lib/features/buddies/presentation/widgets/buddy_name.dart`
- Modify: `buddy_list_tile.dart` (title `Text.rich` gets the suffix span before the flag span; semantics labels use `labelWithSuffix`), `compact_buddy_list_tile.dart`, `dense_buddy_list_tile.dart`, `buddy_summary_widget.dart`, `lib/features/global_search/presentation/widgets/global_search_rows.dart` (via compact tile), `buddy_picker.dart` (row title, selected `InputChip` label, role dialog titles use `labelWithSuffix`), `buddy_pick_sheet.dart:101`, `buddy_gear_section.dart`
- Modify: `lib/features/buddies/domain/constants/buddy_field.dart:201` (`buddyName => entity.buddy.labelWithSuffix`, feeds table Name column and card title slot)
- Modify: `buddy_detail_page.dart` (app bar `labelWithSuffix`; profile header name then a muted suffix subtitle line), `buddy_detail_page_header.dart` (same), `buddy_detail_page_editing.dart:235` delete dialog (`labelWithSuffix`)
- Test: `test/features/buddies/presentation/widgets/buddy_name_test.dart`, extend `buddy_list_tile_test.dart`, `compact_buddy_list_tile_test.dart`, `dense_buddy_list_tile_test.dart`, `buddy_picker_test.dart`, `buddy_detail_page_test.dart`

**Interfaces:**
- Consumes: `buddyLabel`, `Buddy.labelWithSuffix`.
- Produces: `class BuddyName extends StatelessWidget { const BuddyName({required String name, String? suffix, TextStyle? style, int? maxLines = 1, TextOverflow overflow = TextOverflow.ellipsis, List<InlineSpan> trailing = const []}); factory BuddyName.of(Buddy b, {...}) }`. Suffix span: same font size, `FontWeight.normal`, `colorScheme.onSurfaceVariant`. Semantics label = `buddyLabel(name, suffix)`.

- [ ] **Step 1: Failing tests:** `BuddyName` with suffix renders one `RichText` whose plain text is `Test Buddy (Egypt)` and whose suffix span colour is `onSurfaceVariant`; without suffix it is `Test Buddy`; at 320 px wide with a 40-char name and 60-char suffix no overflow exception; list tile shows `TB` and `Test Buddy (Egypt)`; table field extract gives `Test Buddy (Egypt)`; detail header shows `Test Buddy` and `Egypt` as separate texts; picker chip label text `Test Buddy (Egypt)`.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the changed test files, expect PASS.**
- [ ] **Step 5: Commit** `feat(buddies): show the name suffix on buddy lists, pickers and detail`.

### Task 4: Editor field and move-to-suffix offer

**Files:**
- Modify: `lib/features/buddies/presentation/editing/buddy_edit_fields.dart` (`_with()` carries `nameSuffix`; new `buddyNameSuffixField` EditField next to `buddyNameField`)
- Modify: `lib/features/buddies/presentation/editing/buddy_header_card_editor.dart` (Suffix `TextField` under Name, `maxLength: 60`, hint; offer button), `buddy_edit_cards.dart`, `buddy_new_sitting.dart`
- Create: `lib/features/buddies/domain/services/name_suffix_split.dart`
- arb keys: `buddies_field_nameSuffix` ("Suffix"), `buddies_field_nameSuffix_hint` ("Tells buddies with the same name apart"), `buddies_edit_moveToSuffix` ("Move \"{suffix}\" to suffix")
- Test: `test/features/buddies/domain/services/name_suffix_split_test.dart`, `test/features/buddies/presentation/editing/buddy_name_suffix_editor_test.dart`

**Interfaces:**
- Produces: `({String name, String suffix})? splitTrailingSuffix(String name)` using `^(.*\S)\s*\(([^()]+)\)\s*$`, trimming both parts; null when no match or either part is blank.

- [ ] **Step 1: Failing tests:** split `Test Buddy (Egypt)` -> (`Test Buddy`, `Egypt`); `Test Buddy ( Egypt )` -> `Egypt`; `(Egypt)` -> null; `Bob (a (b))` -> null; `Bob` -> null; `Bob ()` -> null. Editor: typing a suffix and saving stores it; editing notes keeps an existing suffix; offer visible for `Test Buddy (Egypt)` with empty suffix, hidden once a suffix exists; tapping it sets the name field to `Test Buddy` and suffix to `Egypt` without saving; a whitespace-only suffix saves as null.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement**; regenerate l10n.
- [ ] **Step 4: Run the test files plus `test/features/buddies/presentation/pages/buddy_edit_routes_test.dart`, expect PASS.**
- [ ] **Step 5: Commit** `feat(buddies): edit the name suffix and move a bracketed hint into it`.

### Task 5: Merge page

**Files:**
- Modify: `buddy_merge_page.dart` (suffix controller), `buddy_merge_form_controller.dart` (init from first candidate with a non-blank suffix; candidate label `labelWithSuffix`), `buddy_merge_page_fields.dart` (suffix field after name; initials still from the name controller), `buddy_merge_page_save.dart` (`_merged()` carries normalized suffix)
- Test: `test/features/buddies/presentation/pages/buddy_merge_name_suffix_test.dart`

- [ ] **Step 1: Failing tests:** merging `A` (no suffix) and `B` (`Egypt`) pre-fills `Egypt`; candidate list shows `Test Buddy (Egypt)`; saved merged buddy has the edited suffix; avatar shows `TB`.
- [ ] **Step 2: Run, expect FAIL.** **Step 3: Implement.** **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(buddies): choose the name suffix when merging buddies`.

### Task 6: Dive log surfaces

**Files:**
- Modify: `lib/features/dive_log/domain/services/dive_participant_names.dart` (add `resolvedBuddyLabels` and `resolvedDiveMasterLabels` beside the name-only functions, sharing one joiner with a `labelOf` parameter)
- Modify: `lib/core/constants/dive_field_extractor.dart:158-160` (list columns use the label variants; exports keep calling the name-only ones)
- Modify: `dive_detail_buddies_section.dart:118-122` (`BuddyName`), `lib/features/signatures/presentation/widgets/buddy_signature_card.dart:79` (`BuddyName`; signer name untouched), `bulk_dive_edit_page_collections.dart:615`, `lib/features/dive_log/query/dive_cell_filter_options.dart:331`, `active_filter_chips.dart:198-206`
- Test: `test/features/dive_log/domain/services/dive_participant_names_test.dart` (extend), `test/core/constants/dive_field_extractor_name_suffix_test.dart`, `test/features/dive_log/presentation/widgets/dive_detail/dive_detail_buddies_section_test.dart` (extend), CSV writer test asserting `Test Buddy` without `(Egypt)`

- [ ] **Step 1: Failing tests:** list Buddy column `Test Buddy (Egypt)`; Dive Master column the same for a dive-guide role; `CsvDivesWriter` output contains `Test Buddy` and not `Egypt`; detail section and signature card show the suffix; stored signature `signerName` is `Test Buddy`.
- [ ] **Step 2: Run, expect FAIL.** **Step 3: Implement.** **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-log): show buddy name suffixes in dive lists and details`.

### Task 7: The long tail of SQL-backed and picker lists

**Files:**
- Modify: `lib/features/insights/data/repositories/insights_repository.dart:1804-1830` and `observation_inputs_queries.dart:90-96` (select `b.name_suffix`; item label via `buddyLabel`)
- Modify: `lib/features/media/data/repositories/media_people_repository.dart:72` (+ `buddyNameSuffix` on the row class; chips, tag editor and face box layer use it), `people_tag_viewer_mixin.dart`, `add_to_dive_offer.dart`, `person_picker_sheet.dart:118-120`, `media_people_filter_picker.dart:113`, `media_people_summary.dart:24`
- Modify: `lib/features/connections/data/connections_node_sql.dart:16`, `lib/features/documents/data/repositories/document_repository.dart:269` (label SQL `b.name || CASE WHEN TRIM(COALESCE(b.name_suffix,'')) = '' THEN '' ELSE ' (' || TRIM(b.name_suffix) || ')' END`)
- Modify: `buddy_conversion_repository.dart:40` + `MatchCandidate` + `buddy_candidate_picker_sheet.dart`
- Modify display only (stored value stays `name`): `instructor_picker_field.dart:104-105`, `lib/features/planner/presentation/mission/buddy_picker_sheet.dart:54`, `equipment_seller_field.dart:89`, `move_equipment_sheet.dart:228`, `equipment_location_detail_page.dart:64`
- Test: one test per changed repository query (label carries the suffix), plus `instructor_picker_field_test.dart` asserting the stored instructor name is `Test Buddy` while the option reads `Test Buddy (Egypt)`; mission picker same.

- [ ] **Step 1: Failing tests** as listed. **Step 2: Run, expect FAIL.** **Step 3: Implement.** **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(buddies): show name suffixes in rankings, photos, graph and pickers`.

### Task 8: UDDF owner-restore round trip

**Files:**
- Create: `lib/core/services/export/uddf/uddf_buddy_name_suffixes.dart` (`abstract final class UddfBuddyNameSuffixes { static const section = 'buddynamesuffixes'; static void write(XmlBuilder b, Iterable<Buddy> buddies); static Map<String, String> parse(XmlElement submersion); }`, writing `<buddynamesuffix buddyref="buddy_ID">Egypt</buddynamesuffix>` only for non-blank suffixes)
- Modify: `uddf_export_builders.dart` `buildApplicationData` (new `List<Buddy>? buddies` parameter, written beside certifications), `uddf_full_export_service.dart` (passes buddies; the trimmed `uddf_export_service.dart` passes none)
- Modify: `uddf_full_import_service.dart` (after parsing `<submersion>`, put `nameSuffix` into `buddyMap[ref]`), `lib/features/dive_import/data/services/uddf_entity_importer.dart:1404` (`nameSuffix: buddyData['nameSuffix'] as String?`)
- Test: `test/core/services/export/uddf/uddf_buddy_name_suffix_round_trip_test.dart`

- [ ] **Step 1: Failing tests:** full export of `Test Buddy`/`Egypt` has `<name>`-side text `Test Buddy` only and a `buddynamesuffix` with `Egypt`; importing it creates the buddy with `nameSuffix == 'Egypt'`; the trimmed export contains no `Egypt` anywhere; a file without the section imports with null suffix.
- [ ] **Step 2: Run, expect FAIL.** **Step 3: Implement.** **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(buddies): keep name suffixes in the full UDDF backup`.

### Task 9: Agent access

**Files:**
- Modify: `lib/features/agent_access/data/writes/families/buddy_writes.dart` (`'name_suffix': FieldCodec.text(maxLength: 60, nullable: true)`; create and update companions, normalized)
- Modify: `lib/features/agent_access/data/documents/training_documents.dart` (`buddyDocument` adds `'name_suffix'`), `dive_document.dart:193` (buddy entry adds `'name_suffix'`)
- Regenerate: `dart run tool/generate_sql_column_notes.dart`
- Test: `test/features/agent_access/data/writes/buddy_writes_test.dart` (extend), `test/features/agent_access/data/resources/schema_resource_test.dart`

- [ ] **Step 1: Failing tests:** create with `name_suffix: 'Egypt'` stores it; update to null clears it; a 61-char value is rejected; buddy and dive documents include `name_suffix`.
- [ ] **Step 2: Run, expect FAIL.** **Step 3: Implement, regenerate notes.** **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(agent-access): read and write a buddy's name suffix`.

### Task 10: After screenshots

- [ ] Update `test/_pr_shots/buddy_suffix_shots_test.dart` for the after stage (name + `nameSuffix`), run with `--update-goldens --dart-define=STAGE=after`, check each PNG, copy to the scratchpad, then delete `test/_pr_shots/` before pushing.
