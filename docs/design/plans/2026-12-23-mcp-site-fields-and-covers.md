# MCP Site Fields and Covers Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An agent can write every field the site editor sets, and choose or clear the cover photo of a site, dive, trip or gear item.

**Architecture:** Four plain site fields join `SiteWrites`. Covers get one shared file that asks the app's own cover repositories whether a photo qualifies and writes through them. A new list-of-references codec lets the planner check dive type ids as it checks any other reference.

**Tech Stack:** Dart, Flutter, Drift, flutter_test.

**Spec:** [2026-12-23-mcp-site-fields-and-covers-design.md](../specs/2026-12-23-mcp-site-fields-and-covers-design.md)

## Global Constraints

- Field names are exactly `entry_methods`, `exit_methods`, `altitude_m`, `dive_type_ids` and `cover_media_id`.
- `altitude_m` on a site takes 0 to 6000, or null.
- The cover rule is never copied: ask `CoverPhotoRepository.coverFor` or `GearPhotoRepository.coverFor`.
- Covers are updates only, and a cover-only update never runs the record's normal save.
- No file goes over 800 lines. No em-dashes, no emojis.
- Run only the test files a task names. The pre-push hook runs the wider checks.

## Review Focus

- A record whose cover names a photo that is gone: clearing it or choosing another still works (Task 3).
- A dive type already on the site that this profile cannot see: the rest of the list can still be edited (Task 2).
- The photo leaves the record between preview and apply, or earlier in the same set: nothing is written, and the reply says why (Task 3).
- A cover and other fields in one operation: both are saved, and one revert restores both (Task 4).
- A diver who reads feet: the confirm dialog shows a site altitude in the altitude unit (Task 5).

---

### Task 1: Entry methods, exit methods and altitude on sites

**Files:**
- Modify: `lib/features/agent_access/data/writes/families/site_writes.dart`, `lib/features/agent_access/data/documents/site_documents.dart`
- Test: `test/features/agent_access/data/writes/site_writes_test.dart`, create `test/features/agent_access/data/writes/site_place_fields_writes_test.dart`

**Interfaces:**
- Produces: `siteDocument` key `altitude_m`; write keys `entry_methods`, `exit_methods` (`FieldCodec.enumSet(EntryMethod.values)`) and `altitude_m` (`FieldCodec.number(min: 0, max: 6000, nullable: true)`).

- [ ] **Step 1: Write the failing tests** through `ChildWriteHarness.run` on a site made with `createOp('sites', ...)`:
  - `entry_methods: ['shore', 'boat']` reads back in `EntryMethod.values` order, and `[]` clears it.
  - `exit_methods` does the same on its own and leaves `entry_methods` alone.
  - `altitude_m: 1200` reads back, null clears it, and `-1` and `6001` are blocked with `BlockReason.invalidValue`.
  - A create with all three fields stores them.
  - Reverting an update restores all three old values.
  - Add the three keys to the samples of `every codec key has a column`.
- [ ] **Step 2: Run both files.** Expected: FAIL with `unknown_field`.
- [ ] **Step 3: Implement.** `_applied` takes an enum set as parsed (names joined with commas) or as a list, through `decodeEntryMethods`.
- [ ] **Step 4: Run both files.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(agent-access): write a site's entry, exit and altitude`.

### Task 2: A site's own dive types

**Files:**
- Modify: `field_codec.dart`, `write_planner.dart`, `write_planner_children.dart` (all in `lib/features/agent_access/data/writes/`), `families/site_writes.dart`
- Test: `field_codec_test.dart`, `site_place_fields_writes_test.dart`, `site_writes_test.dart`

**Interfaces:**
- Produces: `const factory FieldCodec.referenceList(String refEntity, {int maxItems, bool nullable}) = ReferenceListCodec`. The parsed value is the ids as a JSON list, in the order sent. `ReferenceListCodec.refEntity` is public.
- `_fieldRefs(entry, values, {Map<String, Object?> document})` yields each id of a `ReferenceListCodec` that the document's list does not already hold.

- [ ] **Step 1: Write the failing codec tests:** a list parses and `wire` returns it, `[]` is kept apart from null, and a blank id, a repeated id, a non-list and more than `maxItems` are refused.
- [ ] **Step 2: Write the failing site tests** for `dive_type_ids`:
  - Two built-in dive types read back in order, `[]` reads back as `[]`, and null reads back as null.
  - An unknown id is `unknownReference`; another profile's custom type is `otherProfileReference`.
  - With another profile's type already stored on the site, a list that keeps it and adds a built-in type is allowed.
  - The plan item's `names` holds the added type's name.
- [ ] **Step 3: Run the files.** Expected: FAIL.
- [ ] **Step 4: Implement** the codec, the planner's three uses of a field reference (check, marker, names) and the site field.
- [ ] **Step 5: Run the files and `write_planner_test.dart`.** Expected: PASS.
- [ ] **Step 6: Commit** `feat(agent-access): write a site's own dive types`.

### Task 3: The shared cover rule, and covers on sites

**Files:**
- Create: `lib/features/agent_access/data/writes/families/cover_writes.dart`, `test/features/agent_access/data/writes/cover_writes_test.dart`
- Modify: `families/site_writes.dart`, `families/media_writes.dart`, `data/documents/site_documents.dart`, `data/records/record_repositories.dart`

**Interfaces:**
- Produces, in `cover_writes.dart`:
  - `const coverKey = 'cover_media_id'` and `const coverCodec = FieldCodec.reference('media', nullable: true)`
  - `enum AgentCover { site, dive, trip, gear }`
  - `Future<PlanBlock?> coverProblem(RecordRepositories r, AgentCover kind, WriteCheck check)`
  - `Future<void> writeCover(RecordRepositories r, AgentCover kind, String id, Map<String, Object?> values)`, which does nothing when `values` lacks `coverKey` and turns the repositories' `ArgumentError` into an `AgentToolException` with `writeRefused`
  - `Map<String, Object?> withoutCover(Map<String, Object?> values)`
- Produces, on `RecordRepositories`: `covers` (`CoverPhotoRepository`) and `gearPhotos` (`GearPhotoRepository`).
- `MediaWrites.titleOf` returns the caption, else `original_filename`, so a plan names the photo.

- [ ] **Step 1: Write the failing site tests:**
  - A photo on the site, and one on a dive at the site, can each be the cover. Null clears it.
  - A photo of another site is blocked with `invalidValue`; a missing id is `unknownReference`.
  - A create that names a cover is blocked with `notPermitted`.
  - A stored cover whose photo is gone can be cleared and replaced.
  - When an earlier operation in the set takes the photo off the dive, apply throws `writeRefused` and nothing in the set is written.
  - A cover-only update leaves every other site column as it was.
  - On a shared library site a read-only profile may set the cover but not `altitude_m`, and the site is not marked pending for sync.
  - Reverting restores the old cover.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement.** The refusal names the rule and says a photo attached earlier in the same set needs a set of its own. `cover_media_id` joins `_privateKeys`. `writeCover` runs last in `update`.
- [ ] **Step 4: Run it with `site_writes_test.dart` and `media_writes_test.dart`.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(agent-access): choose a site's cover photo`.

### Task 4: Covers on dives, trips and gear

**Files:**
- Create: `lib/features/agent_access/data/writes/families/dive_buddy_ops.dart`
- Modify: `families/dive_writes.dart`, `families/trip_writes.dart`, `families/equipment_writes.dart`, `data/documents/dive_document.dart`, `data/documents/trip_documents.dart`
- Test: `cover_writes_test.dart`

**Interfaces:**
- Consumes: everything Task 3 produces.
- Produces: `Future<List<BuddiesOp>> buddyOps(RecordRepositories r, RelationDelta delta)`, moved unchanged from `DiveWrites._buddyOps` with its two helpers, so `dive_writes.dart` stays under 800 lines.

- [ ] **Step 1: Write the failing tests:**
  - Dive: its own photo is accepted, another dive's is refused, null clears.
  - Trip: its own photo, a dive's on the trip and a dive's on a side trip are accepted; an unrelated one is refused.
  - Gear: an identification photo is accepted; a video, a check-in photo and another item's photo are refused.
  - For each: a create that names a cover is blocked, and a cover-only update leaves the other columns alone.
  - A dive's `cover_media_id` and `notes` in one operation are both saved, and one revert restores both.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Move the buddy helpers, then implement the three covers.**
- [ ] **Step 4: Run it with `dive_writes_test.dart`, `dive_relation_writes_test.dart`, `trip_writes_test.dart`, `equipment_writes_test.dart` and `dive_document_test.dart`.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(agent-access): choose a dive, trip or gear cover`.

### Task 5: What the diver reads before allowing it

**Files:**
- Modify: `lib/features/agent_access/presentation/widgets/agent_write_confirm_dialog.dart`
- Test: the dialog's existing widget test file

- [ ] **Step 1: Capture the dialog as it is now** for the PR, with a cleared list, dive types and an altitude in feet.
- [ ] **Step 2: Write the failing tests:**
  - An empty list reads as `settings_agentAccess_confirm_none`.
  - A list of ids reads by the names the plan holds.
  - `altitude_m` reads in the diver's altitude unit while depth is in the other unit.
- [ ] **Step 3: Run it.** Expected: FAIL.
- [ ] **Step 4: Implement** in `agentValueText` and `shown`.
- [ ] **Step 5: Run it.** Expected: PASS. Capture the same dialog again.
- [ ] **Step 6: Commit** `fix(agent-access): show lists and altitude readably before a write`.
