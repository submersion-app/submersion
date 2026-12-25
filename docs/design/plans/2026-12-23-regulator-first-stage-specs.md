# Regulator First Stage Specs Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans
> to implement this plan task-by-task, in this session (never subagents).
> Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A regulator set shows, filters by and catalogues its first stage's
specs instead of keeping its own copies.

**Architecture:** One pure rule file says which parts are first stages and
projects a stage's values onto a set. The query's `attributes` relation states
the same rule in SQL. A sitting on the set holds changes to its stages and
writes them in the set's own Save.

**Tech Stack:** Flutter, Riverpod, Drift/SQLite, the in-repo query compiler.

**Spec:** `docs/design/specs/2026-12-23-regulator-first-stage-specs-design.md`

## Global Constraints

- First-stage keys, in this order: `connection`, `din_thread`,
  `cold_water_rated`, `environmentally_sealed`, `lp_ports`, `hp_ports`.
- A set is an item of type `regulator` with a direct part of type
  `firstStage`, whatever that part's status.
- No schema change, no migration. A locked page writes nothing.
- A regulator with no first stage part behaves exactly as today.
- Every new string goes in all 12 ARB files, then `flutter gen-l10n`.
- Styling through `docs/developer/ui-conventions.md`. Files under 800 lines.
- Run test files by path only, never a folder. `dart format .` and
  `flutter analyze` before each commit. Stage explicit paths.

## Review Focus

1. The stage is deleted on another device between opening the page and Save:
   the Save is refused and the set keeps its values (Task 3).
2. The stage's page is opened from an unlocked set, edited and left: the set
   shows the new values, not those read when editing began (Task 4).
3. A stage shared by two sets: a move from one set shows on both (Task 3).
4. A yoke stage and a set holding DIN plus a thread: keeping yoke drops the
   thread rather than leaving a thread on a yoke fitting (Task 1).
5. A dive filter over a large log stays indexed after the join change
   (Task 2).

---

### Task 1: The rule and the move, as pure functions

**Files:**
- Create: `lib/features/equipment/domain/services/first_stage_specs.dart`
- Create: `lib/features/equipment/domain/services/first_stage_spec_move.dart`
- Test: `test/features/equipment/domain/services/first_stage_specs_test.dart`
- Test: `test/features/equipment/domain/services/first_stage_spec_move_test.dart`

**Interfaces (produces):**

```dart
const List<String> kFirstStageSpecKeys;
/// The set's first stages in part order; empty unless [item] is a regulator.
List<EquipmentItem> firstStagesOf(EquipmentItem item, Iterable<EquipmentComponent> parts);
/// [item]'s curated first-stage values with content, in key order.
List<EquipmentAttribute> firstStageSpecsOf(EquipmentItem item);
EquipmentItem withoutFirstStageSpecs(EquipmentItem item);
/// [set] holding [stage]'s first-stage values in place of its own.
EquipmentItem withFirstStageSpecsOf(EquipmentItem set, EquipmentItem stage);
/// Undoes the projection after a change to [projected].
({EquipmentItem set, EquipmentItem stage}) splitFirstStageSpecs(
  EquipmentItem projected, {required EquipmentItem set, required EquipmentItem stage});

/// Keys both hold with different values.
List<String> firstStageSpecConflicts(EquipmentItem set, EquipmentItem stage);
/// [stage] with the set's values: its blanks filled, and each key in
/// [takeFromSet] replaced.
EquipmentItem stageAfterMove(EquipmentItem set, EquipmentItem stage, {Set<String> takeFromSet = const {}});
```

Attributes written onto another item get its id through
`EquipmentAttribute.curatedId`. `splitFirstStageSpecs` gives the set back its
own stored values for the keys. `stageAfterMove` ends with
`dropUnmetDependents`. Values compare with `catalogueComparableValue`.

- [ ] **Step 1: Write the failing tests**, one per line:
  - `firstStagesOf`: no parts gives none; one; two in part order; a retired
    stage counts; a second stage does not; a BCD holding a first stage gives
    none; a part with a null `component` is skipped.
  - projection: the set's own `lp_ports` 5 gives way to the stage's 4; a key
    only the set holds disappears; brand, `dry_weight_kg` and a custom field
    named `lp_ports` survive.
  - `splitFirstStageSpecs` of an unchanged projection returns both originals.
  - move into an empty stage: all values arrive, owned by the stage's id.
  - conflicts: equal values are none; `lp_ports` 5 against 4 is one; a flag of
    0 against 1 is one; blank on either side is none.
  - default keeps the stage's 4; `takeFromSet: {'lp_ports'}` gives 5.
  - Review Focus 4: set DIN with `m26x2`, stage yoke, nothing taken: the
    result has yoke and no `din_thread`; taking `connection` gives both.
- [ ] **Step 2: Run both files.** Expected: FAIL, functions not defined.
- [ ] **Step 3: Implement both files.**
- [ ] **Step 4: Run both files.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(equipment): first stage spec rule for regulator sets`

### Task 2: Filters read the first stage

**Files:**
- Create: `lib/features/equipment/query/first_stage_attribute_join.dart`
- Modify: `lib/features/equipment/query/equipment_query_entity.dart` (the
  `attributes` relation)
- Test: `test/features/equipment/query/first_stage_attribute_query_test.dart`

**Interfaces:** Consumes `kFirstStageSpecKeys`. Produces
`final String equipmentAttributeJoinSql`, using the `{from}` and `{to}` tokens,
the whole expression in parentheses:

```sql
({to}.equipment_id IN (
   SELECT {from}.id
   UNION ALL
   SELECT ec.component_equipment_id FROM equipment_components ec
   JOIN equipment fs ON fs.id = ec.component_equipment_id
   WHERE ec.parent_equipment_id = {from}.id
     AND fs.type = 'firstStage' AND {from}.type = 'regulator')
 AND ({to}.equipment_id = {from}.id) <> (
   {to}.is_custom = 0 AND {to}.attr_key IN (<keys>)
   AND {from}.type = 'regulator' AND EXISTS (<the same stage lookup>)))
```

An own row counts unless its key belongs to the stage; a stage's row counts
only when it does. The relation becomes `RelationShape.custom` with
`tables: ['equipment_components', 'equipment']`.

- [ ] **Step 1: Write the failing tests** against `setUpTestDatabase()`:
  - `connection` DIN, types `{regulator}`: finds a set whose stage is DIN,
    and a plain DIN regulator; not a set whose own leftover is DIN and whose
    stage is yoke; not a set whose stage has no value.
  - `din_thread` `m26x2` finds the set through its stage.
  - two stages, one DIN and one yoke: found by either choice.
  - a custom field keyed `connection` on the stage never matches.
  - a wetsuit's thickness filter is unchanged, and a set's `dry_weight_kg`
    still matches on its own row.
  - `compileDiveFilter` finds a dive carrying only the set's row.
  - `tablesTouched` contains `equipment_components`.
  - Review Focus 5: `EXPLAIN QUERY PLAN` of that dive filter names no
    `SCAN` of `equipment_attributes` or `equipment_components`.
- [ ] **Step 2: Run it.** Expected: FAIL on the set cases.
- [ ] **Step 3: Implement.** If the plan test shows a scan, rewrite the join
  until it does not; do not weaken the test.
- [ ] **Step 4: Run it**, with `equipment_query_entity_test.dart`,
  `equipment_filter_query_semantics_test.dart` and
  `equipment_filter_query_census_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(equipment): filter regulator sets by their first stage`

### Task 3: A set's sitting holds changes to its first stage

**Files:**
- Create: `lib/features/equipment/presentation/editing/gear_item_first_stage_sitting.dart`
- Modify: `gear_item_sitting_host.dart` (`loadGearItemSitting`)
- Modify: the 12 ARB files
- Test: `test/features/equipment/presentation/editing/gear_item_first_stage_sitting_test.dart`

**Interfaces (produces):**

```dart
/// Keeps the repository the held write uses; called as the sitting starts.
void holdFirstStageWriter(EditSession<EquipmentItem> session, ProviderRead read);
/// Holds the first-stage keys on which [next] differs from [shown].
void holdFirstStageSpecs(EditSession<EquipmentItem> session, {required EquipmentItem shown, required EquipmentItem next});
/// [stage] with what the sitting holds for it.
EquipmentItem firstStageInSitting(EditSession<EquipmentItem> session, EquipmentItem stage);
/// Holds the move and clears the set's own first-stage values.
void holdFirstStageMove(EditSession<EquipmentItem> session, List<({EquipmentItem stage, Set<String> takeFromSet})> targets);
```

One `holdChange` under `equipment.firstStageSpecs`, on the Details card, keeps
the changed keys by stage id. Its write reads each stage again, changes only
those keys, and calls `updateEquipment(notify: false)`. A stage that no longer
exists throws `RecordSittingRefusal` with `equipment_firstStage_gone`: "The
first stage these details move to no longer exists. Cancel and try again."

- [ ] **Step 1: Write the failing tests** with a real database and
  `GearItemEditSaveService`:
  - move and Save: the stage has the values, the set has none, and one History
    entry reverts both.
  - disposing the session writes nothing.
  - a brand changed on the stage meanwhile is kept.
  - two targets both receive the values.
  - Review Focus 1: stage deleted before Save: refused, and the set's values
    are still stored.
  - Review Focus 3: a stage in two sets: the move from one is read by both.
  - the stage removed from the parts in the same sitting is still written.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement**, adding the string in every locale.
- [ ] **Step 4: Run it.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(equipment): hold first stage changes in a set's sitting`

### Task 4: The page and the editor

**Files:**
- Create: `lib/features/equipment/presentation/widgets/first_stage_specs_block.dart`
- Create: `lib/features/equipment/presentation/widgets/first_stage_specs_notice.dart`
- Create: `lib/features/equipment/presentation/widgets/first_stage_move_sheet.dart`
- Create: `lib/features/equipment/presentation/providers/first_stage_watch.dart`
- Modify: `equipment_detail_page_sections.dart` (Details card),
  `gear_item_details_editor.dart`, `equipment_attribute_form_section.dart`,
  the 12 ARB files
- Test: one new file per widget under
  `test/features/equipment/presentation/widgets/`, plus
  `test/features/equipment/presentation/pages/equipment_detail_first_stage_test.dart`

**Interfaces:**
- `List<EquipmentItem> watchFirstStages(WidgetRef ref, EquipmentItem item, EditSession<EquipmentItem>? session)`:
  the parts are the sitting's (`gearItemComponentsList.current`), else
  `equipmentComponentsProvider`; each stage is read live through
  `equipmentItemProvider`, falling back to the part's own copy, then through
  `firstStageInSitting`.
- `FirstStageSpecsBlock({required EquipmentItem stage, required UnitFormatter units})`
- `FirstStageSpecsNotice({required EquipmentItem set, required VoidCallback onMove})`
- `Future<List<({EquipmentItem stage, Set<String> takeFromSet})>?> chooseFirstStageMove(BuildContext context, {required EquipmentItem set, required List<EquipmentItem> stages})`:
  answers at once for one stage with no conflict; null when dismissed or when
  no stage is ticked.
- `EquipmentAttributeFormSection` gains `Set<String> hiddenKeys = const {}`.

From a locked page, Move asks first, then calls `unlock`, opens Details, reads
the sitting's parts and holds the move, so dismissing the sheet leaves the page
locked.

Copy: "From first stage: {name}", "Open", "No details entered yet", "This set
still holds its own first-stage details: {details}", "Move to first stage",
"Move details to first stage", "Which first stages get these details?",
"On the set: {value}", "On the first stage: {value}", "Move".

- [ ] **Step 1: Write the failing tests:**
  - one block with the stage's values, and none of the set's own; two blocks
    in part order; "No details entered yet" for an empty stage.
  - Open pushes `/equipment/<stage id>`.
  - a regulator with no stage shows its own rows and inputs, and no notice.
  - the editor has no `attr-field-lp_ports` for a set, and keeps it without
    a stage.
  - a stage added in the sitting's parts shows its block at once.
  - Review Focus 2: a stage changed in the database while the set is unlocked
    shows its new value.
  - notice only while the set holds values; Move with no conflict unlocks and
    marks Details changed; with a conflict the sheet starts on the stage's
    value; two stages ask which; dismissing leaves the page locked; Cancel
    brings the notice back.
  - no overflow at 375 px with long stage names and all six values, or at
    1200 px.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run them**, with `gear_item_details_editor_test.dart`,
  `equipment_detail_din_thread_test.dart` and
  `equipment_detail_page_unlock_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(equipment): show the first stage's specs on a regulator set`

### Task 5: Catalogue review in the editor

**Files:**
- Modify: `lib/features/equipment/domain/catalogue/equipment_catalogue_offer.dart`,
  `gear_item_catalogue_sitting.dart`, `gear_item_catalogue_start.dart`,
  `gear_item_catalogue_pick.dart`, `gear_catalogue_offer_line.dart`
- Test: `test/features/equipment/presentation/editing/gear_item_catalogue_first_stage_test.dart`

**Interfaces:**

```dart
/// The offer for an item with these first stages: one stage's values stand in
/// for the set's, several leave the keys out, none is today's offer.
CatalogueOffer offerForGear(EquipmentItem working, EquipmentCatalogueRecord record,
  {List<EquipmentItem> firstStages = const [], DateTime? catalogueDate, bool namesTicked = false});
void holdGearCatalogueReview(session, offer, result, {EquipmentItem? firstStage});
```

`offerFor` gains `Set<String> leaveOut = const {}`. With a `firstStage`, the
review reads and sets the first-stage keys on it through
`holdFirstStageSpecs`; everything else is unchanged.

- [ ] **Step 1: Write the failing tests** with a record of 4 LP, 2 HP, sealed:
  - an empty stage: three rows ticked; Apply and Save write them to the stage,
    and the set gets the link and no such attribute.
  - a stage already at 4 LP is offered no `lp_ports` row, whatever the set
    itself holds.
  - an unticked row is declined on the set and not offered again.
  - an update the catalogue made to a value the stage holds starts ticked.
  - two stages: no first-stage rows, and brand and model still offered.
  - no stage: today's behaviour.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run it**, with `equipment_catalogue_offer_test.dart`,
  `gear_item_catalogue_sitting_test.dart`, `gear_item_catalogue_pick_test.dart`
  and `gear_item_details_editor_catalogue_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(equipment): catalogue review writes a set's first stage`

### Task 6: Catalogue bulk review list

**Files:**
- Modify: `gear_catalogue_pairing.dart`, `gear_catalogue_apply_service.dart`,
  `gear_catalogue_review_providers.dart`
- Test: `test/features/equipment/data/catalogue/gear_catalogue_first_stage_apply_test.dart`
- Test: extend `test/features/equipment/domain/catalogue/gear_catalogue_pairing_test.dart`

**Interfaces:**
- `findGearCataloguePairs(items, catalogue, {Map<String, List<EquipmentItem>> firstStages = const {}})`
- `GearCataloguePair.firstStage` (`EquipmentItem?`, set only with one stage)
- `GearCatalogueApplyService({EquipmentRepository? repository, EquipmentComponentRepository? components})`

The provider builds `firstStages` from `equipmentComponentsIndexProvider`, and
reads a stage missing from the diver's list with `getEquipmentByIds`. Apply
reads the stage again, projects it, runs `gearItemWithCatalogueApplied`
unchanged, splits the result and writes both items. A pair whose set now has a
different stage, or a different number of them, is skipped.

- [ ] **Step 1: Write the failing tests:**
  - Apply writes the facts to the stage and the link to the set, in one bulk
    History entry; the count is one item per pair.
  - a stage value changed since the list was built stays.
  - a stage swapped since the list was built: skipped, nothing written.
  - No thanks declines on the set what the stage has empty.
  - a set and its stage both in one Apply end with both links.
  - pairing: a linked set whose stage holds every value is not listed.
- [ ] **Step 2: Run both.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run both**, with `gear_catalogue_apply_service_test.dart` and
  `gear_catalogue_apply_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(equipment): bulk catalogue review writes a set's first stage`

### Task 7: Agent writes

**Files:**
- Create: `lib/features/agent_access/data/writes/families/equipment_first_stage_rule.dart`
- Modify: `equipment_writes.dart` (`refuse`, after `attributeProblem`)
- Test: `test/features/agent_access/data/writes/families/equipment_first_stage_rule_test.dart`

**Interfaces:**
`Future<PlanBlock?> firstStageSpecProblem(WriteCheck check, RecordRepositories r, EquipmentType type)`,
answering `BlockReason.invalidValue` with "attributes: lp_ports belongs to this
regulator's first stage; write it on <name> (<id>)." The parts are the stored
ones, less those the set of changes has already deleted, plus those it created.

- [ ] **Step 1: Write the failing tests:** a new or changed value on a set is
  refused, naming the stage; the stored value repeated is allowed; leaving it
  out is allowed; a regulator with no stage is allowed; the stage itself is
  allowed; a part added, or removed, earlier in the same change set counts.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run it**, with `equipment_item_rules_din_thread_test.dart`.
  Expected: PASS.
- [ ] **Step 5: Commit** `feat(agent-access): refuse first stage specs on a regulator set`

### Task 8: Finish

- [ ] **Step 1:** After screenshots of the before shots' screens, plus the
  notice, the move sheet and the two-stage page, at phone and desktop widths.
- [ ] **Step 2:** `dart format .` and `flutter analyze`. Expected: no changes,
  no issues.
- [ ] **Step 3:** Check each spec section against the finished code.
- [ ] **Step 4:** Push and open the PR with `Closes #5807`.
