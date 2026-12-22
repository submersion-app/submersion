# Media Thumbnail Size Persistence Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The media library's thumbnail size slider stop survives an app restart, and stays on each device (issue #5583).

**Architecture:** `MediaThumbnailScaleNotifier` takes an `AppSettingsRepository`, reads the stored stop once at construction (as `MediaLibraryViewModeNotifier` and `MediaLibrarySortNotifier` do) and writes it on each step change. The key joins `deviceLocalSettingsKeys`, which keeps it out of sync, export, import and the change log.

**Tech Stack:** Flutter, Riverpod (`StateNotifierProvider`), Drift key-value `settings` table.

**Spec:** `docs/design/specs/2026-12-09-media-thumbnail-size-persistence-design.md`

## Global Constraints

- Setting key: `media_library_thumbnail_step`. Value: the stop as a decimal integer string, `"0"` to `"6"`.
- Device-local: the key is in `deviceLocalSettingsKeys`.
- Default when nothing valid is stored: the middle stop, `(kMediaThumbnailSteps - 1) ~/ 2` (3).
- The held row height is never stored.
- No em-dashes in code, comments or docs.

## Review Focus

- A stored value that is not a whole number in 0..6 (`"abc"`, `""`, `"3.5"`, `"7"`, `"-1"`): keep the middle stop, never clamp a bad value into range or throw. (Test in Task 1.)
- The diver moves the slider before the start-up read returns: the read must not undo the choice. (Test in Task 1.)
- A step past either end (`stepBy` at 0 or 6) changes nothing and writes nothing. (Test in Task 1.)
- A failing write (`setRawSetting` rethrows) must not surface as an uncaught async error; the in-memory step still changes. (Test in Task 1.)
- A restored stop arriving after the grid has already held a height for the default stop must drop that height, or the rows stay at the default size. (Test in Task 1.)

---

### Task 1: Persist the stop in the notifier

**Files:**
- Modify: `lib/features/media/presentation/providers/media_thumbnail_scale_provider.dart` (provider and notifier at the bottom)
- Test: `test/features/media/presentation/media_thumbnail_scale_test.dart`

**Interfaces:**
- Produces: `MediaThumbnailScaleNotifier(AppSettingsRepository settings)`; `static const String MediaThumbnailScaleNotifier.settingKey = 'media_library_thumbnail_step'`. `setStep(int)` and `stepBy(int)` keep their `void` signatures. `hold` became `void hold(double rowHeight, {required int step})` during review: `step` is the stop the height was measured at, and a height for any other stop is ignored, so `MediaThumbnailRowHeightBuilder` passes `step: scale.step`.

- [ ] **Step 1: Write the failing tests.** In the `mediaThumbnailScaleProvider` group, build the container with `appSettingsRepositoryProvider.overrideWithValue(settings)`, where `settings` is a local `_FakeSettingsRepo extends AppSettingsRepository` holding a `Map<String, String> values` (same shape as in `media_library_sort_provider_test.dart`), plus a `failWrites` flag that makes `setRawSetting` throw. `tick()` is `Future<void>.delayed(Duration.zero)`. Tests:
  - `restores the stored stop at start-up`: `values['media_library_thumbnail_step'] = '5'`; read the provider, `await tick()`; `step == 5`.
  - `a restored stop drops a height held for the default`: stored `'5'`; read, `notifier.hold(180, step: 3)` (the default stop) before the tick; after `tick()`, `step == 5` and `rowHeight == null`.
  - `keeps the middle stop for a stored value it cannot use`: for each of `'abc'`, `''`, `'3.5'`, `'7'`, `'-1'`, a fresh container gives `step == 3` after `tick()`.
  - `saves each step change`: `setStep(5)` gives `values[key] == '5'`; `stepBy(-2)` gives `'3'`; `setStep(99)` gives `'6'`.
  - `a step past either end writes nothing`: `setStep(6)`, clear `values`, `stepBy(1)`; `values` is empty.
  - `a step chosen before the stored one arrives is kept`: stored `'1'`; read, `setStep(5)` before the tick; after `tick()`, `step == 5`.
  - `a failed save keeps the new step`: `failWrites = true`; `setStep(4)`; `await tick()`; `step == 4` and no uncaught error.
  - The existing tests in the group keep passing with the override in `setUp`.

- [ ] **Step 2: Run to verify they fail.**
  Run: `flutter test test/features/media/presentation/media_thumbnail_scale_test.dart`
  Expected: FAIL (the restore and save tests; nothing is read or written yet).

- [ ] **Step 3: Implement.** The provider passes `ref.watch(appSettingsRepositoryProvider)`. The constructor starts at `const MediaThumbnailScale()` and runs `logFailure(_prime(), MediaThumbnailScaleNotifier, 'prime')`. `_prime` reads the key; it applies the value only when `mounted`, the value is exactly the text written for a stop (`'0'` to `'6'`, matched like the view mode's name rather than parsed, since the number-parsing architecture guard forbids `tryParse` in presentation code), and no step has been chosen since construction (a `_chosen` flag that `setStep` sets). Applying it sets `state = MediaThumbnailScale(step: stored)`, which drops any held height. `setStep` sets the flag, updates the state as today, then saves with `logFailure(_settings.setRawSetting(settingKey, '$clamped'), MediaThumbnailScaleNotifier, 'save')`. `stepBy` is unchanged (it already skips `setStep` at an end). Replace the provider doc comment "Kept for the session, not persisted" with one saying the stop is remembered on this device (issue #5583) and the held height is not.

- [ ] **Step 4: Run to verify they pass.**
  Run: `flutter test test/features/media/presentation/media_thumbnail_scale_test.dart`
  Expected: PASS.

- [ ] **Step 5: Commit** `feat(media): remember the library thumbnail size across restarts`.

### Task 2: Keep the key on each device

**Files:**
- Modify: `lib/core/services/sync/device_local_fields.dart` (`deviceLocalSettingsKeys` and its audit comment)
- Modify: `docs/user/multi-device-sync.md` ("Stays on each device" table)
- Test: `test/core/services/sync/device_local_fields_test.dart`

**Interfaces:**
- Consumes: `MediaThumbnailScaleNotifier.settingKey` from Task 1 (test only; `lib/core` keeps the literal so it does not import a feature).

- [ ] **Step 1: Write the failing test** `the media library thumbnail size is a device-local settings key`: `expect(deviceLocalSettingsKeys, contains(MediaThumbnailScaleNotifier.settingKey))`.

- [ ] **Step 2: Run to verify it fails.**
  Run: `flutter test test/core/services/sync/device_local_fields_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement.** Add `'media_library_thumbnail_step'` to `deviceLocalSettingsKeys` with the comment "A stop's size depends on the pane it is shown in (issue #5583)." Leave the audit paragraph's list of syncing keys as it is (it lists only syncing keys). In the doc table, add the row `| The media library's thumbnail size | A size that suits a computer is too large for a phone |`.

- [ ] **Step 4: Run to verify it passes.**
  Run: `flutter test test/core/services/sync/device_local_fields_test.dart`
  Expected: PASS.

- [ ] **Step 5: Verify and commit.** `dart format .`, `flutter analyze` (no issues), then commit `feat(media): keep the library thumbnail size on each device`.
