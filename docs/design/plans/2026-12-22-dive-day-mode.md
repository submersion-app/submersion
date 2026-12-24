# Dive Day Mode Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A full-screen Dive day page for the phone on the boat: one big button for the next step, and a five-question debrief after each dive (issue #6052).

**Architecture:** A new `lib/features/dive_day/` feature that stores nothing. Its step is a pure function of the GPS recorder's status, the open draft and an in-memory "debrief open" value. Marks go through the existing `DiveMarkService`, debrief answers through `DiveEditSaveService.save`, and the recording start and stop flows are lifted out of `GpsRecordCard` so both callers share them.

**Tech Stack:** Flutter, Riverpod (`package:submersion/core/providers/provider.dart`), go_router, Drift (read only), `flutter gen-l10n`.

**Spec:** `docs/design/specs/2026-12-22-dive-day-mode-design.md`

## Global Constraints

- No new table, column, sync change or stored preference.
- Offered only where `canRecordGpsTracks` is true and `DeviceCapabilities.isBrowser` is false.
- Dive times are wall clock flagged UTC: compare them with `asWallClockUtc(DateTime.now())`, never `.toLocal()`.
- Lengths are shown through `unitFormatterProvider`; clock times and dates through `UnitFormatter` (never a `DateFormat` named constructor).
- Colours from theme roles, gaps and radii from `Spacing` and `Radii`, deliberately large sizes as named constants with a doc comment. Status is an icon and a word, never colour alone.
- Watch settings with `settingsProvider.select`, never whole.
- A provider that reads dives self-invalidates on `diveRepositoryProvider.watchDivesChanges()`.
- A test that replaces process-wide state (`GeolocatorPlatform.instance`, `ScreenAwake.debugToggle`, `debugDefaultTargetPlatformOverride`) puts it back.
- Strings: `diveDay_` prefix in `lib/l10n/arb/app_en.arb`, each with an `@` description; run `flutter gen-l10n` after every ARB change.
- New files under `lib/` are covered by the architecture guards, which the pre-push hook runs; the tasks name the two or three guards worth running by path as they go.
- Files 200 to 400 lines, 800 at most. No emojis. Run `dart format .` and `flutter analyze` before each commit.
- Run only the test files a task names, by path. Never a folder.
- Commit messages name no tool; scope is `dive-day`.

## Review Focus

Conditions the spec implies but does not spell out, most likely first. Each has its test in the task named.

1. Two quick taps on a big mark button make one draft, and the button cannot fire again while its mark is in flight (Task 7).
2. A mark or a debrief save that throws (full disk, or the dive deleted by a sync meanwhile) is logged and reported, never an unhandled error, and the page stays usable (Tasks 7 and 8).
3. The page is open across midnight: the day's list and the surface interval follow the new date without a reopen (Task 4).
4. "Save this spot as a site" with location off, permission denied for good, or no fix: a message, and nothing opens (Task 9).
5. A dive whose stored visibility range belongs to another scale matches no band exactly: the tile for the band it falls in is shown selected and tapping it writes nothing (Task 5).

## File Structure

```
lib/core/router/dive_day_location.dart                         kDiveDayLocation
lib/features/gps_log/data/services/gps_track_recorder.dart     + lastRealFix
lib/features/gps_log/presentation/gps_recording_actions.dart   start, stop, enter-water flows (from GpsRecordCard)
lib/features/dive_day/
  domain/dive_day_step.dart            DiveDayStep, diveDayStep()
  domain/dive_day_dives.dart           diveDayDives(), diveOwedDebrief(), DiveDaySummary
  presentation/dive_day_availability.dart      diveDayAvailable()
  presentation/debrief/debrief_answers.dart    DebriefQuestion, reads and writes over Dive
  presentation/debrief/dive_debrief_view.dart  the five question screens and their saves
  presentation/debrief/debrief_question_pages.dart  one widget per question
  presentation/providers/dive_day_providers.dart    clock, day's dives, open debrief, offered set
  presentation/pages/dive_day_page.dart        scaffold, status line, step switch, screen hold
  presentation/widgets/dive_day_action_button.dart  primary and secondary big buttons
  presentation/widgets/dive_day_choice_tile.dart    debrief tile
  presentation/widgets/dive_day_step_views.dart     Ready, Between dives, In the water
  presentation/widgets/dive_day_dives_list.dart     the day's dives and the summary
  presentation/widgets/dive_day_status_line.dart    recording state
  presentation/save_spot_as_site.dart          freshest fix, then /sites/new
```

Tests mirror these paths under `test/`.

---

### Task 1: The recorder exposes its last real fix

**Files:**
- Modify: `lib/features/gps_log/data/services/gps_track_recorder.dart`
- Test: `test/features/gps_log/gps_track_recorder_test.dart`

**Interfaces:**
- Produces: `({GeoPoint position, DateTime at})? get lastRealFix` on `GpsTrackRecorder`. `at` is real UTC, as `_lastRealFixAt` is. Null when idle or before the first real fix.

- [ ] **Step 1: Write the failing tests** in the existing test file, using its recorder harness:

```dart
test('lastRealFix is null before any fix and after stop', ...);
// expect(recorder.lastRealFix, isNull) before start, after start with no
// position, and after stop().
test('lastRealFix is the last position the stream delivered', ...);
// feed (10.0, 20.0) then (10.5, 20.5): position == GeoPoint(10.5, 20.5),
// at == that fix's arrival time.
test('a keepalive point does not move lastRealFix', ...);
// after a real fix, advance past the keepalive interval:
// state.lastFixAt moves, lastRealFix.at does not.
```

- [ ] **Step 2: Run** `flutter test test/features/gps_log/gps_track_recorder_test.dart`. Expected: the three new tests fail on the missing getter.
- [ ] **Step 3: Implement the getter** from `_lastPosition` and `_lastRealFixAt`; clear both wherever `stop()` already resets the recorder.
- [ ] **Step 4: Run the same file.** Expected: all pass.
- [ ] **Step 5: Commit** `feat(dive-day): expose the GPS recorder's last real fix`.

### Task 2: Share the recording card's flows

**Files:**
- Create: `lib/features/gps_log/presentation/gps_recording_actions.dart`
- Modify: `lib/features/gps_log/presentation/widgets/gps_record_card.dart`
- Test: `test/features/gps_log/presentation/gps_recording_actions_test.dart`; existing `test/features/gps_log/presentation/widgets/gps_record_card_draft_test.dart` and `test/features/gps_log/gps_record_card_test.dart` must pass unchanged.

**Interfaces:**
- Produces:
  - `enum GpsStartOutcome { started, locationOff, permissionDenied }`
  - `Future<GpsStartOutcome> startGpsRecording(WidgetRef ref, AppLocalizations l10n)`: the service check, the permission request, then `recorder.start` with the two notification strings. Shows nothing.
  - `Future<void> stopGpsRecording(BuildContext context, WidgetRef ref)`: the card's `_stop` as it is, with its open-draft dialog.
  - `Future<GpsStartOutcome> enterWaterStartingRecording(WidgetRef ref, AppLocalizations l10n, String diverId)`: start, then `enteredWater` whatever the outcome, a failed mark logged, `markingDraftProvider` invalidated. Returns the start outcome.

- [ ] **Step 1: Write the failing tests** with the fakes of `dive_mark_buttons_test.dart` (`FakeDiveMarks`, `markOverrides`, `harness`) and a spy recorder as in `gps_record_card_draft_test.dart`:

```dart
testWidgets('start returns locationOff and does not start the recorder', ...);
testWidgets('start returns permissionDenied when the request is refused', ...);
testWidgets('start returns started and starts the recorder', ...);
testWidgets('enter water marks the diver even when location is off', ...);
// marks.calls == ['entered:a'], outcome == GpsStartOutcome.locationOff
```

- [ ] **Step 2: Run the new file.** Expected: fails to compile.
- [ ] **Step 3: Move the three flows** into the new file. `GpsRecordCard` calls them and keeps its two snack bars, chosen from the outcome.
- [ ] **Step 4: Run** the new file and the two existing card test files. Expected: all pass.
- [ ] **Step 5: Commit** `refactor(dive-day): share the GPS recording card's start and stop flows`.

### Task 3: The step function

**Files:**
- Create: `lib/features/dive_day/domain/dive_day_step.dart`
- Test: `test/features/dive_day/domain/dive_day_step_test.dart`

**Interfaces:**
- Produces: `enum DiveDayStep { inWater, debrief, betweenDives, ready }` and `DiveDayStep diveDayStep({required bool draftOpen, required bool debriefOpen, required bool recording})`.

- [ ] **Step 1: Write the failing test**: all eight input combinations against the spec's order (an open draft wins, then an open debrief, then a running recorder, else ready).
- [ ] **Step 2: Run it.** Expected: fails to compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run it.** Expected: pass.
- [ ] **Step 5: Commit** `feat(dive-day): work out the dive day step from existing state`.

### Task 4: The day's dives

**Files:**
- Create: `lib/features/dive_day/domain/dive_day_dives.dart`, `lib/features/dive_day/presentation/providers/dive_day_providers.dart`
- Test: `test/features/dive_day/domain/dive_day_dives_test.dart`, `test/features/dive_day/presentation/providers/dive_day_providers_test.dart`

**Interfaces:**
- Produces (domain):
  - `List<Dive> diveDayDives(Iterable<Dive> dives, {required DateTime today})`: `today` is a wall-clock-UTC instant. Keeps a dive when it is not `isPlanned` and its `effectiveEntryTime` or its `exitTime` falls on `today`'s calendar date. Oldest entry first.
  - `Dive? lastSurfaced(List<Dive> dayDives)`: the one with the latest `exitTime`, or null.
  - `class DiveDaySummary { final int dives; final int withPosition; final int awaitingDownload; }` with `factory DiveDaySummary.of(List<Dive> dayDives)`: `withPosition` counts `entryLocation != null`, `awaitingDownload` counts `isDraft`.
- Produces (providers):
  - `diveDayClockProvider`: `StreamProvider.autoDispose<DateTime>`, `asWallClockUtc(DateTime.now())` now and then once a second. A `// no-tick:` comment says it reads no table.
  - `diveDayTodayProvider`: `Provider.autoDispose<DateTime>`, the clock's `wallClockUtcDayStart`, so watchers rebuild only at midnight.
  - `diveDayDivesProvider`: `FutureProvider.autoDispose<List<Dive>>`. Invalidates on `watchDivesChanges()`, watches `currentDiverIdProvider` and `diveDayTodayProvider`, reads `getDivesInRange(today minus 1 day, today plus 1 day, diverId:)` and returns `diveDayDives(...)`. Empty with no current diver.

- [ ] **Step 1: Write the failing domain tests:**

```dart
test('keeps a dive entered today and drops yesterday's and tomorrow's', ...);
test('keeps a dive entered 23:40 yesterday that surfaced 00:30 today', ...);
test('drops a plan not yet dived, keeps a draft and a logged dive', ...);
test('orders oldest entry first', ...);
test('lastSurfaced ignores a dive still open', ...);
test('summary counts dives, positions and drafts', ...);
// three dives, two with entryLocation, one isDraft => (3, 2, 1)
```

- [ ] **Step 2: Write the failing provider test** with a fake `DiveRepository` and a controllable clock override: the list re-reads when the dives stream ticks, and (Review Focus 3) when `diveDayTodayProvider` moves from 22 December to 23 December a dive entered on the 22nd leaves the list.
- [ ] **Step 3: Run both files.** Expected: fail to compile.
- [ ] **Step 4: Implement.**
- [ ] **Step 5: Run both files, then** `flutter test test/architecture/provider_change_tick_test.dart`. Expected: pass.
- [ ] **Step 6: Commit** `feat(dive-day): list the day's dives`.

### Task 5: Debrief answers

**Files:**
- Create: `lib/features/dive_day/presentation/debrief/debrief_answers.dart`; add `diveOwedDebrief` to `lib/features/dive_day/domain/dive_day_dives.dart`
- Test: `test/features/dive_day/presentation/debrief/debrief_answers_test.dart`; extend `test/features/dive_day/domain/dive_day_dives_test.dart`

**Interfaces:**
- Consumes: `diveVisibilityField`, `StoredVisibility`, `diveSwellField`, `StoredSwell`, `diveCurrentStrengthField`, `VisibilityScale.rangeFor / bandMatching / bandForRange / bandFor`, `SwellBand`, `swellBandForShown`.
- Produces:
  - `enum DebriefQuestion { visibility, current, swell, rating, note }`
  - `bool debriefAnswered(Dive dive, DebriefQuestion q)`: visibility is `!StoredVisibility.of(dive).isEmpty`, current is `currentStrength != null`, swell is `!StoredSwell.of(dive).isEmpty`, rating is `rating != null`, note is `notes.trim().isNotEmpty`.
  - `int debriefAnsweredCount(Dive dive)` (0 to 5) and `bool debriefHasTapAnswer(Dive dive)` (any of the first four).
  - `VisibilityBand? shownVisibilityBand(Dive dive, VisibilityScale scale)`: a stored range gives `bandMatching` else `bandForRange`; a stored distance gives `bandFor`; a legacy bucket gives the band of the same name; else null.
  - `SwellBand? shownSwellBand(Dive dive, DepthUnit unit)`: a stored range gives the band with that exact range; a stored height gives `swellBandForShown`.
  - `Dive withVisibilityBand(Dive dive, VisibilityScale scale, VisibilityBand band)`, `Dive withCurrent(Dive dive, CurrentStrength value)`, `Dive withSwellBand(Dive dive, SwellBand band)`, `Dive withRating(Dive dive, int stars)`, `Dive withNoteAdded(Dive dive, String text)`. Each `with...` returns the same instance when the tapped answer is the one already shown (so the save writes nothing); otherwise it writes through the editor's field (`diveVisibilityField.write`, `diveSwellField.write`). `withNoteAdded` trims, returns the dive unchanged for blank text, and joins to existing notes with one blank line.
  - `String debriefCardId(DebriefQuestion q)`: the `cardId` of the editor field that question writes, for History.
  - `Dive? diveOwedDebrief(List<Dive> dayDives, {required Set<String> offered})`: `lastSurfaced(dayDives)` when it `isDraft`, has no tap answer and its id is not in `offered`; else null.

- [ ] **Step 1: Write the failing tests:**

```dart
test('a band writes its metre range and clears a precise distance', ...);
// tropical scale, good => visibilityMinMeters 15, visibilityMaxMeters 30,
// visibilityMeters null
test('a precise 18 m shows Good on the tropical scale and tapping Good changes nothing', ...);
// identical(withVisibilityBand(dive, tropical, good), dive)
test('a range from another scale shows the band it falls in and tapping it writes nothing', ...);
// stored 10 to 20 m (Good on the temperate scale), read on tropical:
// shownVisibilityBand == tropical.bandForRange(range), and
// identical(withVisibilityBand(dive, tropical, thatBand), dive)
// (Review Focus 5)
test('tapping a different band replaces a precise distance', ...);
test('a swell band writes its range; a height shows its band', ...);
test('rating and current write their values', ...);
test('a note is appended after a blank line and a blank note changes nothing', ...);
// notes 'Plan: wall dive' + 'Saw a turtle' => 'Plan: wall dive\n\nSaw a turtle'
test('answered count ignores nothing and tap answers ignore the note', ...);
test('owed: the last surfaced draft with no tap answers, once', ...);
// not owed when: in offered, not a draft, has a rating, still open,
// or an earlier dive of the day
test('owed: a draft that kept its plan notes is still owed', ...);
```

- [ ] **Step 2: Run both files.** Expected: fail to compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run both files.** Expected: pass.
- [ ] **Step 5: Commit** `feat(dive-day): debrief answers over a dive`.

### Task 6: Big buttons and tiles

**Files:**
- Create: `lib/features/dive_day/presentation/widgets/dive_day_action_button.dart`, `lib/features/dive_day/presentation/widgets/dive_day_choice_tile.dart`
- Test: `test/features/dive_day/presentation/widgets/dive_day_controls_test.dart`

**Interfaces:**
- Produces:
  - `DiveDayActionButton({required String label, required IconData icon, required Future<void> Function()? onPressed, bool primary = true, String? caption})`. Primary: full width, at least `kDiveDayPrimaryMinHeight = 160` and at least a quarter of the viewport height. Secondary (`primary: false`): at least `kDiveDaySecondaryMinHeight = 64`. While its future runs it is disabled and ignores taps. A primary tap calls `HapticFeedback.mediumImpact()`. Null `onPressed` disables it.
  - `DiveDayChoiceTile({required String label, String? caption, required bool selected, required VoidCallback onTap})`: at least `kDiveDayTileMinHeight = 96`, selected shown by a container fill and a check icon, with `Semantics(selected:)`.

- [ ] **Step 1: Write the failing tests:**

```dart
testWidgets('the primary button is at least 160 tall and a quarter of the screen', ...);
// 390x844 surface => height >= 211
testWidgets('a second tap while the first is running does nothing', ...);
// onPressed completes on a Completer; tap twice; calls == 1 (Review Focus 1)
testWidgets('a disabled button ignores taps', ...);
testWidgets('at text scale 2.0 a long label wraps without overflow', ...);
testWidgets('a selected tile shows a check and is selected to a screen reader', ...);
```

- [ ] **Step 2: Run the file.** Expected: fails to compile.
- [ ] **Step 3: Implement** with theme roles and `textTheme.headlineSmall` for the primary label.
- [ ] **Step 4: Run the file.** Expected: pass.
- [ ] **Step 5: Commit** `feat(dive-day): big buttons and choice tiles`.

### Task 7: The page and its three plain steps

**Files:**
- Create: `lib/features/dive_day/presentation/pages/dive_day_page.dart`, `lib/features/dive_day/presentation/widgets/dive_day_step_views.dart`, `lib/features/dive_day/presentation/widgets/dive_day_status_line.dart`, `lib/features/dive_day/presentation/widgets/dive_day_dives_list.dart`
- Modify: `lib/features/dive_day/presentation/providers/dive_day_providers.dart`, `lib/l10n/arb/app_en.arb`
- Test: `test/features/dive_day/presentation/pages/dive_day_page_test.dart`, `test/features/dive_day/presentation/widgets/dive_day_dives_list_test.dart`

**Interfaces:**
- Consumes: Tasks 2, 3, 4, 5, 6; `markingDraftProvider`, `activeGpsRecordingProvider`, `diveMarkServiceProvider`, `currentDiverIdProvider`.
- Produces:
  - `openDebriefProvider`: `NotifierProvider<OpenDebrief, String?>` with `open(String diveId)` and `close()`; the dive whose debrief is showing.
  - `offeredDebriefsProvider`: `NotifierProvider<OfferedDebriefs, Set<String>>` with `add(String diveId)`; not auto-disposed, so it lasts the app session.
  - `diveDayStepProvider`: `Provider.autoDispose<DiveDayStep>` over the three inputs.
  - `DiveDayPage` (`ConsumerStatefulWidget`), `DiveDayDivesList({required List<Dive> dives, required void Function(Dive) onDebrief, required void Function(Dive) onOpenDive})`.

Behaviour to build, each with its test:

- Ready: **Start dive day** calls `startGpsRecording`; `locationOff` or `permissionDenied` shows a lasting inline notice (icon and words) and the page stays on Ready. A secondary **Entered water** calls `enterWaterStartingRecording`.
- Between dives: **Entered water** calls `DiveMarkService.enteredWater`; a caption shows the time since `lastSurfaced` when there is one. **End dive day** calls `stopGpsRecording`. (**Save this spot as a site** arrives in Task 9.)
- In the water: **Surfaced** calls `DiveMarkService.surfaced`, then opens the debrief for the dive it returned and adds it to `offeredDebriefsProvider`. Shows the elapsed time from `effectiveEntryTime` against `diveDayClockProvider` and the entry time.
- With no current diver, both Entered water buttons are disabled and a line says to choose a diver.
- After each mark, `markingDraftProvider` is invalidated. A mark that throws is logged and a message is shown; the button returns to enabled (Review Focus 2).
- On opening the page, and whenever the day's dives change while nobody is in the water and no debrief is open: `diveOwedDebrief(dayDives, offered:)`, if any, is opened and added to `offered`.
- A draft that becomes open while a debrief is showing closes the debrief (`openDebriefProvider.close()`).
- The status line: recording with its point count, waiting for a fix, or not recording, each as an icon and words.
- The list: one row per dive, "Dive n", entry time, duration once surfaced, position captured or not (icon and word), "k of 5". A row tap calls `onDebrief` (only for a surfaced dive); a trailing button calls `onOpenDive`, which pushes `/dives/<id>`. No list at all when empty. On Ready with at least one dive, the `DiveDaySummary` line and, where `deviceCapabilitiesProvider.diveComputerDownload`, a button that pushes `/dive-computers`.
- Layout: the primary button stays above a scrolling list; content is centred with a maximum width of `kDiveDayMaxContentWidth = 560`; in a short viewport the whole page scrolls.

- [ ] **Step 1: Add the English strings** the page needs under `diveDay_` and run `flutter gen-l10n`.
- [ ] **Step 2: Write the failing page tests** (harness as in `dive_mark_buttons_test.dart`, with provider overrides for the recorder state, the open draft and the day's dives):

```dart
testWidgets('idle with no dive: Start dive day and a smaller Entered water', ...);
testWidgets('location off keeps Ready and shows the notice', ...);
testWidgets('recording: Entered water marks the current diver', ...);
testWidgets('an open draft: Surfaced, with the elapsed time', ...);
// entry 10:00:00, clock 10:42:18 => finds '42:18'
testWidgets('a draft opened yesterday still shows Surfaced', ...);
testWidgets('Surfaced opens that dive's debrief', ...);
testWidgets('opening the page with an owed dive opens its debrief once', ...);
// close it, rebuild: it does not reopen
testWidgets('no current diver disables Entered water and says why', ...);
testWidgets('a mark that throws shows a message and leaves the button enabled', ...);
testWidgets('End dive day stops the recorder', ...);
testWidgets('no overflow at 320x568, 844x390, 1024x768 and at text scale 2.0', ...);
// 844x390 is a phone in landscape: the page scrolls, the buttons keep
// their minimum heights
```

- [ ] **Step 3: Write the failing list tests:** one dive and eight dives (the eighth is reachable by scrolling and the list reports no overflow), a dive with and without a position, "3 of 5", a row tap and the trailing button call their callbacks, an open dive's row does not open a debrief.
- [ ] **Step 4: Run both files.** Expected: fail to compile.
- [ ] **Step 5: Implement.**
- [ ] **Step 6: Run both files.** Expected: pass.
- [ ] **Step 7: Commit** `feat(dive-day): the Dive day page and its steps`.

### Task 8: The debrief

**Files:**
- Create: `lib/features/dive_day/presentation/debrief/dive_debrief_view.dart`, `lib/features/dive_day/presentation/debrief/debrief_question_pages.dart`
- Modify: `lib/features/dive_day/presentation/pages/dive_day_page.dart`, `lib/l10n/arb/app_en.arb`
- Test: `test/features/dive_day/presentation/debrief/dive_debrief_view_test.dart`

**Interfaces:**
- Consumes: Task 5; `diveEditSaveServiceProvider`, `paginatedDiveListProvider.notifier.refreshAfterWrite`, `captureRulesAfterEdit(context, ref, subject: RuleSubject.dives, ids: {diveId})`, `effectiveVisibilityScale`, `tripScaleResolutionProvider`, `settingsProvider.select((s) => s.visibilityScales)`, `unitFormatterProvider`.
- Produces: `DiveDebriefView({required String diveId, required VoidCallback onClose})`.

Behaviour:

- Reads the dive by id and re-reads it after each save, so each question shows what is stored.
- The visibility scale: `effectiveVisibilityScale(diverScales:, waterType: dive.waterType ?? dive.site?.waterType, tripScale:)` with the trip scale from `tripScaleResolutionProvider(dive.tripId)` when the dive has a trip.
- Tile captions: each band's range in the diver's depth unit ("5 to 15 m", "under 5 m", "30 m or more"), reusing the editor's range wording where a formatter for it exists.
- A tile tap: `save(diveId:, apply: (stored) => with...(stored, ...), changedCardIds: {debriefCardId(q)})`, then `refreshAfterWrite(before:, after:)` when the save returned a result, then the next question. A null result (nothing changed) just moves on.
- Rating: five large stars in a row; tapping the nth sets n.
- Note: an empty multi-line field, a line saying the text is added to the dive's notes when it already has some, and a big Done that saves `withNoteAdded` and closes.
- Progress "n of 5", Back (closes on the first question), Skip (closes on the last), and Close in the header. `PopScope` routes the system back gesture to Close.
- The after-edit rules are captured once in `initState` (after the first frame) and `runAndReport()` runs once on close when at least one save returned a result.
- A save that throws is logged, a message is shown, and the debrief closes (Review Focus 2).

- [ ] **Step 1: Add the English strings** and run `flutter gen-l10n`.
- [ ] **Step 2: Write the failing tests** with a fake `DiveEditSaveService` that applies `apply` to an in-memory dive and records `changedCardIds`:

```dart
testWidgets('tapping Good saves the tropical range 15 to 30 m and shows Current', ...);
testWidgets('a dive on a trip with the cold water scale saves 6 to 12 m for Good', ...);
testWidgets('captions follow the diver's depth unit', ...);
// imperial diver: the Poor tile's caption is in feet
testWidgets('a stored answer shows selected; tapping it moves on without a save', ...);
testWidgets('Skip moves on without a save; Back returns; Back on the first closes', ...);
testWidgets('four stars saves rating 4', ...);
testWidgets('Done appends the note and closes', ...);
testWidgets('Close and the system back gesture call onClose', ...);
testWidgets('the rules run once on close after a save, and not at all without one', ...);
testWidgets('a save that throws shows a message and closes', ...);
testWidgets('no overflow at 320x568 and at text scale 2.0', ...);
```

- [ ] **Step 3: Run the file.** Expected: fails to compile.
- [ ] **Step 4: Implement,** and show the view from `DiveDayPage` when the step is `debrief`.
- [ ] **Step 5: Run this file and** `test/features/dive_day/presentation/pages/dive_day_page_test.dart`. Expected: pass.
- [ ] **Step 6: Commit** `feat(dive-day): the after-dive debrief`.

### Task 9: Screen hold and Save this spot as a site

**Files:**
- Create: `lib/features/dive_day/presentation/save_spot_as_site.dart`
- Modify: `lib/features/dive_day/presentation/pages/dive_day_page.dart`, `lib/features/dive_day/presentation/widgets/dive_day_step_views.dart`, `lib/l10n/arb/app_en.arb`
- Test: `test/features/dive_day/presentation/save_spot_as_site_test.dart`, `test/features/dive_day/presentation/pages/dive_day_screen_hold_test.dart`

**Interfaces:**
- Consumes: Task 1's `lastRealFix`; `LocationService.instance`; `NewSiteSeed`; `ScreenAwake.acquire()` and `ScreenAwakeHold.release()`.
- Produces:
  - `Future<GeoPoint?> freshestFix(GpsTrackRecorder recorder, {required Future<GeoPoint?> Function() oneShot, DateTime Function()? now})`: the recorder's `lastRealFix` when it is at most `kDiveDayFreshFix = Duration(seconds: 30)` old, else `oneShot()`.
  - `Future<void> saveSpotAsSite(BuildContext context, WidgetRef ref)`: pushes `/sites/new` with `extra: NewSiteSeed(location: fix)`, or shows a message when there is no fix.
  - `const kDiveDayScreenHold = Duration(minutes: 5)`.

- [ ] **Step 1: Write the failing tests:**

```dart
test('a 10 second old recorder fix is used and no one-shot is asked for', ...);
test('a 31 second old recorder fix asks for a one-shot', ...);
test('no recorder fix and a one-shot that returns null gives null', ...);
testWidgets('with no fix a message is shown and nothing is pushed', ...);
// covers location off and permission denied for good (Review Focus 4)
testWidgets('with a fix /sites/new opens seeded with it', ...);
testWidgets('the screen is held on Between dives and Debrief only', ...);
// ScreenAwake.debugToggle records; debugHolders == 1 between dives,
// 0 on Ready and In the water
testWidgets('the hold is released after five minutes without a touch and taken again on a touch', ...);
testWidgets('leaving the page releases the hold', ...);
```

Each screen-hold test ends with `ScreenAwake.debugReset()` in a `tearDown`.

- [ ] **Step 2: Run both files.** Expected: fail to compile.
- [ ] **Step 3: Implement.** The page wraps its body in a `Listener` whose pointer-down restarts a five-minute timer; one `ScreenAwakeHold?` field is taken when the step is `betweenDives` or `debrief` and the timer is live, and released otherwise and in `dispose`.
- [ ] **Step 4: Run both files.** Expected: pass.
- [ ] **Step 5: Commit** `feat(dive-day): hold the screen between dives and save the spot as a site`.

### Task 10: Route, gating and entry points

**Files:**
- Create: `lib/core/router/dive_day_location.dart`, `lib/features/dive_day/presentation/dive_day_availability.dart`
- Modify: `lib/core/router/app_router.dart`, `lib/core/router/web_unavailable_routes.dart`, `lib/features/gps_log/presentation/widgets/gps_record_card.dart`, `lib/features/dive_log/presentation/widgets/add_dive_bottom_sheet.dart`, `lib/l10n/arb/app_en.arb`, `docs/developer/navigation.md`
- Test: `test/features/dive_day/presentation/dive_day_availability_test.dart`, `test/features/dive_day/presentation/dive_day_entry_points_test.dart`; the existing test file for `web_unavailable_routes.dart` if one pins its tables

**Interfaces:**
- Produces: `const kDiveDayLocation = '/dive-day'`; `bool diveDayAvailable(DeviceCapabilities caps) => canRecordGpsTracks && !caps.isBrowser`.

Behaviour:

- A top-level `GoRoute` at `kDiveDayLocation`, `parentNavigatorKey: rootNavigatorKey`, building `DiveDayPage`, with a `redirect` to `kTracksLocation` when `diveDayAvailable` is false on a native app.
- In a browser the route is in `webUnavailableRoutePrefixes`, under a new `WebUnavailableFeature.diveDay(WebUnavailableReason.background)`, with its label wherever the other features' labels are switched on.
- `GpsRecordCard`: an "Open dive day" `OutlinedButton.icon`, last in the column in both the recording and the idle state, shown when `diveDayAvailable`. It pushes `kDiveDayLocation`.
- `showAddDiveBottomSheet`: a "Dive day" `ListTile` (icon `Icons.sailing`, a one-line subtitle) after Plan a dive, shown when `diveDayAvailable(caps)`. It pops the sheet and pushes `kDiveDayLocation`.
- `docs/developer/navigation.md`: the route in the reference table.

- [ ] **Step 1: Add the English strings** and run `flutter gen-l10n`.
- [ ] **Step 2: Write the failing tests:**

```dart
test('available on iOS and Android apps, not on macOS, not in a browser', ...);
// debugDefaultTargetPlatformOverride set and restored in each test
testWidgets('the recording card shows Open dive day on a phone and not on a desktop', ...);
testWidgets('the Add dive sheet shows Dive day on a phone and not in a browser', ...);
testWidgets('tapping either opens /dive-day', ...);
test('the route redirects to Tracks on a desktop app', ...);
test('/dive-day is unavailable in a browser', ...);
```

- [ ] **Step 3: Run the two files.** Expected: fail to compile.
- [ ] **Step 4: Implement.**
- [ ] **Step 5: Run the two files, the existing card tests** (`test/features/gps_log/gps_record_card_test.dart`, `test/features/gps_log/presentation/widgets/gps_record_card_draft_test.dart`), the add-dive sheet's existing test file if there is one, and `flutter test test/architecture/web_compile_seams_test.dart test/architecture/host_platform_single_source_test.dart`. Expected: pass.
- [ ] **Step 6: Commit** `feat(dive-day): open Dive day from Tracks and the Add dive sheet`.

### Task 11: Translations and the user guide

**Files:**
- Modify: the eleven other `lib/l10n/arb/app_*.arb` files and the generated `app_localizations*.dart`; `docs/user/how-to-guides.md`, `docs/user/_sidebar.md`, `docs/user/how-to-gps-track-logging.md`
- Create: `docs/user/how-to-dive-day.md`, images under `docs/user/images/how-to/dive-day/`

- [ ] **Step 1: Translate every `diveDay_` string** into ar, de, es, fr, he, hu, it, ja, nl, pt and zh, reusing each language's existing wording for "Entered water", "Surfaced", visibility, current and swell. Run `flutter gen-l10n`.
- [ ] **Step 2: Verify** each ARB holds the same `diveDay_` keys as English:

```bash
for f in lib/l10n/arb/app_*.arb; do echo "$f $(grep -c '^  "diveDay_' "$f")"; done
```

Expected: the same count on every line.

- [ ] **Step 3: Write the guide** in the shape of `how-to-gps-track-logging.md`: what you end up with, before you start, then one numbered section per step of the day, with the after screenshots taken for the PR. Link it from the two index files and add one sentence with a link to the GPS logging guide.
- [ ] **Step 4: Run** `python3 scripts/checks/check_docs_links.py` and `flutter analyze`. Expected: both clean.
- [ ] **Step 5: Commit** `feat(dive-day): translations and the Dive day guide`.
