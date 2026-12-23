# Voice Assistant Actions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:executing-plans
> to implement this plan task by task, inline in one session. Steps use
> checkbox (`- [ ]`) syntax for tracking.

**Goal:** Siri and Android assistants can open the diver's last dive and say
when it was and how many dives they logged this year.

**Architecture:** A Dart core answers a question from the open database. A
background Dart entry point checks that it may answer, opens the database and
sends the sentence over a method channel. Thin Swift and Kotlin adapters start
that entry point in a Flutter engine with no screen. "Show" is a link the
running app handles.

**Tech stack:** Dart, Drift, App Intents (Swift, iOS 16+), the platform
`android.app.appfunctions` API (Kotlin, Android 16+).

**Spec:** `docs/design/specs/2026-12-23-voice-assistant-actions-design.md`

## Global Constraints

- iOS deployment target stays 15.0; everything new is `@available(iOS 16.0, *)`.
- No new package, and no change to the Gradle, Kotlin or Android plugin versions.
- App Lock enabled means no dive details, checked before anything is opened.
- A voice request never creates or upgrades a database and never changes a dive.
- Text the diver hears comes from the ARB files, in all 12 languages. Native
  code holds only action titles, phrases and one failure sentence.
- Dive times are wall clock stored as UTC. "Now" is
  `NoFlyService.wallClockNowUtc()`, never `DateTime.now().toUtc()`.
- No em-dashes in any text. No mention of AI tools in commits or the PR.
- Run only the test files a task names. Never a folder, never the suite.

## Review Focus

1. A dive late last night, asked about just after midnight: "Yesterday", in any
   time zone. (Task 1)
2. A first install where setup was never finished: "You haven't logged any
   dives yet" or "can't read", and no database file appears. (Task 3)
3. Two questions in quick succession, or a question while the app is open: both
   are answered and the app keeps working. (Tasks 5, 6, 7)
4. A dive with only a date: a sentence with no stray commas or "null". (Task 1)
5. "Show" while the diver is on another screen or in the middle of an edit: the
   dive opens on top, and nothing being edited is lost. (Task 4)

## Files

| File | Holds |
| --- | --- |
| `lib/features/voice_actions/domain/voice_question.dart` | The questions and their wire names |
| `lib/features/voice_actions/domain/voice_answer.dart` | The result: a case and a sentence |
| `lib/features/voice_actions/domain/voice_sentences.dart` | Every sentence, from l10n |
| `lib/features/voice_actions/data/last_done_dive.dart` | Which dive is the last one; used by "ask" and "show" |
| `lib/features/voice_actions/data/voice_answerer.dart` | Question in, answer out, on an open database |
| `lib/features/voice_actions/data/background_voice_answer.dart` | The checks, the open, the time limit |
| `lib/features/voice_actions/voice_entry_point.dart` | The Dart `main` native code starts |
| `lib/features/voice_actions/presentation/services/last_dive_link_dispatcher.dart` | The `submersion://last-dive` link |
| `ios/Runner/VoiceActionRunner.swift`, `VoiceActionIntents.swift` | iOS adapter |
| `ios/Runner/AppShortcuts.xcstrings`, `Localizable.xcstrings` | Phrases and titles |
| `android/app/src/main/kotlin/app/submersion/VoiceActionRunner.kt`, `VoiceAppFunctionService.kt` | Android adapter |
| `android/app/src/main/assets/voice_app_functions.xml` | Function descriptions |
| `docs/user/voice-assistants.md` | User guide |

---

### Task 1: Questions, answers and sentences

**Files:** create the three `domain/` files above; add keys to all 12
`lib/l10n/arb/app_*.arb`; test
`test/features/voice_actions/domain/voice_sentences_test.dart`.

**Interfaces, produces:**

```dart
enum VoiceQuestion {
  lastDive('last_dive'),
  divesThisYear('dives_this_year');
  final String wireName;
  static VoiceQuestion? fromWireName(String? name);
}

enum VoiceAnswerKind {
  answered, noDives, locked, demoMode, unreadable, folderUnreachable,
  upgradePending,
}

class VoiceAnswer extends Equatable {
  const VoiceAnswer(this.kind, this.text);
  final VoiceAnswerKind kind;
  final String text;
}

String lastDiveSentence({
  required AppLocalizations l10n,
  required UnitFormatter units,
  required Dive dive,
  required DateTime nowWallClockUtc,
});
String divesThisYearSentence(AppLocalizations l10n, int count);
/// For every kind except [VoiceAnswerKind.answered], which it rejects.
String voiceRefusalSentence(AppLocalizations l10n, VoiceAnswerKind kind);
```

ARB keys, English values:

| Key (`voiceActions_` +) | Value |
| --- | --- |
| `lastDive_today` / `_yesterday` | `Today` / `Yesterday` |
| `lastDive_daysAgo` | `{count, plural, =1{1 day ago} other{{count} days ago}}` |
| `lastDive_onDate` | `On {date}` |
| `lastDive_atSite` | `{when} at {site}` |
| `lastDive_withDetail` | `{text}, {detail}` |
| `lastDive_minutes` | `{count, plural, =1{1 minute} other{{count} minutes}}` |
| `lastDive_sentence` | `{text}.` |
| `yearCount` | `{count, plural, =0{You haven't logged any dives this year.} =1{You've logged 1 dive this year.} other{You've logged {count} dives this year.}}` |
| `noDives`, `locked`, `demoMode`, `unreadable`, `folderUnreachable`, `upgradePending` | the spec's sentences, word for word |

The joining keys exist because a comma and a full stop are not the same in
Arabic, Chinese and Japanese.

- [ ] **Step 1:** Write the failing tests. `now` is `DateTime.utc(2026, 12, 23, 0, 10)`
  and English, metric, unless said otherwise:

```dart
// site Blue Hole, 18.3 m, 42 min, entry 2026-12-20 10:00
expect(sentence, '3 days ago at Blue Hole, 18.3 m, 42 minutes.');
// entry 2026-12-22 23:30
expect(sentence, startsWith('Yesterday at'));
// entry today; no site, depth or runtime
expect(sentence, 'Today.');
// depth only, no site
expect(sentence, '3 days ago, 18.3 m.');
// 30 days before, then 31 days before (date format from settings)
expect(sentence30, startsWith('30 days ago'));
expect(sentence31, startsWith('On ${units.formatDate(dive.effectiveEntryTime)}'));
// imperial
expect(sentence, contains('60.0 ft'));
// only a bottom time of 40 minutes: not reported
expect(sentence, isNot(contains('minute')));
// a draft with entry and exit taps: not reported
expect(sentence, isNot(contains('minute')));
expect(divesThisYearSentence(en, 1), "You've logged 1 dive this year.");
```

  Plus one loop over `AppLocalizations.supportedLocales`: every sentence is not
  empty and has no `{`, `null` or doubled comma.
- [ ] **Step 2:** Run `flutter test test/features/voice_actions/domain/voice_sentences_test.dart`; expect a compile failure.
- [ ] **Step 3:** Add the ARB keys in all 12 languages, run `flutter gen-l10n`, implement. Days are the
  difference between the two calendar dates, not `Duration.inDays`. The depth is
  `formatDepth`'s number with a space before the unit. The runtime is
  `dive.measuredRuntime?.inMinutes`, left out when null or 0.
- [ ] **Step 4:** Run the test; expect a pass.
- [ ] **Step 5:** Commit `feat(voice-actions): sentences for the last dive and the yearly count`.

### Task 2: Answer from an open database

**Files:** create `data/last_done_dive.dart`, `data/voice_answerer.dart`; test
`test/features/voice_actions/data/voice_answerer_test.dart` (real in-memory
database through `setUpTestDatabase()`).

**Interfaces, produces:**

```dart
Future<Dive?> lastDoneDive({
  required DiveRepository dives,
  required String diverId,
  required DateTime nowWallClockUtc,
});

class VoiceAnswerer {
  VoiceAnswerer({
    required AppDatabase Function() db,
    DateTime Function() nowWallClockUtc = NoFlyService.wallClockNowUtc,
  });
  Future<VoiceAnswer> answer(VoiceQuestion question);
}
```

- [ ] **Step 1:** Write the failing tests:
  - no diver, and a diver with no dives: `noDives`, for both questions
  - several dives: the newest is named; another diver's newer dive is not
  - a newer undived plan and a newer future-dated dive are both skipped
  - a newer draft is the last dive, and is not in the yearly count
  - a dive excluded from statistics is not in the yearly count, and the count
    equals `InsightsRepository().getYearStats(year, diverId: id).diveCount`
  - dives only in an earlier year: "You haven't logged any dives this year."
  - the diver's units, date format and language are used; `system` follows the
    platform locale
  - the active diver id points at a deleted diver: the default diver is used
- [ ] **Step 2:** Run the file; expect a compile failure.
- [ ] **Step 3:** Implement. `lastDoneDive` is `getMostRecentDiveTimes` then
  `getDiveById`. The diver comes from
  `DiverContextLoader.resolveDiverId(null)`; its `unknownDiver` error is
  `noDives`. Any other error is not caught here.
- [ ] **Step 4:** Run the file; expect a pass.
- [ ] **Step 5:** Commit `feat(voice-actions): answer from the logbook`.

### Task 3: Answer in the background

**Files:** create `data/background_voice_answer.dart`, `voice_entry_point.dart`;
modify `lib/core/bootstrap/app_bootstrap_io.dart` (export the entry point, so
release builds keep it); test
`test/features/voice_actions/data/background_voice_answer_test.dart`; extend
`test/core/platform/data_isolation/data_isolation_entry_points_test.dart`.

**Interfaces, produces:**

```dart
Future<VoiceAnswer> answerInBackground(
  VoiceQuestion question, {
  required SharedPreferences prefs,
  required DemoPaths demoPaths,
  Future<VoiceAnswer> Function(VoiceQuestion)? answer, // test seam
  Duration timeout = const Duration(seconds: 10),
});

@pragma('vm:entry-point')
/// args.first is a wireName, or `device_locked` (the phone itself is locked),
/// which answers `locked` without any check or open.
Future<void> voiceActionMain(List<String> args);
```

Channel `app.submersion/voice_actions`, one call from Dart, method `answer`,
arguments `{'kind': <VoiceAnswerKind name>, 'text': <sentence>}`.

The checks run in this order, and the first that fails answers:

1. `appLockEnabled` gives `locked`
2. `backgroundWorkBlockedByDemoMode` gives `demoMode`
3. a restore marker (`RestoreJournal.hasMarker`) or a non-null
   `pendingAsidePath` gives `unreadable`
4. `prepareHeadlessDatabaseLocation` false gives `folderUnreachable` on iOS with
   a custom folder, else `unreadable`
5. `prepareHeadlessDatabaseKey` false gives `locked`
6. `openHeadlessDatabase` false gives `upgradePending`

- [ ] **Step 1:** Write the failing tests: one per line above; App Lock on
  answers `locked` without the `answer` seam being called and without a
  database file being touched; no database gives `unreadable` and creates no
  file; an `answer` that throws, and one that never finishes with a 50 ms
  timeout, both give `unreadable`; the database is closed afterwards in every
  case. `device_locked` answers `locked` and opens nothing. In the entry-point guard: `voiceActionMain` calls
  `installDataIsolation()` before `SharedPreferences.getInstance()`, and
  `app_bootstrap_io.dart` exports it.
- [ ] **Step 2:** Run both files; expect failures.
- [ ] **Step 3:** Implement. Refusals use `l10nForLocaleTag('system')`. Errors
  are logged through `LoggerService` after `attachHeadlessFileLogging`. An
  unknown or missing argument answers `unreadable`.
- [ ] **Step 4:** Run both files; expect a pass.
- [ ] **Step 5:** Commit `feat(voice-actions): answer with the app closed`.

### Task 4: Show the last dive

**Files:** create `presentation/services/last_dive_link_dispatcher.dart`; modify
`lib/app.dart` (create, `setReady` in `_updateNavigationReady`, dispose, open);
test `test/features/voice_actions/presentation/services/last_dive_link_dispatcher_test.dart`
and `test/features/voice_actions/presentation/open_last_dive_test.dart`.

**Interfaces, produces:**

```dart
const String lastDiveLink = 'submersion://last-dive';

class LastDiveLinkDispatcher {
  LastDiveLinkDispatcher({
    required IncomingLinkSource source,
    required Future<void> Function() open,
    DateTime Function()? clock,
  });
  void start();
  void setReady(bool ready);
  Future<void> dispose();
}

/// Pushes `/dives/<id>`, or goes to `/dives` when there is no dive.
Future<void> openLastDive({
  required GoRouter router,
  required Future<Dive?> Function() lastDive,
});
```

- [ ] **Step 1:** Write the failing tests: opens once within two seconds;
  held until ready, then opened once; ignores passport, buddy card and other
  links; a failing open is logged and the next link still opens. `openLastDive`
  pushes on top of the current page (back returns to it), opens the list with no
  dives, and does nothing new when that dive is already the page in front.
- [ ] **Step 2:** Run both files; expect failures.
- [ ] **Step 3:** Implement, following `BuddyCardLinkDispatcher`. Push, not go,
  so an edit underneath survives. `lib/app.dart` is over the 800-line guide
  already, so it gets only the wiring.
- [ ] **Step 4:** Run both files; expect a pass.
- [ ] **Step 5:** Commit `feat(voice-actions): open the last dive from a link`.

### Task 5: iOS

**Files:** the Swift and `.xcstrings` files above; modify
`ios/Runner.xcodeproj/project.pbxproj` (four files, and the regions); test
`ios/RunnerTests/VoiceActionTests.swift` and
`test/features/voice_actions/native_contract_test.dart`.

**Interfaces, consumes:** Task 3's entry point and channel, Task 4's link.
**Produces:**

```swift
enum VoiceQuestion: String { case lastDive = "last_dive", divesThisYear = "dives_this_year" }
enum VoiceActionError: Error { case noAnswer }
@MainActor final class VoiceActionRunner {
  static let shared: VoiceActionRunner
  func ask(_ question: VoiceQuestion) async throws -> String
}
func voiceAnswerText(from arguments: Any?) -> String?
```

- [ ] **Step 1: settle the first two risks.** Add the "show" intent only, build,
  and run it from Shortcuts with the app closed. The dive must open. If the link
  does not arrive, the intent stores the request and the app asks for it over
  the channel at start; record which one was needed. Add the languages to the
  project and check the app still opens in the language it did before, with the
  phone set to German and to Hungarian.
- [ ] **Step 2:** Write the failing tests. XCTest: `voiceAnswerText` returns the
  text for a good payload, and nil for no text, an empty text and a wrong type.
  Dart contract test: every `VoiceQuestion.wireName`, the channel name, the entry
  point name and `lastDiveLink` appear in the Swift source; every phrase in
  `AppShortcuts.xcstrings` contains `${applicationName}`; every language there has
  every phrase.
- [ ] **Step 3:** Implement. Three intents: `ShowLastDiveIntent` opens the app;
  `LastDiveIntent` and `DivesThisYearIntent` do not, and use
  `authenticationPolicy = .requiresAuthentication`. The runner makes a
  `FlutterEngine` with `allowHeadlessExecution`, passes the wire name as the
  entry point argument, registers plugins, and destroys the engine after the
  answer or after 20 seconds. A second question waits for the first.
  `VoiceActionError` has a localized message: "Submersion didn't answer. Open
  the app and try again."
- [ ] **Step 4:** Phrases, English: "Show my last dive in", "Open my last dive
  in"; "When did I last dive in", "What was my last dive in"; "How many dives
  this year in", "How many dives have I logged this year in", each followed by
  the app name. Translate for Arabic, Chinese, Dutch, French, German, Hebrew,
  Italian, Japanese, Portuguese and Spanish. Siri has no Hungarian, so Hungarian
  gets titles only.
- [ ] **Step 5:** Run the contract test, and the XCTest target as
  `.github/workflows/ios-runner-tests.yml` does; expect a pass.
- [ ] **Step 6:** Commit `feat(voice-actions): Siri and Shortcuts actions on iOS`.

### Task 6: Android

**Files:** the Kotlin and asset files above; create
`res/values/voice_actions.xml` and `res/values-v36/voice_actions.xml`; modify
`AndroidManifest.xml`; test
`android/app/src/test/kotlin/app/submersion/VoiceAnswerTest.kt` and extend
`native_contract_test.dart`.

**Interfaces, consumes:** as Task 5. **Produces:** functions `showLastDive`,
`lastDive`, `divesThisYear`; `internal fun voiceAnswerText(arguments: Any?): String?`.

- [ ] **Step 1:** Write the failing tests. JUnit: `voiceAnswerText` as in Task 5.
  Contract test: the wire names, channel, entry point and link appear in the
  Kotlin source; each function in the XML has both `<function_id>` and `<id>`
  with the same value, both forms of enabled-by-default, and a description; the
  three ids match the ones the service handles; the service is enabled by the
  boolean, which is false in `values` and true in `values-v36`.
- [ ] **Step 2:** Implement. The service refuses with the `locked` sentence while
  `KeyguardManager.isDeviceLocked`, by asking Dart with the argument
  `device_locked`, which answers `locked` before any check. An unknown function
  returns `ERROR_FUNCTION_NOT_FOUND`; no answer in 20 seconds returns
  `ERROR_APP_UNKNOWN_ERROR`; a cancelled request destroys the engine. One
  question at a time. `showLastDive` returns an immutable `PendingIntent` for
  `MainActivity` with the link, in the response extras under
  `PROPERTY_RETURN_VALUE`.
- [ ] **Step 3:** Run the contract test, and
  `./gradlew :app:testDebugUnitTest --tests 'app.submersion.VoiceAnswerTest'`
  with `JAVA_HOME` set to Android Studio's JBR; expect a pass.
- [ ] **Step 4:** Commit `feat(voice-actions): app functions on Android 16`.

### Task 7: Prove it, and the user guide

- [ ] **Step 1:** On an iOS simulator through Shortcuts and a temporary Android 16
  emulator through `adb shell cmd app_function`, run all three actions: app
  closed; app open; twice in a row; App Lock on; an encrypted database; no dives;
  the phone set to German. Write each result down, including any that could not
  be run.
- [ ] **Step 2:** Save screenshots of the Shortcuts actions and an answer for the PR.
- [ ] **Step 3:** Write `docs/user/voice-assistants.md` and add it to
  `docs/user/_sidebar.md` after Agent Access: the phrases, what App Lock and a
  chosen folder do, iOS 16 and Android 16, and that Gemini can call apps only in
  Google's developer preview.
- [ ] **Step 4:** `dart format .`, `flutter analyze`, the test files above, and
  `python3.14 scripts/checks/check_docs_links.py`.
- [ ] **Step 5:** Commit `docs(voice-actions): user guide`.

**Left for the maintainer:** speaking the phrases to Siri on a real iPhone.
