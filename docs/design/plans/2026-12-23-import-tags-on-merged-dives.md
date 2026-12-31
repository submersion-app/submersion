# Import tags on merged dives Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An import's tags reach the existing dives it merged a download into or replaced the source of, not only the dives it created.

**Architecture:** A new `UnifiedImportResult.mergedOrReplacedDiveIds` list, filled by each adapter where it already counts a merge or a Replace source. `ImportWizardNotifier._applyImportTags` adds those dives to its per-profile groups, reading each dive's owner through a new `TagRepository.getDiveOwners`.

**Tech Stack:** Flutter, Drift, Riverpod (StateNotifier), mockito.

**Spec:** `docs/design/specs/2026-12-23-import-tags-on-merged-dives-design.md`

## Global Constraints

- Apple Watch time corrections (HealthKit `updatedExistingDiveIds`) are never tagged.
- `importedDiveIds`, `updatedExistingDiveIds` and `DiverImportOutcome.diveIds` keep their current contents and meaning.
- A merged dive in another profile gets that profile's tag (by name through `getOrCreateTag`), never the active profile's tag id.
- A dive whose owner cannot be read is tagged under the active profile (`_diverId`).
- No em-dashes; no review-screen, setting or l10n change.

## Review Focus

1. A merge-only import (no created dives) still applies tags. Test in Task 3.
2. A merged dive owned by a non-active profile resolves the tag by name for that profile. Test in Task 3.
3. An owner lookup that finds no row (dive deleted mid-import) falls back to the active profile. Test in Task 3.
4. An id in both `importedDiveIds` and `mergedOrReplacedDiveIds` is tagged once. Test in Task 3.
5. A consolidation that was refused (kept standalone) or skipped (same computer) is not in `mergedOrReplacedDiveIds`. Asserted in Task 2 (Garmin, Suunto).

---

### Task 1: Result field and owner lookup

**Files:**
- Modify: `lib/features/import_wizard/domain/models/unified_import_result.dart`
- Modify: `lib/features/tags/data/repositories/tag_repository.dart` (next to `addTagToDive`)
- Test: `test/features/tags/data/repositories/tag_repository_test.dart`

**Interfaces:**
- Produces: `final List<String> mergedOrReplacedDiveIds;` constructor param `this.mergedOrReplacedDiveIds = const []`, doc: existing dives this import merged a download into or replaced the source of; tagging reads it, unlike `updatedExistingDiveIds` it holds no time corrections. Update the `updatedExistingDiveIds` doc line that says tags keep to `importedDiveIds`.
- Produces: `Future<Map<String, String>> getDiveOwners(Iterable<String> diveIds)` on `TagRepository`: dive id to `dives.diverId` for each id that exists and has an owner; missing dives are absent from the map. One `select` over `_db.dives` with `isIn`; empty input returns `{}` without a query. Same try/catch-log-rethrow shape as its neighbours.

- [ ] **Step 1: Failing test** in `tag_repository_test.dart`, group `getDiveOwners`:
  - `'maps each dive to its diver'`: insert dives `d1` (diver-1) and `d2` (diver-2); `expect(await repo.getDiveOwners(['d1', 'd2']), {'d1': 'diver-1', 'd2': 'diver-2'})`.
  - `'leaves out dives that do not exist'`: `expect(await repo.getDiveOwners(['d1', 'gone']), {'d1': 'diver-1'})`.
  - `'returns an empty map for no ids'`: `expect(await repo.getDiveOwners(const []), isEmpty)`.
- [ ] **Step 2:** `flutter test test/features/tags/data/repositories/tag_repository_test.dart` fails (method missing).
- [ ] **Step 3:** Add the field and the method.
- [ ] **Step 4:** Same command passes. Run `dart run build_runner build --delete-conflicting-outputs` in the background so `MockTagRepository` gains `getDiveOwners`.
- [ ] **Step 5:** Commit `feat(import-wizard): report merged and replaced dives on the import result`.

### Task 2: Adapters fill the list

**Files:**
- Modify: `lib/features/import_wizard/data/adapters/dive_computer_adapter.dart` (consolidated arm near :1046, replace arm near :1089, result near :1174)
- Modify: `lib/features/import_wizard/data/adapters/garmin_cloud_adapter.dart` (:400, :446, result :511)
- Modify: `lib/features/import_wizard/data/adapters/suunto_dive_import_core.dart` (:326, :376, result :446)
- Modify: `lib/features/import_wizard/data/adapters/universal_adapter.dart` (result :1539: `mergedOrReplacedDiveIds: consolidatedIntoDiveIds.toList()`)
- Modify: `lib/features/import_wizard/data/adapters/healthkit_adapter.dart` (merge branch near :533: add `match.diveId` after `apply` succeeds; pass the list in the result)
- Test: `test/features/import_wizard/data/adapters/dive_computer_adapter_consolidate_integration_test.dart` (:173), `dive_computer_adapter_reimport_test.dart` (replaceSource test near :102), `garmin_cloud_adapter_connect_extras_test.dart` (:170, :226, and the kept-standalone / skip tests), `suunto_dive_import_core_workout_test.dart` (:184 to :239), `universal_adapter_test.dart` (:736), `healthkit_adapter_fill_test.dart` (:318), `healthkit_adapter_time_repair_test.dart` (:194)

**Interfaces:**
- Consumes: `UnifiedImportResult.mergedOrReplacedDiveIds` (Task 1).
- Each adapter keeps a local `final mergedOrReplacedDiveIds = <String>[];`, added to on the consolidated outcome and on Replace source only, never on kept-standalone, skipped or failed.

- [ ] **Step 1: Failing expectations**, next to each existing assertion:
  - DC consolidate: `expect(result.mergedOrReplacedDiveIds, ['target-dive']);` DC replace: `expect(result.mergedOrReplacedDiveIds, [existingDiveId]);`
  - Garmin consolidate and replace: `expect(result.mergedOrReplacedDiveIds, ['existing-dive']);` Garmin skip test: `isEmpty`.
  - Suunto: replace and folded consolidation `['existing-dive']`; new dive, kept standalone, skipped, same-computer: `isEmpty`.
  - Universal consolidate: `expect(result.mergedOrReplacedDiveIds, ['target-dive']);`
  - HealthKit merge: `expect(result.mergedOrReplacedDiveIds, [<matched dive id in that test>]);` time repair: `expect(result.mergedOrReplacedDiveIds, isEmpty);`
- [ ] **Step 2:** Run those seven files by path; the new expectations fail.
- [ ] **Step 3:** Fill the list in the five adapters.
- [ ] **Step 4:** Same files pass.
- [ ] **Step 5:** Commit `feat(import-wizard): every adapter reports the dives it merged into`.

### Task 3: Tag merged and replaced dives

**Files:**
- Modify: `lib/features/import_wizard/presentation/providers/import_wizard_providers.dart` (guard near :1250, `_applyImportTags` near :1352)
- Test: `test/features/import_wizard/presentation/providers/import_wizard_notifier_test.dart` (tag group near :1618)

**Interfaces:**
- Consumes: `mergedOrReplacedDiveIds` (Task 1), `TagRepository.getDiveOwners` (Task 1).
- Guard: tagging also runs when `result.mergedOrReplacedDiveIds.isNotEmpty`.
- `_applyImportTags`: build the created-dive groups as today (mutable lists), then for each merged id not already among created ids, look up owners once with `getDiveOwners` and append to `divesByDiver[owners[id] ?? _diverId]`. A merged id appears once. Progress total includes them.

- [ ] **Step 1: Failing tests**, each stubbing `performImport` like `'applies import tags to all imported dives after import'` and `when(mockTagRepo.getDiveOwners(any))`:
  - `'tags a dive the import merged into when nothing was created'`: result `mergedOrReplacedDiveIds: ['merged-1']`, owners `{'merged-1': 'diver-1'}`, tag `Vacation` resolves to `tag-new`; `verify(mockTagRepo.addTagToDive('merged-1', 'tag-new')).called(1)`.
  - `'tags created and merged dives alike'`: `importedDiveIds: ['dive-1']`, merged `['merged-1']`; both get `tag-new`.
  - `'resolves a merged dive in another profile by name'`: existing selection `TagSelection(existingTagId: 'tag-existing', name: 'Existing')`, merged `['m2']` owned by `diver-2`, `getOrCreateTag('Existing', diverId: 'diver-2')` gives `e2`; verify `addTagToDive('m2', 'e2')` and `verifyNever(addTagToDive('m2', 'tag-existing'))`.
  - `'tags a merged dive whose owner is unknown under the active profile'`: owners `{}`; `addTagToDive('merged-1', 'tag-existing')` with the existing selection.
  - `'tags a dive in both lists once'`: `importedDiveIds: ['dive-1']`, merged `['dive-1']`; `verify(addTagToDive('dive-1', 'tag-new')).called(1)`.
  - `'does not look up owners when nothing was merged'`: existing test shape; `verifyNever(mockTagRepo.getDiveOwners(any))`.
- [ ] **Step 2:** `flutter test test/features/import_wizard/presentation/providers/import_wizard_notifier_test.dart` fails on the new tests.
- [ ] **Step 3:** Implement the guard and `_applyImportTags` change.
- [ ] **Step 4:** Same file passes.
- [ ] **Step 5:** `dart format .`, `flutter analyze`, then commit `feat(import-wizard): tag dives an import merged into or replaced`.
