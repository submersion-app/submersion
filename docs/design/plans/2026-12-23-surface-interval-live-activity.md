# Surface Interval and No-Fly Time Outside the App: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show the surface interval and no-fly time in an iOS widget and an opt-in Live Activity, and keep no-fly time right after a flight across time zones.

**Architecture:** Dart computes true instants and decides what the Live Activity should do. One method channel hands a JSON payload to Swift, which writes it to an App Group file for the widget and passes it to ActivityKit. A new widget extension draws both from the same Swift struct.

**Tech Stack:** Flutter, Riverpod, Drift; Swift, WidgetKit, ActivityKit; the `xcodeproj` gem bundled with CocoaPods for the project file.

**Spec:** [docs/design/specs/2026-12-23-surface-interval-live-activity-design.md](../specs/2026-12-23-surface-interval-live-activity-design.md)

## Global Constraints

- App floor stays iOS 15.0. The extension's floor is iOS 16.2. The switch shows on iPhone from iOS 16.2 and on iPad from iPadOS 17.
- Bundle ID `app.submersion.SurfaceWidgets`. App Group `group.app.submersion`. Channel `app.submersion/surface_status`.
- No new packages.
- The Live Activity is off by default. The switch is stored on the device and never synced.
- Never publish from an unknown state: loading, failed, or settings not loaded.
- "No flying restriction" when the window ends. No wording may read as clearance to fly.
- No diver name, site or depth in the payload.
- Every new app string is translated in all 12 ARB files.
- Limits: lookback 48 h, iOS ends an activity at 8 h, open draft is stale at 6 h (`kStaleOpenDraftAfter`), same dive if its end moved by 10 min or less.
- No em-dashes and no tool attribution in code, docs, commits or the PR.
- Run only the test files a task names. Run `dart format .` and `flutter analyze` before each commit.

## Review Focus

1. The diver changes the app language or the 12 h / 24 h setting without touching a dive: the widget follows (Task 5).
2. The last diver profile is deleted: the widget clears instead of showing old numbers for 48 h (Task 5).
3. A dive's site gets its coordinates after the dive was logged: no-fly time is worked out again (Task 1).
4. Several dives land at once from a download: one activity starts, not several (Task 5).
5. The phone clock is moved back, so a dive end or deadline is on the wrong side of now: the Swift views must not build a backwards range, which crashes (Task 7).

## Files

| File | Responsibility |
| --- | --- |
| `lib/features/safety/domain/services/no_fly_service.dart` | `NoFlyDiveInput` gains a position and an in-water time |
| `lib/features/safety/domain/services/no_fly_instants.dart` | Stored digits to true instants |
| `lib/features/safety/domain/entities/surface_status.dart` | What is true now, and its phase |
| `lib/features/safety/domain/services/live_activity_decision.dart` | The rules table as a pure function |
| `lib/features/safety/data/services/surface_status_bridge.dart` | The method channel |
| `lib/features/safety/data/services/live_activity_store.dart` | The switch and the remembered activity, in SharedPreferences |
| `lib/features/safety/presentation/surface_status_payload.dart` | Status plus labels to JSON |
| `lib/features/safety/presentation/surface_status_coordinator.dart` | Listens, publishes, starts, updates, ends |
| `lib/features/safety/presentation/providers/surface_status_providers.dart` | Providers for the above |
| `lib/features/safety/presentation/services/no_fly_link_dispatcher.dart` | Opens the no-fly page from a widget tap |
| `lib/features/settings/presentation/widgets/live_activity_switch_tile.dart` | The switch |
| `ios/Shared/SurfacePayload.swift`, `ios/Shared/SurfaceActivityAttributes.swift` | Compiled into Runner and the extension |
| `ios/Runner/SurfaceStatusHandler.swift` | Channel, App Group file, ActivityKit |
| `ios/SurfaceWidgets/*` | The extension: bundle, widget, Live Activity, views, plist, entitlements, xcconfig, String Catalog |

---

### Task 1: No-fly time read in the dive's own time zone

**Files:**
- Create: `lib/features/safety/domain/services/no_fly_instants.dart`
- Modify: `lib/features/safety/domain/services/no_fly_service.dart` (`NoFlyDiveInput`), `lib/features/dive_log/data/repositories/dive_repository_impl.dart` (`getNoFlyDiveInputs`), `lib/features/safety/presentation/providers/no_fly_providers.dart`, `lib/features/safety/presentation/providers/flight_window_providers.dart`
- Test: `test/features/safety/domain/services/no_fly_instants_test.dart`, `test/features/dive_log/data/repositories/no_fly_dive_inputs_test.dart`, `test/features/safety/presentation/providers/no_fly_providers_test.dart`

**Interfaces:**
- Produces, on `NoFlyDiveInput`, all optional: `final double? latitude; final double? longitude; final DateTime? inWaterSince;` (`inWaterSince` is the wall-clock entry of a draft with no exit, else null)
- Produces: `DateTime noFlyEndInstant(NoFlyDiveInput dive, {required DateTime now})`
- Produces: `Future<List<NoFlyDiveInput>> recentNoFlyDives(DiveRepository repository, {required String diverId, required DateTime now})`, whose `endTime` values are true UTC instants

- [ ] **Step 1: Write the failing instant tests**

```dart
// 14:20 in Cancun (UTC-5) is 19:20 UTC, whatever zone the phone is in.
test('reads the end in the zone of the dive position', () {
  final dive = NoFlyDiveInput(endTime: DateTime.utc(2026, 12, 23, 14, 20),
      hadDecoObligation: true, latitude: 21.16, longitude: -86.85);
  expect(noFlyEndInstant(dive, now: now), DateTime.utc(2026, 12, 23, 19, 20));
});
test('falls back to the phone zone without a position', () {
  expect(noFlyEndInstant(noPosition, now: now),
      fromWallClockUtc(noPosition.endTime).toUtc());
});
test('a dive still in the water ends at now, wherever it is', () {
  expect(noFlyEndInstant(openDraftInCancun, now: now), now);
});
test('reads a dive across the date line', () {
  // Fiji, UTC+12: 08:00 on the 24th is 20:00 UTC on the 23rd.
  expect(noFlyEndInstant(fijiDive, now: now), DateTime.utc(2026, 12, 23, 20));
});
```

- [ ] **Step 2: Run** `flutter test test/features/safety/domain/services/no_fly_instants_test.dart`. Expected: FAIL, `noFlyEndInstant` not defined.
- [ ] **Step 3: Implement `noFlyEndInstant`** with `SiteTimeZone.instantFromWallClock` when both coordinates are set.
- [ ] **Step 4: Write the failing query tests:** the entry position wins over the site's (`entryLatitude`/`entryLongitude` against the joined `dive_sites` row); the site's is used when the dive has none; half a position counts as none; an open draft reports `inWaterSince` as its entry time; a surfaced draft reports null.
- [ ] **Step 5: Extend the query** with a `LEFT JOIN dive_sites` and `CASE WHEN d.is_draft = 1 AND d.exit_time IS NULL THEN COALESCE(d.entry_time, d.dive_date_time) END`. Add `_db.diveSites` to `readsFrom`.
- [ ] **Step 6: Write the failing provider tests:** a dive with a Tokyo position keeps the same `until` when read with the phone in another zone (compare against the literal UTC instant, so the test means the same at any `TZ`); a dive whose digits are 26 h behind the phone's still counts; editing the dive's site makes the provider emit again.
- [ ] **Step 7: Implement.** Move the query call and conversion out of `activeNoFlyStatus` into `recentNoFlyDives`; pad the cut-off by `Duration(days: 2)` in place of one; have `noFlyStatusProvider` and `tripFlightWindowProvider` also invalidate on `watchSitesChanges()`.
- [ ] **Step 8: Run** the three test files plus `test/features/safety/presentation/providers/flight_window_providers_test.dart` and `test/features/dive_log/data/repositories/dive_drafts_queries_test.dart`, then all of them again with `TZ=Australia/Sydney` and `TZ=America/Los_Angeles`. Expected: PASS each time.
- [ ] **Step 9: Commit** `fix(safety): read no-fly dive times in the dive's own time zone`

### Task 2: Surface status

**Files:**
- Create: `lib/features/safety/domain/entities/surface_status.dart`, `lib/features/safety/presentation/providers/surface_status_providers.dart`
- Test: `test/features/safety/domain/entities/surface_status_test.dart`, `test/features/safety/presentation/providers/surface_status_providers_test.dart`

**Interfaces:**
- Consumes: `recentNoFlyDives` (Task 1), `NoFlyService.evaluate`, `awaitCurrentDiverSettings`
- Produces: `enum SurfacePhase { noFly, clear, inWater, none }`
- Produces: `class SurfaceStatus { final DateTime? lastDiveEnd; final NoFlyStatus? noFly; final DateTime? inWaterSince; SurfacePhase phaseAt(DateTime now); static const empty; }`, with value equality and `copyWith`. All instants are true UTC.
- Produces: `final surfaceStatusProvider = FutureProvider<SurfaceStatus?>`. **Null means unknown, so publish nothing.**

- [ ] **Step 1: Write the failing phase tests:** in the water wins over everything; `noFly` until the deadline and `clear` exactly at it; `none` at exactly 48 h after the last dive and `clear` one second before; `SurfaceStatus.empty` is `none`.
- [ ] **Step 2: Write the failing provider tests:**
  - `lastDiveEnd` is the latest finished dive, and an open draft does not become it.
  - After the window closes, `noFly` is null and `lastDiveEnd` stays.
  - For the same dives, `noFly.until` equals `noFlyStatusProvider`'s `until`.
  - No active diver while diver profiles exist gives null. No diver profiles at all gives `SurfaceStatus.empty`.
  - Settings that fail to load give null.
  - A dive end later than now is ignored.
- [ ] **Step 3: Run both.** Expected: FAIL, not defined.
- [ ] **Step 4: Implement.** Refresh on the same triggers as `noFlyStatusProvider`, including its timer just past the deadline.
- [ ] **Step 5: Run both.** Expected: PASS. **Commit** `feat(safety): surface interval and no-fly status in one place`

### Task 3: The payload and its strings

**Files:**
- Create: `lib/features/safety/presentation/surface_status_payload.dart`
- Modify: all 12 `lib/l10n/arb/app_*.arb`, beside the `safetyHub_noFly_*` group; regenerate with `flutter gen-l10n`
- Test: `test/features/safety/presentation/surface_status_payload_test.dart`

**Interfaces:**
- Consumes: `SurfaceStatus` (Task 2)
- Produces: `String surfaceStatusPayload(SurfaceStatus status, {required AppLocalizations l10n, required String language, required bool use24Hour})`, JSON with a fixed key order

New strings (English):

| Key | Text |
| --- | --- |
| `surfaceStatus_noFly` | No-fly |
| `surfaceStatus_surfaceIntervalShort` | SI |
| `surfaceStatus_since` | Since {time} |
| `surfaceStatus_guideline_single` | {hours} h guideline, single dive |
| `surfaceStatus_guideline_repetitive` | {hours} h guideline, repetitive dives |
| `surfaceStatus_guideline_deco` | {hours} h guideline, decompression dive |
| `surfaceStatus_noRecentDives` | No recent dives |
| `surfaceStatus_inWater` | Dive in progress |
| `surfaceStatus_didYouSurface` | Did you surface? Open Submersion |
| `surfaceStatus_switch_title` | Live Activity after a dive |
| `surfaceStatus_switch_subtitle` | Surface interval and no-fly time on the Lock Screen, in the Dynamic Island and on Apple Watch |
| `surfaceStatus_switch_offInSettings` | Live Activities are off for Submersion in iOS Settings |

Reused: `plannerSeries_surfaceInterval`, `safetyHub_noFly_until`, `safetyHub_noFly_clear_title`.

- [ ] **Step 1: Write the failing test**, decoding the JSON and expecting exactly:

```json
{"version": 1, "lastDiveEnd": 1798053600000, "noFlyUntil": 1798140000000,
 "inWaterSince": null, "use24Hour": true, "language": "en", "rightToLeft": false,
 "labels": {"surfaceInterval": "Surface interval", "surfaceIntervalShort": "SI",
  "noFly": "No-fly", "since": "Since {time}", "until": "Until {time}",
  "guideline": "24 h guideline, decompression dive", "clear": "No flying restriction",
  "noRecentDives": "No recent dives", "inWater": "Dive in progress",
  "didYouSurface": "Did you surface? Open Submersion"}}
```

  Also: `rightToLeft` is true for `ar` and `he`; `{time}` survives in all 12 languages; every payload is under 4,096 UTF-8 bytes; `guideline` is null with no restriction.
- [ ] **Step 2: Run.** Expected: FAIL. **Step 3:** add and translate the strings, regenerate, implement.
- [ ] **Step 4: Run** the test and the ARB guard files in `test/l10n/` by path. Expected: PASS. **Commit** `feat(safety): widget payload and its strings`

### Task 4: The Live Activity rules

**Files:**
- Create: `lib/features/safety/domain/services/live_activity_decision.dart`, `lib/features/safety/data/services/live_activity_store.dart`
- Test: `test/features/safety/domain/services/live_activity_decision_test.dart`, `test/features/safety/data/services/live_activity_store_test.dart`

**Interfaces:**
- Consumes: `SurfaceStatus` (Task 2)
- Produces:

```dart
enum LiveActivityPresence { none, active, ended }
enum LiveActivityAction { nothing, start, update, end }
class LiveActivityMemory { final DateTime? startedAt; final DateTime? shownDiveEnd; final DateTime? dismissedDiveEnd; }
typedef LiveActivityDecision = ({LiveActivityAction action, LiveActivityMemory memory});
LiveActivityDecision decideLiveActivity({required bool enabled, required SurfaceStatus status,
    required LiveActivityPresence presence, required LiveActivityMemory memory, required DateTime now});
```

- Produces: `LiveActivityStore(SharedPreferences)` with `bool enabled`, `Future<void> setEnabled(bool)`, `LiveActivityMemory memory`, `Future<void> saveMemory(LiveActivityMemory)`

- [ ] **Step 1: Write one failing test per row:**

| Given | Expect |
| --- | --- |
| Off, nothing showing / active | `nothing` / `end` |
| On, window open, nothing showing, no memory | `start`; memory holds now and the dive end |
| On, active, window open | `update`; `startedAt` unchanged |
| On, started 3 h ago, `none` | `nothing`; the dive is remembered as dismissed |
| The same, last dive end 9 min later | `nothing` |
| The same, last dive end 11 min later | `start` |
| On, started 9 h ago, `none` or `ended`, window open | `start` |
| Phase `inWater`, `clear` or `none`, active | `end`; not remembered as dismissed |
| Phase `clear`, `ended` | `end` |

- [ ] **Step 2: Write the failing store tests:** off by default; memory round-trips as true UTC; turning the switch on clears the dismissal; turning it off keeps it.
- [ ] **Step 3: Run both.** Expected: FAIL. **Step 4: Implement. Step 5: Run both.** Expected: PASS.
- [ ] **Step 6: Commit** `feat(safety): decide when the Live Activity starts, updates and ends`

### Task 5: Bridge, coordinator and app wiring

**Files:**
- Create: `lib/features/safety/data/services/surface_status_bridge.dart`, `lib/features/safety/presentation/surface_status_coordinator.dart`
- Modify: `lib/features/safety/presentation/providers/surface_status_providers.dart`, `lib/app.dart` (start after the first frame, check on resume, dispose)
- Test: `test/features/safety/data/services/surface_status_bridge_test.dart`, `test/features/safety/presentation/surface_status_coordinator_test.dart`

**Interfaces:**
- Consumes: Tasks 2 to 4
- Produces:

```dart
enum LiveActivitySupport { unsupported, offInSettings, on }
abstract interface class SurfaceStatusBridge {
  Future<void> publish(String payload);
  Future<LiveActivitySupport> support();
  Future<LiveActivityPresence> presence();
  Future<bool> start(String payload, {DateTime? staleAt});
  Future<void> update(String payload, {DateTime? staleAt});
  Future<void> end();
}
```

  Channel methods have the same names; arguments are `payload` and `staleAtMs`; replies are the enum names. `MethodChannelSurfaceStatusBridge` does nothing off iOS.
- Produces: `SurfaceStatusCoordinator` with `void start()`, `Future<void> check()`, `void dispose()`; `surfaceStatusBridgeProvider`, `liveActivityEnabledProvider` (a `StateNotifierProvider<..., bool>`), `liveActivitySupportProvider`

- [ ] **Step 1: Write the failing bridge tests:** arguments for each call; a `MissingPluginException` or `PlatformException` is logged and gives `unsupported`, `none` or `false`; no channel call off iOS.
- [ ] **Step 2: Write the failing coordinator tests** with a fake bridge:
  - A null, loading or failed status publishes nothing.
  - `SurfaceStatus.empty` is published, so deleting the last profile clears the widget.
  - A changed language or clock setting publishes again. An unchanged payload is not published twice.
  - Ten status changes in one burst start one activity: checks run one at a time, and the latest status wins.
  - A `start` that returns false leaves the memory unchanged, and the next `check()` tries again.
  - Turning the switch on starts at once; turning it off ends at once.
  - `staleAt` equals the no-fly deadline.
- [ ] **Step 3: Run both.** Expected: FAIL. **Step 4: Implement.** `check()` invalidates `surfaceStatusProvider`, so a resume also picks up a new time zone. Start and update only while the app is resumed. The app root passes the resolved `Locale`, so the widget's language follows the same rule as `MaterialApp`.
- [ ] **Step 5: Run both, and the test files that pump `SubmersionApp`** (find them with `grep -rl "SubmersionApp(" test`). Expected: PASS.
- [ ] **Step 6: Commit** `feat(safety): publish surface status to iOS`

### Task 6: The switch and the tap

**Files:**
- Create: `lib/features/settings/presentation/widgets/live_activity_switch_tile.dart`, `lib/features/safety/presentation/services/no_fly_link_dispatcher.dart`
- Modify: `lib/features/settings/presentation/pages/safety_review_settings_page.dart` (under the no-fly preset's subtitle), `lib/app.dart`
- Test: `test/features/settings/presentation/widgets/live_activity_switch_tile_test.dart`, `test/features/safety/presentation/services/no_fly_link_dispatcher_test.dart`

**Interfaces:**
- Consumes: `liveActivityEnabledProvider`, `liveActivitySupportProvider` (Task 5)
- Produces: `const kNoFlyLink = 'submersion://no-fly'`; `NoFlyLinkDispatcher({required IncomingLinkSource source, required void Function() open})` with `start()`, `setReady(bool)`, `dispose()`, like `BuddyCardLinkDispatcher`

- [ ] **Step 1: Write the failing tile tests:** absent when support is `unsupported`; the off-in-Settings text when `offInSettings`, with the switch still usable; a tap saves the setting.
- [ ] **Step 2: Write the failing link tests:** `kNoFlyLink` opens once; other links are ignored; a link before ready waits; `TagLinkCodec.isTagLink(kNoFlyLink)` and `BuddyCardCodec.isCardLink(kNoFlyLink)` are both false.
- [ ] **Step 3: Run.** Expected: FAIL. **Step 4: Implement**, going to the `noFly` route by name. **Step 5: Run** both and `safety_review_settings_page_test.dart`. Expected: PASS.
- [ ] **Step 6: Commit** `feat(settings): switch for the Live Activity after a dive`

### Task 7: The extension target and the Swift side of the bridge

**Files:**
- Create: `ios/Shared/SurfacePayload.swift`, `ios/Shared/SurfaceActivityAttributes.swift`, `ios/Runner/SurfaceStatusHandler.swift`, `ios/SurfaceWidgets/{Info.plist,SurfaceWidgets.entitlements,SurfaceWidgets.xcconfig,SurfaceWidgetsBundle.swift,SurfaceStatusWidget.swift,Localizable.xcstrings}`, `ios/RunnerTests/SurfacePayloadTests.swift`
- Modify: `ios/Runner.xcodeproj/project.pbxproj`, `ios/Runner/Runner.entitlements`, `ios/Runner/Info.plist` (`NSSupportsLiveActivities`), `ios/Runner/AppDelegate.swift`
- Test: `test/platform/ios_surface_widgets_config_test.dart`

**Interfaces:**
- Consumes: the JSON of Task 3, the channel of Task 5
- Produces, in Swift: `struct SurfacePayload: Codable, Hashable` with `func phase(at: Date) -> SurfacePhase`, `func timelineDates(from: Date) -> [Date]`, `func countdownRange(at: Date) -> ClosedRange<Date>?`, `static func load() -> SurfacePayload?`, `func save() throws`; `enum SurfacePhase { noFly, clear, inWater, didYouSurface, none }`; `struct SurfaceActivityAttributes: ActivityAttributes` whose `ContentState` is `SurfacePayload`

- [ ] **Step 1: Write the failing config test**, reading the files as text: `Embed Foundation Extensions` comes before `Thin Binary` in Runner's build phases; both entitlements hold `group.app.submersion`; the extension's floor is 16.2 and Runner's is 15.0; the bundle ID is `app.submersion.SurfaceWidgets`; the extension's version and build number come from `FLUTTER_BUILD_NAME` and `FLUTTER_BUILD_NUMBER`; the String Catalog has all 12 languages.
- [ ] **Step 2: Add the target** with a one-off script on CocoaPods' `xcodeproj` gem, kept in the scratchpad and not committed. `SurfaceWidgets.xcconfig` includes `../Flutter/Generated.xcconfig` only, never the Pods settings, which would link Flutter's plugins into the extension.
- [ ] **Step 3: Write the failing Swift tests:** the exact JSON of Task 3 decodes; phases match Task 2's at the deadline and at 48 h; an open draft turns to `didYouSurface` at 6 h; `timelineDates` gives now, the deadline and 48 h, dropping past ones; `countdownRange` is nil when the deadline is not after `at`; unknown JSON keys are ignored.
- [ ] **Step 4: Implement.** Write the App Group file atomically with protection `completeUntilFirstUserAuthentication`, so the widget can read it on a locked phone. The handler guards ActivityKit with `@available(iOS 16.2, *)`, ends every existing activity before it starts one, and reports `unsupported` on an iPad below iPadOS 17.
- [ ] **Step 5: Run** the config test, then `RunnerTests` on an iOS 27 simulator with the commands in `.github/workflows/ios-runner-tests.yml`. Expected: PASS, with more than 3 tests run.
- [ ] **Step 6: Run** `flutter build ios --release --no-codesign`, as CI does. Expected: success, and `build/ios/iphoneos/Runner.app/PlugIns/SurfaceWidgets.appex` exists.
- [ ] **Step 7: Commit** `feat(ios): widget extension and surface status bridge`

### Task 8: The widget and the Live Activity views

**Files:**
- Create: `ios/SurfaceWidgets/SurfaceViews.swift`, `ios/SurfaceWidgets/SurfaceLiveActivity.swift`
- Modify: `ios/SurfaceWidgets/SurfaceStatusWidget.swift`, `ios/SurfaceWidgets/SurfaceWidgetsBundle.swift`

**Interfaces:**
- Consumes: `SurfacePayload`, `SurfaceActivityAttributes` (Task 7), `kNoFlyLink` (Task 6)

- [ ] **Step 1: Build the views** to the spec's tables: small, medium, rectangular, circular and inline widgets; the Lock Screen, compact, minimal and expanded Live Activity; `.small` through `supplementalActivityFamilies` on iOS 18. Both numbers have the same font size and weight. Surface interval uses `#3CC7E6` and no-fly `#EFB04A`, each with its icon, so colour is never the only cue.
- [ ] **Step 2: Tick with system timer text only.** Hide the seconds on iOS 18 and later. A stale activity shows `clear`. Locale and layout direction come from the payload. Every view opens `kNoFlyLink`.
- [ ] **Step 3: Add accessibility labels** that read the full label with its number, not "SI".
- [ ] **Step 4: Check in the simulator:** each size, light, dark and tinted; German and Arabic; 12 h and 24 h; largest text size; all five phases; strict deco (48 h) and a surface interval of more than 24 h.
- [ ] **Step 5: Check the whole path in the simulator:** save a dive that ended an hour ago with the switch on, and see the activity start; edit its end and see it change; swipe it away, reopen the app and see it stay away; tap the widget and land on the no-fly page.
- [ ] **Step 6: Commit** `feat(ios): surface interval and no-fly widget and Live Activity`

### Task 9: Documentation

**Files:** Modify `docs/user/safety.md`, `docs/user/settings.md`

- [ ] **Step 1:** Document the widget, the switch, the 8 h limit and the time-zone behaviour, including that a dive with no position still follows the phone's zone.
- [ ] **Step 2: Run** `python3.14 scripts/checks/check_docs_links.py`. Expected: every line `ok`. **Commit** `docs(safety): widget and Live Activity`

## Before the merge

- The maintainer adds the bundle ID and App Group in the Developer portal and assigns the group to both app IDs.
- Not testable here: the watch Smart Stack, the 8-hour cut-off, and a signed build. The PR says so.
