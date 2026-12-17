# Buddy groups and buddy tags Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, in this session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a diver organise buddies into named groups (optionally a dive centre's people) and tag them, group the Buddies list by either, and lead the dive buddy picker with the dive centre's people.

**Architecture:** Two new tables (`buddy_groups`, `buddy_group_members`) plus a `buddy_tags` junction registered as a new tag scope, all synced as clockless children per #1769, in one schema rung (v447). Pure Dart grouping and picker-section builders sit under `lib/features/buddies/domain/` and are unit-tested; widgets in new files consume them, so the oversized `buddy_list_content.dart` and `buddy_picker.dart` only gain call sites.

**Tech Stack:** Flutter, Drift (SQLite), Riverpod, go_router, the project's sync serializer and tag scope registry.

**Spec:** `docs/design/specs/2026-12-16-buddy-groups-and-tags-design.md`

## Global Constraints

- Schema goes from 446 to **447**. Table classes in `lib/core/database/tables/`, rung bodies in `lib/core/database/migrations/` (a new part file); `database.dart` only gains the table list entries, the version bump and the rung's number in the version list.
- Every new table syncs with an `hlc` column; members are clockless children of the group, buddy tag links of the buddy: a child change never re-stamps its parent.
- `buddy_groups.diver_id` is never null; every group read filters by the active diver id.
- Existing tags do not gain the buddy scope (`applies_to_buddies` default 0).
- UI uses `docs/developer/ui-conventions.md` APIs, no literal colours, spacing or radii; every string localised in all 13 arb files (`app_en.arb` plus ar, de, es, fr, he, hu, it, ja, nl, pt, zh), then `flutter gen-l10n`.
- `buddy_picker.dart`, `buddy_list_content.dart` and `dive_center_detail_page.dart` gain call sites only; new code goes in new files under 400 lines where possible, 800 max.
- No em-dashes in code, comments, docs or commits. No AI attribution anywhere.
- Local test runs: only the test files a task wrote or changed, by path (the pre-push hook runs the guards).

## Review Focus

1. A buddy in two groups in the grouped list: keyboard navigation keys must be unique per row, selection must count the buddy once. Test: Task 7, `grouped list gives a buddy in two groups unique row keys and one selection`.
2. A favourite who is in the shop group appears once in the picker (under the shop), never twice. Test: Task 10, `favourite in a linked group shows only in the group section`.
3. Profile B never sees profile A's groups through an ownerless buddy or centre. Test: Task 3, `groupsForBuddy returns only the active diver's groups for an ownerless buddy`, and Task 11, `people section ignores another profile's group`.
4. Merging two buddies who are both in the same group leaves one membership, and undo restores both rows. Test: Task 5, `merge drops a duplicate membership and undo restores it`.
5. Search in the picker with a linked group flattens to one list (no section headers, no duplicates). Test: Task 10, `searching flattens shop sections`.

---

### Task 1: Schema v447

**Files:**
- Create: `lib/core/database/tables/buddy_group_tables.dart` (`BuddyGroups`, `BuddyGroupMembers`, `BuddyTags`)
- Create: `lib/core/database/migrations/helpers/buddy_group_migrations.dart` (part of `app_database_migrations.dart`)
- Modify: `lib/core/database/tables/tag_tables.dart` (`appliesToBuddies` after `appliesToCenters`)
- Modify: `lib/core/database/tables/diver_settings_tables.dart` (`buddyListGroupBy` after `certificationListGroupBy`)
- Modify: `lib/core/database/migrations/helpers/tag_migrations.dart` (`applies_to_buddies` ALTER, mirroring `applies_to_centers`)
- Modify: `lib/core/database/migrations/helpers/list_arrangement_migrations.dart` (`'buddy_list_group_by': 'TEXT'`)
- Modify: `lib/core/database/tag_scope_tables.dart` (`buddyTagScopeTable`, appended to `tagScopeTables`)
- Modify: `lib/core/database/tag_uniqueness.dart` (`idx_buddy_tags_buddy_tag_unique`, added to the asserted list beside `dive_center_tags`)
- Modify: `lib/core/database/migrations/ladder/rungs_v340_onward.dart`, `lib/core/database/migrations/before_open_table_backstops.dart`, `lib/core/database/migrations/app_database_migrations.dart`, `lib/core/database/database.dart`
- Test: `test/core/database/migration_v448_buddy_groups_test.dart`

**Interfaces:**
- Produces: Drift data classes `BuddyGroup`, `BuddyGroupMember`, `BuddyTag`; `$BuddyGroupsTable` etc.; `buddyTagScopeTable`; `DiverSetting.buddyListGroupBy`; `Tag.appliesToBuddies`.

Columns, exactly:
- `buddy_groups`: `id` text PK; `diver_id` text NOT NULL references divers; `name` text; `dive_center_id` text nullable references dive_centers `onDelete: setNull`; `notes` text default ''; `created_at`, `updated_at` int; `hlc` text nullable.
- `buddy_group_members`: `id` text PK; `group_id` references buddy_groups cascade; `buddy_id` references buddies cascade; `created_at` int; `hlc` text nullable. Unique index `idx_buddy_group_members_group_buddy_unique` on `(group_id, buddy_id)`.
- `buddy_tags`: `id` text PK; `buddy_id` references buddies cascade; `tag_id` references tags cascade; `created_at` int; `hlc` text nullable.
- `buddyTagScopeTable = TagScopeTable(scopeColumn: 'applies_to_buddies', junctionTable: 'buddy_tags', parentColumn: 'buddy_id', syncEntity: 'buddyTags', sweepsOrphanLinks: true)`.

- [ ] **Step 1: Write the failing migration test** in the style of `test/core/database/migration_v414_dive_center_prices_test.dart`: a v446 database migrates to 447; asserts the three tables exist with the columns above, `tags.applies_to_buddies` defaults 0 for an existing tag, `diver_settings.buddy_list_group_by` is null for an existing row, inserting a second `(group_id, buddy_id)` pair throws, and deleting a buddy deletes its member and tag rows.
- [ ] **Step 2: Run** `flutter test test/core/database/migration_v448_buddy_groups_test.dart`. Expected: FAIL (no table).
- [ ] **Step 3: Implement** the tables, the rung (`if (from < 447) await _createBuddyGroupTables();` plus `reportProgress`), the beforeOpen backstop re-asserting the tables and both indexes, the version bump to 447 with a comment naming issue #5814, and the tag/list-arrangement column additions. Run `dart run build_runner build --delete-conflicting-outputs` in the background under `timeout 1500`.
- [ ] **Step 4: Run** the migration test and `test/core/database/` files the change log or backstop guards point at only if analyze or the test names them. Expected: PASS.
- [ ] **Step 5: Commit** `feat(buddies): schema v447 for buddy groups and buddy tags`.

### Task 2: Sync, change log, deletion wiring

**Files:**
- Modify: `lib/core/services/sync/sync_data_serializer.dart` (every list and switch that names `diveCenterPrices` gets a `buddyGroupMembers` twin; every one that names `diveCenterTags` gets a `buddyTags` twin; `buddyGroups` follows `equipmentSets` as a top-level diver-owned row)
- Modify: `lib/core/services/sync/sync_service.dart` (apply order: `buddyGroups` after `buddies` and `diveCenters`; `buddyGroupMembers` after `buddyGroups`; `buddyTags` after `buddies` and `tags`; parent refs: members `groupId -> buddyGroups`, `buddyId -> buddies`; buddy tags `buddyId -> buddies`, `tagId -> tags`; groups `diverId -> divers`, `diveCenterId -> diveCenters nullable`)
- Modify: `lib/core/data/repositories/sync_repository.dart`, `lib/core/database/change_log/change_log_policy.dart` (three tables tracked; `buddy_group_members` parent `buddy_groups.group_id`, `buddy_tags` parent `buddies.buddy_id`), `lib/core/database/migrations/helpers/sync_migrations.dart` (hlc list), `lib/core/services/sync/sync_fact_groups.dart` (`'buddyListGroupBy': 'buddy_list_group_by'`)
- Modify: `lib/features/divers/data/repositories/diver_delete_steps.dart` (members and groups deleted with tombstones before `buddies`; `buddy_tags` with the tag-link steps), `lib/features/divers/data/repositories/diver_owned_rows.dart` (`buddy_groups` repointed on diver merge)
- Modify: `lib/features/settings/presentation/conflicts/catalogue/` (a `buddy_group_fields.dart` catalogue entry for `buddyGroups` name, notes, diveCenterId; `diver_settings_fields.dart` gains `buddyListGroupBy` with a labeler in `conflict_enum_labels_lists.dart`)
- Test: `test/core/services/sync/buddy_groups_tags_sync_test.dart`

- [ ] **Step 1: Write the failing test**, modelled on `test/core/services/sync/dive_center_prices_costs_tags_sync_test.dart`: export from device A a group with two members and a buddy with a tag; import into device B; assert B has the group, both members and the tag link with identical ids; adding a member on A exports the member without changing the group's `hlc`; deleting the group on A tombstones its members; an incoming member whose group is missing is held as an orphan, as `diveCenterPrices` is.
- [ ] **Step 2: Run** the test. Expected: FAIL.
- [ ] **Step 3: Implement** the wiring above. Then run the existing guards that enumerate entities and will name what is missing: `test/core/services/sync/sync_parent_refs_completeness_test.dart`, `sync_data_serializer_batch_coverage_test.dart`, `sync_data_serializer_record_ids_test.dart`, `sync_serializer_fetch_record_test.dart`, `test/features/divers/data/repositories/diver_delete_tombstones_test.dart`.
- [ ] **Step 4: Run** the new test plus those five files. Expected: PASS.
- [ ] **Step 5: Commit** `feat(sync): sync buddy groups, members and buddy tags`.

### Task 3: Domain entity and repository

**Files:**
- Create: `lib/features/buddies/domain/entities/buddy_group.dart`
- Create: `lib/features/buddies/data/repositories/buddy_group_repository.dart`
- Create: `lib/features/buddies/presentation/providers/buddy_group_providers.dart`
- Modify: `lib/features/buddies/data/repositories/buddy_repository.dart` (`deleteBuddy` tombstones the buddy's member and tag rows before the delete, as it does its other children)
- Test: `test/features/buddies/data/repositories/buddy_group_repository_test.dart`

**Interfaces:**
- Produces:
  - `class BuddyGroup { String id; String diverId; String name; String? diveCenterId; String notes; List<String> memberIds; DateTime createdAt; DateTime updatedAt; copyWith(...) }` (immutable, `memberIds` unmodifiable, timestamps UTC).
  - `BuddyGroupRepository` with `Future<List<BuddyGroup>> getGroups({required String diverId})` (alphabetical, folded), `Future<BuddyGroup?> getGroup(String id)`, `Future<BuddyGroup> createGroup(BuddyGroup group)`, `Future<void> updateGroup(BuddyGroup group)`, `Future<void> deleteGroup(String id)`, `Future<void> setMembers(String groupId, Set<String> buddyIds)` (diff against stored, tombstone removals), `Future<void> addBuddyToGroup(String groupId, String buddyId)`, `Future<void> removeBuddyFromGroup(String groupId, String buddyId)`, `Future<List<BuddyGroup>> groupsForBuddy(String buddyId, {required String diverId})`, `Future<List<BuddyGroup>> groupsForCenter(String diveCenterId, {required String diverId})`, `Future<Map<String, Set<String>>> membershipByBuddy({required String diverId})` (buddy id to group ids).
  - Providers: `buddyGroupRepositoryProvider`, `buddyGroupsProvider` (active diver, rebuilds on table change), `buddyGroupMembershipProvider` (`Map<String, Set<String>>`), `buddyGroupsForCenterProvider` (family on centre id), `buddyGroupsForBuddyProvider` (family on buddy id).

- [ ] **Step 1: Write failing tests:** `createGroup then getGroups returns it with no members`; `setMembers adds and removes and tombstones removals`; `deleteGroup removes members, buddies stay`; `deleting a centre leaves its group with no centre`; `groupsForBuddy returns only the active diver's groups for an ownerless buddy` (buddy with null diver_id in a group of diver A; query as diver B returns []); `groupsForCenter returns every group linking the centre, alphabetical`; `deleteBuddy tombstones its memberships`.
- [ ] **Step 2: Run** `flutter test test/features/buddies/data/repositories/buddy_group_repository_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the entity, repository (writes inside `ChangeLogScope`, `logDeletion(entityType: 'buddyGroupMembers', ...)` per removed row, ids from the project's uuid helper) and providers.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(buddies): buddy group repository`.

### Task 4: Buddy tag scope

**Files:**
- Modify: `lib/features/tags/domain/entities/tag.dart` (`TagScope.buddies`, its table `buddyTagScopeTable`), `lib/features/tags/data/mappers/tag_row_mapper.dart`, `lib/features/tags/presentation/tag_scope_labels.dart`, `lib/features/tags/presentation/tag_usage_messages.dart`, `lib/features/universal_import/data/models/import_tag_scopes.dart` (`TagScope.buddies: 'appliesToBuddies'`), `lib/core/services/export/uddf/uddf_import_parsers.dart` and `uddf_export_builders.dart` (`appliestobuddies`), `lib/features/agent_access/data/writes/families/tag_writes.dart` (scope name `buddies`)
- Modify: l10n, keys mirroring the centres ones: `tags_manage_scope_buddies`, `tags_manage_useForBuddies`, `tags_manage_buddyCount`, `tags_manage_narrowDialog_buddies`, `tags_manage_deleteMessage_buddies`, `tags_manage_bulkDeleteMessage_buddies`, `tags_manage_mergeAffected_buddies`
- Test: `test/features/tags/data/mappers/tag_row_mapper_test.dart` (extend), `test/l10n/tag_scope_required_strings_test.dart` (extend), plus the tag manage page tests the compile breaks (`tag_manage_page_scope_test.dart`, `tag_manage_page_test.dart`, `tag_manage_page_equipment_scope_test.dart`)

- [ ] **Step 1: Write failing tests:** mapper maps `applies_to_buddies` to `TagScope.buddies`; `TagLinkRepository(TagScope.buddies).replaceTags(buddyId, [t1])` then `getTagsFor(buddyId)` returns `[t1]` (new file `test/features/tags/data/repositories/tag_scope_buddies_test.dart`); Manage Tags shows the "Buddies" scope checkbox.
- [ ] **Step 2: Run** those files. Expected: FAIL.
- [ ] **Step 3: Implement** through the exhaustive switches (the analyzer lists each one).
- [ ] **Step 4: Run** the files above. Expected: PASS.
- [ ] **Step 5: Commit** `feat(tags): tag buddies`.

### Task 5: Buddy merge carries groups and tags

**Files:**
- Create: `lib/features/buddies/data/repositories/buddy_affiliation_merge.dart`
- Modify: `lib/features/buddies/data/repositories/buddy_merge_repository.dart` (call beside `repointMediaPeopleForMerge`, before the delete; undo beside `undoMediaPeopleMerge`), `buddy_merge_snapshot.dart` (field `affiliations`)
- Test: `test/features/buddies/data/repositories/buddy_affiliation_merge_test.dart`

**Interfaces:**
- Produces: `class BuddyAffiliationMergeSnapshot { List<BuddyGroupMember> memberRows; List<BuddyTag> tagRows; }` (the rows as they stood, for undo) and
  `Future<BuddyAffiliationMergeSnapshot> repointBuddyAffiliationsForMerge(AppDatabase db, SyncRepository sync, {required List<String> fromBuddyIds, required String toBuddyId, required int now})`,
  `Future<void> undoBuddyAffiliationMerge(AppDatabase db, SyncRepository sync, BuddyAffiliationMergeSnapshot snapshot, {required int now})`.

- [ ] **Step 1: Write failing tests:** `merge moves a duplicate's memberships and tags to the survivor`; `merge drops a duplicate membership and undo restores it` (both buddies in group G: after merge one row for the survivor, the duplicate's row tombstoned; after undo both original rows back with their ids); same for a shared tag.
- [ ] **Step 2: Run** the test. Expected: FAIL.
- [ ] **Step 3: Implement**: repoint by update where the survivor lacks the pair, delete with tombstone where it has it; undo re-inserts the snapshot rows and removes rows the merge created.
- [ ] **Step 4: Run** the test plus `test/features/buddies/data/repositories/buddy_merge_repository_test.dart` if it exists. Expected: PASS.
- [ ] **Step 5: Commit** `feat(buddies): merging buddies keeps their groups and tags`.

### Task 6: Grouping model and saved choice

**Files:**
- Create: `lib/features/buddies/domain/services/buddy_list_grouping.dart`
- Create: `lib/features/buddies/presentation/providers/buddy_grouping_providers.dart`
- Create: `lib/features/buddies/presentation/widgets/buddy_group_by_selector.dart` (port of `CertificationGroupBySelector`, shown in the buddy sort sheet)
- Create: `lib/features/buddies/presentation/utils/buddy_group_by_display.dart` (`localizedName`)
- Modify: `lib/features/settings/domain/list_arrangements.dart` (`buddyGroupBy`), `lib/features/settings/data/repositories/list_arrangement_columns.dart`, `lib/features/settings/presentation/providers/list_arrangement_writes.dart` (`setBuddyGroupBy`)
- Test: `test/features/buddies/domain/services/buddy_list_grouping_test.dart`

**Interfaces:**
- Produces:
  - `enum BuddyGroupBy { none, group, tag }`; `buddyGroupByProvider` (decoded from settings, default `none`).
  - `sealed class BuddyListRow` with `BuddyListHeader(String key, String label, int count, {String? subtitle, bool isShop, String? colorHex})` and `BuddyListEntry(String rowKey, BuddyWithDiveCount entry)`; `rowKey` is `'$groupKey\u0000$buddyId'`.
  - `List<BuddyListRow> buildGroupedBuddyRows({required List<BuddyWithDiveCount> sorted, required BuddyGroupBy groupBy, required List<BuddyGroup> groups, required Map<String, Set<String>> membership, required Map<String, List<Tag>> tagsByBuddy, required Set<String> folded, required String noneLabel})`. Headers alphabetical (folded case/accent via `textSortKey`), the no-value section last under `noneLabel`, entries in `sorted` order with favourites first inside each header (the list has no Favorites heading today, only pinning, so pinning carries on inside each header and the star marks a favourite), folded headers emit no entries. `BuddyGroupBy.none` returns plain entries.

- [ ] **Step 1: Write failing tests:** grouping by group puts a buddy in two groups under both headers with distinct `rowKey`s; ungrouped buddies land in the last section; counts are per header; a folded header has no entries; grouping by tag orders headers alphabetically and colours them; `none` returns entries only; with no groups everything is in the none section.
- [ ] **Step 2: Run** the test. Expected: FAIL.
- [ ] **Step 3: Implement** the builder, the enum, the provider, the selector and the settings plumbing; l10n `buddies_list_groupBy`, `buddies_groupBy_none`, `buddies_groupBy_group`, `buddies_groupBy_tag`, `buddies_group_noGroup`, `buddies_group_noTags`, plus `settings_conflict_field_buddyListGroupBy`.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(buddies): group the buddy list by group or tag`.

### Task 7: Grouped Buddies list UI

**Files:**
- Create: `lib/features/buddies/presentation/widgets/buddy_grouped_list.dart` (renders `BuddyListRow`s with `CollapsibleGroupHeader` from `lib/shared/widgets/collapsible_group_header.dart`, reusing the existing three tile widgets)
- Create: `lib/features/buddies/presentation/widgets/buddy_group_empty_hint.dart` (one line plus a "Manage groups" action when there are no groups, or a tags action when there are no buddy tags)
- Modify: `lib/features/buddies/presentation/widgets/buddy_list_content.dart` (when `buddyGroupByProvider != none` and view mode is not table, `_buildBuddyList` hands off to `BuddyGroupedList`; the sort sheet gains `BuddyGroupBySelector`; overflow menu gains "Manage groups")
- Test: `test/features/buddies/presentation/widgets/buddy_grouped_list_test.dart`

Fold state is session-only, held in a `StateProvider<Set<String>>` beside the grouping provider, as the Sites list does. Table mode stays ungrouped (the Sites table does not group).

- [ ] **Step 1: Write failing widget tests:** headers render with counts and the shop subtitle; tapping a header folds it; `grouped list gives a buddy in two groups unique row keys and one selection` (two rows on screen, `KeyboardListNavigator.keys` has no duplicates, checking one row checks both and the selection count is 1); the empty hint shows when no group exists.
- [ ] **Step 2: Run** the test. Expected: FAIL.
- [ ] **Step 3: Implement.** Keyboard navigation uses `rowKey`; tap and selection use the buddy id.
- [ ] **Step 4: Run** the test and `test/features/buddies/presentation/widgets/buddy_list_content_test.dart` if present. Expected: PASS.
- [ ] **Step 5: Commit** `feat(buddies): grouped buddy list with collapsible headers`.

### Task 8: Manage groups and group edit pages

**Files:**
- Create: `lib/features/buddies/presentation/pages/buddy_groups_page.dart` (list: name, member count, centre; FAB creates)
- Create: `lib/features/buddies/presentation/pages/buddy_group_edit_page.dart` (name, centre via `DiveCenterPickerSheet` clearable, notes, members as chips plus "Add members" multi-select, delete with confirm, duplicate-name warning)
- Create: `lib/features/buddies/presentation/widgets/buddy_multi_select_sheet.dart` (checkbox list of the diver's buddies with search)
- Modify: `lib/core/router/app_router.dart` (`/buddies/groups`, `/buddies/groups/new`, `/buddies/groups/:groupId`, nested under `/buddies` before `:buddyId`)
- Test: `test/features/buddies/presentation/pages/buddy_group_edit_page_test.dart`, `test/features/buddies/presentation/pages/buddy_groups_page_test.dart`

- [ ] **Step 1: Write failing widget tests:** creating a group with a name and centre saves it; adding two members then saving calls `setMembers` with both; a duplicate name shows the warning and still saves; delete asks to confirm and says buddies stay; the list shows 30 groups without overflow at 375 px; a 60-character name ellipsizes.
- [ ] **Step 2: Run** the tests. Expected: FAIL.
- [ ] **Step 3: Implement** with l10n keys under `buddies_groups_*`.
- [ ] **Step 4: Run** the tests. Expected: PASS.
- [ ] **Step 5: Commit** `feat(buddies): manage buddy groups`.

### Task 9: Buddy detail and edit: groups and tags

**Files:**
- Create: `lib/features/buddies/presentation/widgets/buddy_groups_tags_section.dart` (detail rows: group chips opening the group, tag chips; hidden when empty)
- Create: `lib/features/buddies/presentation/editing/buddy_groups_sitting.dart` (`SittingList<Buddy, BuddyGroup>`, write merges over stored like `diveCenterTagsList`), `buddy_tags_sitting.dart` (copy of `dive_center_tags_sitting.dart` with `TagScope.buddies`)
- Modify: `lib/features/buddies/presentation/editing/buddy_card_ids.dart`, `buddy_edit_cards.dart`, `lib/features/buddies/presentation/pages/buddy_detail_page.dart` (call site)
- Test: `test/features/buddies/presentation/editing/buddy_groups_sitting_test.dart`, `test/features/buddies/presentation/widgets/buddy_groups_tags_section_test.dart`

- [ ] **Step 1: Write failing tests:** the sitting adds the buddy to a group and creates a new group inline; a membership a sync added meanwhile survives save; the detail section hides with no groups or tags and shows six group chips wrapping at phone width.
- [ ] **Step 2: Run** the tests. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the tests. Expected: PASS.
- [ ] **Step 5: Commit** `feat(buddies): groups and tags on the buddy page`.

### Task 10: Picker leads with the shop's people

**Files:**
- Create: `lib/features/buddies/domain/services/buddy_picker_sections.dart`
- Create: `lib/features/buddies/presentation/widgets/buddy_picker_section_header.dart` (foldable header)
- Modify: `lib/features/buddies/presentation/widgets/buddy_picker.dart` (`BuddyPicker` and its sheet gain `String? diveCenterId`; `_buildBuddyListView` builds rows from `buildBuddyPickerSections`)
- Modify: `lib/features/dive_log/presentation/widgets/dive_detail/editing/dive_buddies_card_editor.dart` (passes `session.valueOf(diveCenterField)?.id`, rebuilding when it changes), `lib/features/dive_log/presentation/pages/bulk_dive_edit_page_collections.dart` (passes the centre only when every selected dive has the same one)
- Test: `test/features/buddies/domain/services/buddy_picker_sections_test.dart`, `test/features/buddies/presentation/widgets/buddy_picker_shop_sections_test.dart`

**Interfaces:**
- Produces: `sealed class PickerSection` with `PickerGroupSection(BuddyGroup group, List<BuddyWithDiveCount> members, bool folded)`, `PickerFavoritesSection(List<BuddyWithDiveCount>)`, `PickerAllSection(List<BuddyWithDiveCount>)`; `List<PickerSection> buildBuddyPickerSections({required List<BuddyWithDiveCount> buddies, required SortState<BuddySortField> sort, required List<BuddyGroup> linkedGroups, required Set<String> foldedGroupIds, required bool searching})`.
- Order: linked groups alphabetical, then favourites, then all. Each buddy once: first linked group (alphabetical) wins, then favourites. `searching: true` or no linked groups returns today's favourites-then-others shape.

- [ ] **Step 1: Write failing tests:** shop sections come first; `favourite in a linked group shows only in the group section`; a buddy in two linked groups shows only in the first; `searching flattens shop sections`; no centre gives today's order; a folded section keeps its header but no rows; widget test: changing the dive's centre in the same sitting updates the sheet.
- [ ] **Step 2: Run** the tests. Expected: FAIL.
- [ ] **Step 3: Implement.** Fold state lives in the sheet's state only.
- [ ] **Step 4: Run** the tests plus `test/features/buddies/presentation/widgets/buddy_picker_test.dart` if present. Expected: PASS.
- [ ] **Step 5: Commit** `feat(buddies): buddy picker leads with the dive centre's people`.

### Task 11: Dive centre People section

**Files:**
- Create: `lib/features/dive_centers/presentation/widgets/dive_center_people_section.dart`
- Modify: `lib/features/dive_centers/presentation/pages/dive_center_detail_page_body.dart` (call site after the tags section)
- Test: `test/features/dive_centers/presentation/widgets/dive_center_people_section_test.dart`

- [ ] **Step 1: Write failing tests:** hidden when no group links the centre; one linked group lists its members without a group subheading; three linked groups show a subheading each and each buddy once; `people section ignores another profile's group`; tapping the group link opens its edit page; 80 members render without overflow at 375 px.
- [ ] **Step 2: Run** the test. Expected: FAIL.
- [ ] **Step 3: Implement** with `buddyGroupsForCenterProvider`.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-centers): show the people of a centre's buddy groups`.

### Task 12: Query and filter

**Files:**
- Modify: `lib/core/query/domain/query_subject.dart` (`buddyGroups` appended last), `lib/core/query/names/name_index.dart`, `lib/features/query/data/name_index_loader.dart`, `lib/features/query/app_query_registry.dart`, `lib/features/query/presentation/query_label_lookup.dart`, other exhaustive switches the analyzer names
- Create: `lib/features/buddies/query/buddy_group_query_entity.dart` (fields `name`, `notes`, `memberCount`; relation `members` to buddies; `diverScopeColumn: 'diver_id'`)
- Modify: `lib/features/buddies/query/buddy_query_entity.dart` (relations `groups` via `buddy_group_members` and `tags` via `buddy_tags`, junction shape as `dive_center_query_entity.dart`'s tags)
- Test: `test/features/buddies/query/buddy_groups_tags_query_test.dart`

- [ ] **Step 1: Write failing tests:** a buddy query filtered on group "Ocean Divers staff" returns its members only; on tag "instructor" returns tagged buddies; the group subject is scoped to the active diver.
- [ ] **Step 2: Run** the test. Expected: FAIL.
- [ ] **Step 3: Implement**, l10n `query_buddies_groups`, `query_buddies_tags`, `query_buddyGroups_*`.
- [ ] **Step 4: Run** the test plus `test/features/query/record_query_entities_test.dart` and `test/features/query/data/name_index_loader_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(buddies): filter buddies by group and tag`.

### Task 13: Agent access

**Files:**
- Modify: `lib/features/agent_access/data/records/families/training_records.dart` (`buddy_groups` entity, `scope: owned()`, block `members`; buddy record gains blocks `groups` and `tags`), `lib/features/agent_access/data/documents/` (a `buddyGroupDocument`)
- Create: `lib/features/agent_access/data/writes/families/buddy_group_writes.dart` (fields `name`, `notes`, `dive_center_id`; relation `member_ids` to `buddies`)
- Modify: `lib/features/agent_access/data/writes/families/buddy_writes.dart` (relation `tags` with a block for a tag not used for buddies, as `center_writes.dart` `_centerTagBlock`), `write_catalog.dart`, `record_repositories.dart`, `sql_column_notes.generated.dart` (regenerate with its tool)
- Test: `test/features/agent_access/data/writes/buddy_group_writes_test.dart`, `test/features/agent_access/data/records/buddy_group_records_test.dart`

- [ ] **Step 1: Write failing tests:** creating a group with two members through the write family; adding a tag not used for buddies is blocked; a group of another profile is invisible to reads.
- [ ] **Step 2: Run** the tests. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the two tests plus `test/architecture/agent_write_coverage_test.dart` and `test/features/agent_access/data/records/record_catalog_guard_test.dart`. Expected: PASS with no new exemptions.
- [ ] **Step 5: Commit** `feat(agent-access): read and write buddy groups and buddy tags`.

### Task 14: Demo data

**Files:**
- Modify: `tool/demo_data/src/seeders/diver_seeder.dart` (or the buddy seeding site it uses): a group "Ocean Divers staff" linked to a seeded centre with two buddies, a club group with four, tags "instructor" and "photographer" scoped to buddies
- Test: the matching `test/tool/demo_data/` seeder test (extend)

- [ ] **Step 1: Write the failing assertion** that the seeded database has 2 buddy groups, 6 memberships and 2 buddy-scoped tags.
- [ ] **Step 2: Run** it. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** it. Expected: PASS.
- [ ] **Step 5: Commit** `feat(demo-mode): seed buddy groups and buddy tags`.

### Task 15: Finish

- [ ] `flutter gen-l10n`; confirm every new key exists in all 13 arb files.
- [ ] `dart format .` and `flutter analyze` (whole repo), zero issues.
- [ ] Grep the diff for the em-dash character and non-ASCII escapes the tools may have decoded.
- [ ] After screenshots (headless widget goldens, as agreed): Buddies list grouped by group and by tag (phone and desktop, light and dark), Manage groups, group edit, the picker on a shop dive, the centre People section, Manage Tags with the Buddies scope. Before shots of the Buddies list, picker and Manage Tags are captured from `origin/main` the same way.
