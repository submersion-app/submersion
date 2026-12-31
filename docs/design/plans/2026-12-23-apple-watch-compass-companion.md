# Apple Watch Compass Companion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship a native Apple Watch app that shows surface interval and no-fly time, marks "Entered water" and "Surfaced" with the watch's GPS, and gives a compass with a set bearing and surface targets; plus a "bearing to shore" value on dive sites.

**Architecture:** Three parts. (A) A nullable `dive_sites.shore_bearing_deg` column carried through every surface a plain site value travels. (B) A Dart feature `lib/features/watch_companion/` that builds the watch's state and site list, applies watch marks to drafts, and talks to a thin Swift handler over one method channel; the handler sits on a process-wide `WCSession` owner with an on-disk inbox. (C) A SwiftUI watch target `SubmersionWatch` embedded in the iOS app, with its logic in Foundation-only files that also build as a Swift package for `swift test`.

**Tech Stack:** Flutter (Dart, Drift, Riverpod), Swift 5 and SwiftUI on watchOS 10 or later, WatchConnectivity, Core Location, Core Motion, HealthKit workout sessions, XCTest through SwiftPM.

**Spec:** `docs/design/specs/2026-12-23-apple-watch-compass-companion-design.md`. Read it first; section numbers below (2a to 2f, 3, 4) are its.

## Global Constraints

- Closes #637 and #5686. Release v1.8.9.
- No em dashes, and no en dashes or spaced hyphens as punctuation, in any file, string, comment or commit. No mention of any AI tool anywhere.
- Schema v470 (main is v462; open pull requests claim v463 to v469). Renumber if main moves first. (It did, three times: the column shipped as v800.) Nothing new in `lib/core/database/database.dart` beyond the version and the version list.
- The column is nullable with no backfill; the compatibility floor does not move.
- All bearings shown or stored are magnetic. Stored 0 to 359; input 0 to 360, stored modulo 360.
- Everything shown follows the bound diver's distance unit and time format, on the phone and the watch.
- Stored dive times are wall clock digits flagged UTC. Phone to watch: `fromWallClockUtc(stored).toUtc()`. Watch to phone: `asWallClockUtc(DateTime.fromMillisecondsSinceEpoch(ms))` on a local time. Convert before adding any duration.
- New user-visible strings go in all twelve ARB files (ar de en es fr he hu it ja nl pt zh) and, for the watch, in all twelve locales of its string catalog.
- Use `HostPlatform`, never `Platform`. Build paths with `p.join`. A test that replaces process-wide state restores it in `addTearDown`.
- Files stay under 800 lines, typically 200 to 400. Colours, type, spacing and radii come from `docs/developer/ui-conventions.md`, never literals.
- Run only the test files written or changed, by path. `dart format .` and `flutter analyze` before each commit. Never run a folder or the suite.
- Never install a build from this branch on a physical device. Simulators only.
- The watch app uses no CocoaPods and no Flutter plugins. iOS only; nothing changes under `macos/`.
- Underwater mode (dive session, Water Lock, recording) is behind a watch switch that is off by default.
- Each task ends with one commit on this branch, `feat(watch-companion): ...` or `feat(dive-sites): ...`.

## Review Focus

1. A watch mark delivered twice, or after the phone's mark ledger was lost: one draft, never two. Pinned in Task 5.
2. A phone east or west of UTC, and a dive day that crosses a daylight saving change: instants sent to the watch and marks coming back land on the right wall clock time. CI runs under `TZ=Australia/Sydney`. Pinned in Tasks 5 and 6.
3. A diver with 3,000 sites, sites with no position, an empty logbook, names in Arabic or with emoji: the site list builds, stays bounded and decodes on the watch. Pinned in Tasks 6 and 13.
4. Headings at the 359/0 wrap: degrees off course, the return heading, and a typed 360 stored as 0. Pinned in Tasks 3 and 11.
5. The bound diver deleted, or the link switched off, while marks wait: marks are kept and never filed under another diver. Pinned in Task 7.

---

## File Structure

**Part A (bearing to shore)**: existing site files only, following commit fec0088a1c6 (#5099, v388) and the `altitude` field. New: `lib/core/database/migrations/helpers/site_shore_bearing_migrations.dart`, `lib/core/utils/bearing_cardinal.dart` (localised cardinal), and tests.

**Part B (phone)**: `lib/features/watch_companion/`

| File | Responsibility |
| --- | --- |
| `domain/entities/watch_mark.dart` | A mark from the watch: id, action, instant, optional fix, optional `enteredId` |
| `domain/entities/watch_phone_state.dart` | What the phone tells the watch; `toJson` |
| `domain/entities/watch_site_catalog.dart` | Sites and map points for the watch; canonical JSON and hash |
| `data/services/watch_mark_ledger.dart` | Which mark ids were applied and to which dive, in SharedPreferences |
| `data/services/watch_mark_applier.dart` | Spec 2b rules: place a mark on the bound diver's dives |
| `data/services/watch_state_builder.dart` | Builds `WatchPhoneState` for a diver |
| `data/services/watch_site_catalog_builder.dart` | Builds `WatchSiteCatalog` for a diver |
| `data/services/watch_link_service.dart` | Interface and method channel implementation |
| `presentation/providers/watch_link_providers.dart` | Service, status, sync and mark intake providers |
| `presentation/widgets/apple_watch_settings_section.dart` | The settings section |

Native: `ios/Runner/WatchSessionOwner.swift` (one per process, owns `WCSession`), `ios/Runner/WatchInboxStore.swift` (file-backed mark inbox), `ios/Runner/WatchLinkHandler.swift` (channel `app.submersion/watch_link`).

**Part C (watch)**: `ios/SubmersionWatch/`

| Path | Responsibility |
| --- | --- |
| `Info.plist`, `SubmersionWatch.entitlements`, `PrivacyInfo.xcprivacy`, `Assets.xcassets`, `Localizable.xcstrings` | Target resources |
| `Package.swift` | Builds `Core/` and `CoreTests/` for `swift test`; not referenced by Xcode |
| `Core/Bearings.swift`, `HeadingTrust.swift`, `DistanceDisplay.swift` | Compass maths, trust rule, unit display |
| `Core/PhoneState.swift`, `SurfaceStatus.swift`, `NoFlyEstimate.swift` | Decoding the phone's state; what the first screen shows |
| `Core/Mark.swift`, `MarkQueue.swift` | Marks and their durable queue |
| `Core/SiteCatalog.swift`, `Targets.swift` | Site list and nearest targets |
| `Core/Recording.swift`, `RecordingSummary.swift` | Recording file format, writer, summary |
| `App/SubmersionWatchApp.swift`, `AppModel.swift` | Entry point and shared state |
| `App/PhoneLink.swift`, `LocationProvider.swift`, `DiveSession.swift`, `MotionRecorder.swift` | System services |
| `App/Views/*.swift` | Surface, Compass, Targets, TargetDetail, Underwater, RecordingSummary, Settings, Notices |

`Core/` imports Foundation only. `App/` may import anything. Both compile into the one watch target; `Core/` also compiles as module `SubmersionWatchCore` in the package, so every type the tests touch is `public`.

---

**Order of work.** The spec puts an empty watch target that builds green in CI ahead of everything that depends on it, so the tasks run in this order: Task 0, Task 10, Tasks 1 to 9, Tasks 11 to 18. The numbering follows the three parts, not the order.

## Task 0: Before screenshots

- [ ] **Step 1:** With no code changed, run the app on an iPhone simulator with a seeded library (the `run` skill; a fresh simulator container holds no real data). Capture, light mode, phone width: a site's detail page showing its Access card; that card open for editing; Settings showing the Apple Health section. Save in the scratchpad as `01-site-access-before.png`, `02-site-access-edit-before.png`, `03-settings-health-before.png`.
- [ ] **Step 2:** Capture the site detail page at desktop width from a headless widget golden if the simulator cannot show it (`04-site-access-before-desktop.png`).

No commit.

---

## Part A: Bearing to shore (#5686)

### Task 1: Column, entity and repository

**Files:**
- Modify: `lib/core/database/tables/site_tables.dart` (after `exitMethod`), `lib/core/database/database.dart` (version 470 and the version list), `lib/core/database/migrations/ladder/rungs_v454_onward.dart`, `lib/core/database/migrations/app_database_migrations.dart` (`part`), `lib/core/database/migrations/before_open_child_columns.dart`
- Create: `lib/core/database/migrations/helpers/site_shore_bearing_migrations.dart`
- Modify: `lib/features/dive_sites/domain/entities/dive_site.dart`, `lib/features/dive_sites/data/mappers/dive_site_row_mapper.dart`, `lib/features/dive_sites/data/repositories/site_repository_impl.dart` (the four write companions: `createSite`, `_writeSiteUpdate`, `_undoMergeInner`, `_updateSiteRow`)
- Modify: `docs/developer/database.md`, `docs/developer/reference/entities.md`
- Test: `test/core/database/migration_v800_site_shore_bearing_test.dart`, `test/features/dive_sites/data/repositories/site_repository_shore_bearing_test.dart`

**Interfaces:**
- Produces: table column `RealColumn get shoreBearingDeg => real().nullable()();` (SQL `shore_bearing_deg`); `DiveSite.shoreBearingDeg` (`double?`), `copyWith({double? shoreBearingDeg, bool clearShoreBearingDeg = false})`, in `props`; `DiveSite.hasAccessInfo` true when it is set.

- [ ] **Step 1: Write the failing tests.** Migration test, modelled on `test/core/database/migration_v388_site_contact_hours_test.dart`: a v469 database upgraded to v470 has `shore_bearing_deg` on `dive_sites`, existing rows read null, and running the rung twice is harmless. Repository test: create a site with `shoreBearingDeg: 275`, read it back as 275; update to 90; update with `clearShoreBearingDeg: true` reads null; merge undo restores it; `const DiveSite(...shoreBearingDeg: 0).hasAccessInfo` is true (0 is north, a real value).
- [ ] **Step 2:** Run both files; expect failures on the missing column and field.
- [ ] **Step 3:** Add the column with this doc comment: `/// Compass bearing from the water back to shore, magnetic degrees 0-359, as read on a diver's compass (issue #5686). Null when not set.` Add the rung `470: (m) => m._addSiteShoreBearing()` calling `_addColumnIfMissing('dive_sites', 'shore_bearing_deg', 'REAL')` in the new helper part, the beforeOpen backstop line, the entity field, mapper and the four repository companions, each beside `altitude`.
- [ ] **Step 4:** `dart run build_runner build --delete-conflicting-outputs` in the background (never `--build-filter`), then `dart run tool/generate_sql_column_notes.dart`. Run the two tests plus `test/core/database/migration_column_names_test.dart` and `test/features/agent_access/data/resources/schema_resource_test.dart`; expect pass.
- [ ] **Step 5:** Add one line each to the two docs. Commit `feat(dive-sites): store a bearing to shore on a dive site`.

### Task 2: Everywhere a site value travels

**Files (modify, each beside `altitude`):**
- `lib/features/settings/presentation/conflicts/catalogue/site_trip_fields.dart` (`FieldKind.number`, label key `conflict_field_shoreBearing`)
- `lib/core/services/shared_library/site_document.dart` (`fieldNames`), `site_document_bridge.dart` (write and `pick('shoreBearingDeg', dbl)`)
- `lib/core/services/export/uddf/uddf_export_builders.dart` (element `siteshorebearing`), `uddf_import_parsers.dart`, `lib/features/dive_import/data/services/uddf_entity_importer.dart` (both site paths)
- `lib/core/services/export/csv/csv_sites_writer.dart`, `lib/features/universal_import/data/parsers/submersion_sites_csv_parser.dart`, the CSV column codec, golden `test/core/services/export/csv/goldens/sites_metric.csv`
- `lib/features/dive_sites/presentation/pages/site_merge_page{,_fields,_candidates,_save}.dart`
- `lib/features/dive_sites/domain/constants/site_field.dart` (appended last), `site_field_adapter.dart`
- `lib/features/table_editor/domain/entities/site_table_editor_entity.dart`
- `lib/features/agent_access/data/documents/site_documents.dart`, `data/writes/families/site_writes.dart` (key `shore_bearing_deg`, wrapped modulo 360 like `_BearingCodec` in `site_feature_writes.dart`)
- `tool/demo_data/src/seeders/places_seeder.dart` (a bearing on the shore dive sites)

**Tests (extend):** `conflict_field_catalogue_coverage_test.dart`, `site_document_test.dart`, `site_document_bridge_test.dart`, `csv_round_trip_test.dart`, `site_field_classification_test.dart`, `site_writes_test.dart`, `column_round_trip_test.dart`. **Create:** `test/core/services/export/uddf/uddf_site_shore_bearing_round_trip_test.dart`.

- [ ] **Step 1: Write the failing tests.** UDDF: a site with bearing 275 exports and imports as 275; a site with none exports no element and imports null; an imported value of 360 or 725 is stored modulo 360; a non-numeric value imports null and does not fail the file. CSV: the column round-trips, an empty cell is null. Shared library: `fieldNames` contains `shoreBearingDeg` and the bridge round-trips it. Agent write: `shore_bearing_deg: 360` stores 0, `-10` stores 350, a string is refused with the existing error shape. Merge: choosing the other site's bearing saves it.
- [ ] **Step 2:** Run those files; expect the new cases to fail.
- [ ] **Step 3:** Implement each surface beside `altitude`. A new column on a synced table needs no serializer arm.
- [ ] **Step 4:** Run the files above; expect pass. Regenerate the CSV golden only through the test's own update flag.
- [ ] **Step 5:** Commit `feat(dive-sites): carry the bearing to shore through sync, export and merge`.

### Task 3: Editing and showing it

**Files:**
- Create: `lib/core/utils/bearing_cardinal.dart`
- Modify: `lib/features/dive_sites/presentation/editing/site_plain_fields.dart` (field `shore_bearing_deg` in `siteSittingFields`), the Access card editor under `lib/features/dive_sites/presentation/editing/`, `site_edit_cards.dart`, `lib/features/dive_sites/presentation/pages/site_detail_page.dart` (`_buildAccessSection`)
- Modify: all twelve ARB files
- Test: `test/core/utils/bearing_cardinal_test.dart`, `test/features/dive_sites/presentation/editing/site_shore_bearing_field_test.dart`, extend `site_plain_fields_test.dart` and `test/features/dive_sites/data/services/site_edit_save_census_test.dart`

**Interfaces:**
- Produces: `String formatMagneticBearing(double degrees, AppLocalizations l10n)` returning zero-padded degrees and a localised eight-point cardinal, for example `275° W`; `int cardinalIndex(double degrees)` (0 = north, clockwise).
- ARB keys: `bearing_cardinal_n`, `_ne`, `_e`, `_se`, `_s`, `_sw`, `_w`, `_nw`; `diveSites_shoreBearing_label` ("Bearing to shore"), `diveSites_shoreBearing_helper` ("Magnetic, as read on your compass"), `diveSites_shoreBearing_suffix` ("°"), `conflict_field_shoreBearing`.

- [ ] **Step 1: Write the failing tests.**

```dart
test('cardinal wraps at north', () {
  expect(cardinalIndex(0), 0);
  expect(cardinalIndex(359.6), 0);
  expect(cardinalIndex(22.4), 0);
  expect(cardinalIndex(22.5), 1);
  expect(cardinalIndex(275), 6);
  expect(cardinalIndex(-90), 6);
});
```

Widget test: typing `360` saves 0; `275` saves 275 and the detail card reads `275° W`; clearing the field saves null and the row disappears; `361` and `-1` keep the card open with Save blocked; the helper text is shown; with only a bearing set the Access card is visible. Census test: the field id `shore_bearing_deg` maps to the column.
- [ ] **Step 2:** Run; expect failures.
- [ ] **Step 3:** Implement with `RecordNumberRow` (`integer: true`), range on the card's `isValid` (0 to 360), modulo in `write`. Add the strings in English and translate them into the other eleven locales; run `flutter gen-l10n`.
- [ ] **Step 4:** Run the four test files; expect pass.
- [ ] **Step 5:** Commit `feat(dive-sites): edit and show a site's bearing to shore`.

---

## Part B: The phone side of the link

### Task 4: Messages

**Files:** Create the three files under `lib/features/watch_companion/domain/entities/`. Test: `test/features/watch_companion/domain/watch_messages_test.dart`.

**Interfaces (wire format version 1, shared with Tasks 12 and 13):**

```dart
enum WatchMarkAction { entered, surfaced }

class WatchMark {
  final String id;            // uuid from the watch
  final WatchMarkAction action;
  final DateTime at;          // true UTC instant of the tap
  final String? enteredId;    // surfaced only: the mark it belongs to
  final GeoPoint? position;   // watch GPS fix, if any
  final double? accuracyMeters;
  final DateTime? fixAt;      // true UTC instant of the fix
  static WatchMark? fromJson(Map<String, Object?> json); // null when malformed
}

class WatchPhoneState {
  final bool enabled;
  final String diverName;
  final DateTime computedAt;        // true UTC
  final DateTime? inWaterSince;     // true UTC
  final DateTime? lastSurfacedAt;   // true UTC
  final DateTime? noFlyUntil;       // true UTC
  final NoFlyCategory? noFlyCategory;
  final NoFlyPreset noFlyPreset;
  final DistanceUnit distanceUnit;
  final TimeFormat timeFormat;
  final String sitesHash;
  Map<String, Object?> toJson();
}

class WatchSite { final String id, name; final GeoPoint position; final double? shoreBearingDeg; final List<WatchSiteFeature> features; }
class WatchSiteFeature { final String id, name, type; final GeoPoint position; }
class WatchSiteCatalog {
  WatchSiteCatalog(List<WatchSite> sites);   // sorts by id
  final List<WatchSite> sites;
  String get hash;                           // SHA-256 of the canonical JSON of sites
  String toJsonString();
}
```

Mark JSON: `{"v":1,"id","action":"entered"|"surfaced","at":<epoch ms>,"enteredId"?,"lat"?,"lon"?,"accuracyM"?,"fixAt"?,"utcOffsetS"?,"diverId"?}`. State JSON: `{"v":1,"enabled","diverName","diverId"?,"computedAt","inWaterSince"?,"lastSurfacedAt"?,"noFlyUntil"?,"noFlyCategory"?,"noFlyPreset":"standard"|"strict","distanceUnit":"kilometers"|"miles","timeFormat":"h12"|"h24","sitesHash"}` with instants as epoch seconds. Catalog JSON: `{"v":1,"hash","sites":[{"id","name","lat","lon","shoreBearingDeg"?,"features":[{"id","name","type","lat","lon"}]}]}`, sites sorted by id, features sorted by id; `hash` is the SHA-256 of the canonical JSON of `sites`.

- [ ] **Step 1: Write the failing tests:** a mark round-trips from its JSON; a mark with `lat` but no `lon`, an unknown action, a missing id or `v` other than 1 returns null; `toJson` of a state omits null keys and writes instants as whole epoch seconds; two catalogs with the same sites in a different order have the same hash; changing one site's bearing changes it.
- [ ] **Step 2:** Run; expect failures. **Step 3:** Implement. **Step 4:** Run; expect pass.
- [ ] **Step 5:** Commit `feat(watch-companion): messages between the phone and the watch`.

### Task 5: Applying watch marks

**Files:**
- Create: `lib/features/watch_companion/data/services/watch_mark_ledger.dart`, `watch_mark_applier.dart`
- Modify: `lib/features/gps_log/data/services/dive_mark_service.dart` (make the queue public as `Future<T> inTurn<T>(Future<T> Function() work)`); the two fakes in `test/features/gps_log/presentation/dive_mark_action_bridge_test.dart` and `widgets/dive_mark_buttons_test.dart`
- Test: `test/features/watch_companion/data/watch_mark_applier_test.dart`, `watch_mark_ledger_test.dart`

**Interfaces:**

```dart
enum WatchMarkOutcome {
  createdDraft, joinedDraft, filledLoggedDive,   // entered
  closedDraft, filledLoggedExit,                 // surfaced
  duplicate, noTarget,
}

class WatchMarkLedger {
  WatchMarkLedger(SharedPreferences prefs);   // key 'watch_link_mark_ledger', newest 200 kept
  String? diveFor(String markId);
  bool has(String markId);
  Future<void> record(String markId, String? diveId);
}

class WatchMarkApplier {
  WatchMarkApplier({required DiveDraftRepository drafts, required DiveRepository dives,
      required WatchMarkLedger ledger, required DiveMarkService marks});
  Future<WatchMarkOutcome> apply(WatchMark mark, {required String diverId});
}
```

Rules, all inside `marks.inTurn`: the mark's wall clock time is `asWallClockUtc(mark.at.toLocal())`. A ledger hit returns `duplicate`. **Entered:** (1) a dive of `diverId` that is neither a draft nor an undived plan, whose entry-to-exit window widened by `const FillTargetMatcher().draftTolerance` on each side contains the time: `setDiveGps` its entry position (fills only empty), record, `filledLoggedDive`; (2) a draft of `diverId` with entry at or before the time and no exit, or an exit after it: fill its entry position, record, `joinedDraft`; (3) else `drafts.createDraft(diverId:, entryTime:, entryLocation:)`, record, `createdDraft`. **Surfaced:** resolve the dive by `ledger.diveFor(enteredId)`; with no ledger entry fall back to the diver's draft open at that time; none gives `noTarget` (recorded, so it is not retried). A draft with no exit: `closeDraft(id, exitTime:, exitLocation:)`, `closedDraft`. Anything else: `setDiveGps` exit position, `filledLoggedExit`.

- [ ] **Step 1: Write the failing tests** against an in-memory database (the pattern in `test/features/gps_log/data/services/dive_mark_service_test.dart`):

```dart
test('four late marks from two dives make two drafts, beside a newer open one', ...);
// e1 09:00, s1 09:45, e2 11:00, s2 11:40 applied in order while a phone draft
// opened at 14:00 is still open: two closed drafts at those times, phone draft
// untouched and still open.
test('entered twice makes one draft', ...);              // second apply: duplicate
test('entered after the ledger was cleared joins its own draft', ...); // joinedDraft, one draft
test('a logged dive covering the mark gets positions and no draft', ...);
// logged dive 10:00 to 10:50 with no positions; e 10:02 and s 10:49 with fixes:
// entry and exit positions set, times unchanged, draft count 0.
test('a logged dive that already has an entry position keeps it', ...);
test('another diver open draft is not joined or closed', ...);
test('surfaced closes only its own dive', ...);          // other open draft stays open
test('surfaced with an unknown enteredId and nothing open is noTarget', ...);
test('entered within two hours of a plan turns the plan into the draft', ...);
test('a mark without a fix makes a draft with no position', ...);
test('times land on the phone wall clock', ...);
// mark.at = an instant; expect draft.entryTime == asWallClockUtc(instant.toLocal()),
// asserted under the test zone, so it holds in Sydney and in UTC.
```

- [ ] **Step 2:** Run; expect failures. **Step 3:** Implement. **Step 4:** Run both files and the two edited gps_log test files; expect pass.
- [ ] **Step 5:** Commit `feat(watch-companion): turn watch marks into draft dives`.

### Task 6: What the phone tells the watch

**Files:** Create `watch_state_builder.dart`, `watch_site_catalog_builder.dart`. Test: `test/features/watch_companion/data/watch_state_builder_test.dart`, `watch_site_catalog_builder_test.dart`.

**Interfaces:**

```dart
class WatchStateBuilder {
  WatchStateBuilder({required DiveRepository dives, required DiveDraftRepository drafts,
      required DiverSettingsRepository settings, required DiverRepository divers});
  Future<WatchPhoneState> build({required String diverId, required DateTime now, required String sitesHash});
}
class WatchSiteCatalogBuilder {
  WatchSiteCatalogBuilder({required SiteRepository sites, required SiteFeatureRepository features});
  Future<WatchSiteCatalog> build({required String diverId});
}
```

State: an open draft of the diver gives `inWaterSince` and no `lastSurfacedAt`; otherwise `lastSurfacedAt` is `getMostRecentDiveTimes(diverId:, notAfter: NoFlyService.wallClockNowUtc())?.effectiveExitInstant`. No-fly from `activeNoFlyStatus(dives, diverId:, preset:, now:)`. Units, time format and preset from `settings.getSettingsForDiver(diverId) ?? const AppSettings()`, never the active diver's provider. Catalog: `getAllSites(diverId:)` keeping sites with both coordinates, plus `getFeaturesForSites(ids)`.

- [ ] **Step 1: Write the failing tests.** State: an open draft entered at wall clock 10:00 gives `inWaterSince == fromWallClockUtc(entry).toUtc()`; a closed draft gives `noFlyCategory == NoFlyCategory.deco` and `noFlyUntil` 24 hours after its exit instant on the standard preset, 48 on strict; another diver's open draft does not put this diver in the water; the bound diver's miles and 12 hour setting are used when the active diver's are kilometres and 24; no dives at all gives all three instants null. Catalog: a site with no longitude is left out; a site's two features come through with type names; 3,000 seeded sites build in one call and the JSON is under 1 MB; a name in Arabic and one with an emoji survive `jsonDecode(jsonEncode(...))` unchanged; an empty logbook gives an empty list and a stable hash.
- [ ] **Step 2:** Run; expect failures. **Step 3:** Implement. **Step 4:** Run; expect pass.
- [ ] **Step 5:** Commit `feat(watch-companion): build the watch's state and site list`.

### Task 7: The link service, providers and wiring

**Files:**
- Create: `watch_link_service.dart`, `watch_link_providers.dart`, `test/features/watch_companion/fakes/fake_watch_link_service.dart`
- Modify: `lib/core/platform/device_capabilities_model.dart` and `device_capabilities_io.dart` (field `watchCompanion`, true on iOS only, false on web), `lib/features/dive_import/presentation/providers/health_settings_providers.dart` (`watchLinkDiverId`, `enableWatchLink(diverId)`, `disableWatchLink()`, key `SettingsKeys.watchLinkDiver`), `lib/app.dart` (start beside `startDiveMarkActionBridge`, cancel in `dispose`)
- Test: `test/features/watch_companion/data/watch_link_service_test.dart`, `test/features/watch_companion/presentation/watch_link_providers_test.dart`; extend `test/core/platform/device_capabilities_test.dart` and `test/core/router/web_unavailable_routes_test.dart`

**Interfaces:**

```dart
class WatchLinkStatus { final bool supported, paired, appInstalled; }

abstract class WatchLinkService {
  Future<WatchLinkStatus> status();
  Stream<WatchLinkStatus> statusChanges();
  Future<void> pushState(WatchPhoneState state);        // latest wins
  Future<void> sendSites(WatchSiteCatalog catalog);     // queued file transfer
  Future<List<WatchMark>> pendingMarks();               // oldest first
  Future<void> ackMarks(List<String> ids);
  Stream<void> inboxChanges();                          // new marks, or the watch asking for sites
  Future<bool> takeSitesRequest();                      // true once per request
}
```

Channel `app.submersion/watch_link`: methods `status`, `pushState` (JSON string), `sendSites` (JSON string and hash), `pendingMarks` (list of JSON strings), `ackMarks`, `takeSitesRequest`; native calls back `onStatus` and `onInbox`. Queries map `PlatformException` and `MissingPluginException` to an unsupported status or an empty list; they never throw into a provider.

Providers: `watchLinkServiceProvider` (null off iOS); `watchLinkStatusProvider`; `watchLinkSyncProvider`, a `FutureProvider<void>` modelled on `draftReminderSyncProvider`, which after `awaitCurrentDiverSettings` rebuilds and pushes on `watchDivesChanges()`, `watchSitesChanges()`, `watchFeatureChanges()`, a change of `watchLinkDiverId`, the settings tick and `DatabaseService.generationChanges`, sends sites only when the hash differs from the last one sent (kept in SharedPreferences) or the watch asked, and never throws; `startWatchLink(ref)`, which keeps it alive with `ref.listenManual` and runs mark intake: on start and on each `inboxChanges` event, read `pendingMarks`, apply each in order through `WatchMarkApplier`, then `ackMarks` what was applied.

- [ ] **Step 1: Write the failing tests.** Service, with `setMockMethodCallHandler` restored in `addTearDown`: a `MissingPluginException` gives `supported: false`; `pendingMarks` drops a malformed entry and keeps the rest in order; `onInbox` from native emits on `inboxChanges`. Providers, with the fake: a dive write causes one push carrying the bound diver's state; with the link off nothing is pushed and pending marks are neither applied nor acknowledged; with the bound diver deleted the link reads as off and marks stay pending; marks are applied in order and acknowledged only after `apply` returned; an `apply` that throws leaves that mark and the later ones unacknowledged; sites are sent once for an unchanged hash and again after `takeSitesRequest` returns true; the active diver being someone else does not change whose state is pushed.
- [ ] **Step 2:** Run; expect failures. **Step 3:** Implement. **Step 4:** Run the four test files; expect pass.
- [ ] **Step 5:** Commit `feat(watch-companion): keep the watch in step with the logbook`.

### Task 8: Settings section

**Files:** Create `apple_watch_settings_section.dart`; modify the page that hosts `AppleHealthSettingsSection` to place it directly after; all twelve ARB files. Test: `test/features/watch_companion/presentation/apple_watch_settings_section_test.dart`.

ARB keys: `settings_appleWatch_title` ("Apple Watch"), `settings_appleWatch_link_title` ("Use with Apple Watch"), `settings_appleWatch_link_subtitle` ("Surface interval, no-fly time, dive marks and a compass on your watch"), `settings_appleWatch_boundDiver` ("For: {name}"), `settings_appleWatch_notInstalled` ("Open the Watch app on your iPhone and install Submersion"), `settings_appleWatch_lastUpdated` ("Watch updated {time}"), `settings_appleWatch_notADiveComputer` ("A navigation aid, not a dive computer").

- [ ] **Step 1: Write the failing widget tests:** hidden when `watchCompanion` is false; hidden when no watch is paired; the switch off shows no diver line; turning it on binds the current diver and shows `For: <name>`; with the bound diver not the active one, the line still names the bound diver; `appInstalled: false` shows the install hint; the last updated line uses the diver's 12 or 24 hour format; a long diver name does not overflow at phone width.
- [ ] **Step 2:** Run; expect failures. **Step 3:** Implement and translate. **Step 4:** Run; expect pass.
- [ ] **Step 5:** Commit `feat(watch-companion): Apple Watch settings`.

### Task 9: Native handler on the phone

**Files:**
- Create: `ios/Runner/WatchSessionOwner.swift`, `ios/Runner/WatchInboxStore.swift`, `ios/Runner/WatchLinkHandler.swift`, `ios/RunnerTests/WatchInboxStoreTests.swift`
- Modify: `ios/Runner/AppDelegate.swift` (owner created once in `didFinishLaunching`; handler registered in `didInitializeImplicitFlutterEngine` as `registry.registrar(forPlugin: "WatchLinkHandler")`), `ios/Runner.xcodeproj/project.pbxproj` (file entries)

**Interfaces:**

```swift
final class WatchInboxStore {            // JSON file in Application Support
  init(fileURL: URL)
  func append(markJSON: String, id: String)   // ignores an id already present
  func pending() -> [String]                  // oldest first
  func remove(ids: [String])
  var sitesRequested: Bool { get set }        // persisted
}
final class WatchSessionOwner: NSObject, WCSessionDelegate {
  static let shared: WatchSessionOwner
  func activate()                              // no-op when WCSession is unsupported
  var onStatus: (() -> Void)?; var onInbox: (() -> Void)?
  func status() -> [String: Bool]
  func pushState(json: String) throws          // updateApplicationContext(["state": json])
  func sendSites(json: String, hash: String)   // transferFile, metadata ["kind": "sites", "hash": hash]
}
```

Incoming `didReceiveUserInfo` with `kind == "mark"` appends to the store; `kind == "needSites"` sets `sitesRequested`. Both call `onInbox` on the main queue. The handler can be recreated with a fresh engine; the owner and the store cannot.

- [ ] **Step 1: Write the failing XCTest** for the store: two appends list in order; appending the same id twice lists once; `remove` drops only the named ids; a new `WatchInboxStore` on the same file sees what the first one wrote; a corrupt file reads as empty and the next append succeeds.
- [ ] **Step 2:** Implement the three files and the AppDelegate lines.
- [ ] **Step 3:** Run `test/platform/ios_scene_lifecycle_config_test.dart`; expect pass. Build for a simulator in the background: `flutter build ios --simulator --debug --no-codesign -d <an iPhone simulator id>` (the device id is required now that the watch target exists); expect success. Run the store tests with the `xcodebuild test` command from `.github/workflows/ios-runner-tests.yml`; expect pass.
- [ ] **Step 4:** Commit `feat(watch-companion): phone side of the watch session`.

---

## Part C: The watch app

### Task 10: Target, package and CI

**Files:**
- Create: `ios/SubmersionWatch/Info.plist`, `SubmersionWatch.entitlements`, `PrivacyInfo.xcprivacy`, `Assets.xcassets/AppIcon.appiconset` (the 1024 icon from `ios/Runner/Assets.xcassets`), `Flutter-Version.xcconfig` (`#include "../Flutter/Generated.xcconfig"`), `Package.swift`, `App/SubmersionWatchApp.swift` (a placeholder view), `Core/Bearings.swift` (empty enum), `CoreTests/SmokeTests.swift`
- Create: `ios/Runner.xcodeproj/xcshareddata/xcschemes/SubmersionWatch.xcscheme`
- Modify: `ios/Runner.xcodeproj/project.pbxproj`, `.gitignore` (`ios/SubmersionWatch/.build/`), `.github/workflows/native-plugin-tests.yml`, `.github/workflows/ios-runner-tests.yml`, `docs/developer/building.md`
- Test: `test/platform/ios_watch_target_config_test.dart`

Target settings: name and folder `SubmersionWatch`; bundle id `app.submersion.watchkitapp`; `SDKROOT = watchos`, `SUPPORTED_PLATFORMS = "watchos watchsimulator"`, `TARGETED_DEVICE_FAMILY = 4`, `WATCHOS_DEPLOYMENT_TARGET = 10.0`, `SWIFT_VERSION = 5.0`, `DEVELOPMENT_TEAM = 8U3RSKF42Q`, `CODE_SIGN_STYLE = Automatic`, `MARKETING_VERSION = $(FLUTTER_BUILD_NAME)`, `CURRENT_PROJECT_VERSION = $(FLUTTER_BUILD_NUMBER)`, base configuration `Flutter-Version.xcconfig` for Debug, Profile and Release. `Info.plist`: `WKApplication` true, `WKCompanionAppBundleIdentifier` `app.submersion`, display name `Submersion`. Runner gains a target dependency and an "Embed Watch Content" copy phase (`$(CONTENTS_FOLDER_PATH)/Watch`) placed before "Thin Binary". Generate the project edits with the `xcodeproj` gem from the `ios/` bundle, from a script kept in the scratchpad and not committed.

- [ ] **Step 1: Write the failing Dart test:** `ios/SubmersionWatch/Info.plist` names the companion `app.submersion` and sets `WKApplication`; the project has a native target `SubmersionWatch` whose three configurations set `SDKROOT = watchos` and read their version from the two Flutter variables; Runner's build phases list "Embed Watch Content" before "Thin Binary"; every `.swift` file under `ios/SubmersionWatch/App` and `ios/SubmersionWatch/Core` is named in the project file, and no file under `CoreTests` is; no file under `Core` imports anything but `Foundation`.
- [ ] **Step 2:** Run it; expect failure.
- [ ] **Step 3:** Create the target and files. `Package.swift` declares library `SubmersionWatchCore` at `Core` and test target `SubmersionWatchCoreTests` at `CoreTests`, platforms `.macOS(.v13), .watchOS(.v10)`.
- [ ] **Step 4:** Verify, each in the background under `timeout`: `swift test --package-path ios/SubmersionWatch` passes one smoke test; `xcodebuild -workspace ios/Runner.xcworkspace -scheme SubmersionWatch -destination 'generic/platform=watchOS Simulator' build CODE_SIGNING_ALLOWED=NO` succeeds; `flutter build ios --simulator --debug --no-codesign -d <an iPhone simulator id>` succeeds and the app bundle contains `Watch/SubmersionWatch.app`; `flutter build ios --release --no-codesign` succeeds.
- [ ] **Step 5:** CI: in `native-plugin-tests.yml` pick the newest iPhone simulator with the `jq` filter from `ios-runner-tests.yml` and pass it as `-d`; in `ios-runner-tests.yml` add `ios/SubmersionWatch/**` to both path lists and a step `swift test --package-path ios/SubmersionWatch` followed by a check that the output reports more than zero executed tests. Run `test/architecture/ios_build_toolchain_test.dart`; extend it only if it fails.
- [ ] **Step 6:** Add a "Watch app" section to `docs/developer/building.md`. Run the Dart test; expect pass. Commit `feat(watch-companion): an empty watch app that builds with the phone app`.
- [ ] **Step 7:** Push the branch and read CI for the iOS jobs. A failure for a missing watchOS SDK on the runner is fixed here, before anything is built on the target. Then ask the maintainer to start a build-only run of the beta workflow on this branch (spec 4, order of work step 2).

### Task 11: Compass maths

**Files:** `Core/Bearings.swift`, `HeadingTrust.swift`, `DistanceDisplay.swift`; `CoreTests/BearingsTests.swift`, `HeadingTrustTests.swift`, `DistanceDisplayTests.swift`.

**Interfaces:**

```swift
public struct GeoPoint: Codable, Equatable { public let lat: Double; public let lon: Double }
public enum Bearings {
  public static func normalize(_ degrees: Double) -> Double            // [0, 360)
  public static func reciprocal(_ degrees: Double) -> Double
  public static func offCourse(heading: Double, bearing: Double) -> Double  // (-180, 180], positive = right of the bearing
  public static func initialBearing(from: GeoPoint, to: GeoPoint) -> Double // true degrees
  public static func distanceMeters(from: GeoPoint, to: GeoPoint) -> Double // haversine, radius 6371000
  public static func magnetic(fromTrue: Double, declination: Double) -> Double  // true minus declination (east positive)
  public static func cardinalIndex(_ degrees: Double) -> Int           // 0 = N, clockwise, 8 points
}
public struct HeadingReading { public let magnetic: Double; public let accuracyDegrees: Double; public let fieldMicrotesla: Double? }
public enum HeadingTrust { case trusted, unreliable
  public static func assess(_ reading: HeadingReading) -> HeadingTrust }
public enum DistanceUnit: String, Codable { case kilometers, miles }
public struct DistanceText: Equatable { public let value: String; public let unit: Unit; public enum Unit { case m, km, ft, mi } }
public enum DistanceDisplay { public static func text(meters: Double, unit: DistanceUnit) -> DistanceText }
```

Trust rule: unreliable when `accuracyDegrees` is negative or above 20, or when the field is known and outside 20 to 70 microtesla. Distance mirrors `UnitFormatter.formatGeoDistance`: metres below 1000, else kilometres with one decimal below 10 and none above; feet below one mile, else miles likewise.

- [ ] **Step 1: Write the failing tests.**

```swift
func testWrap() {
  XCTAssertEqual(Bearings.normalize(360), 0); XCTAssertEqual(Bearings.normalize(-10), 350)
  XCTAssertEqual(Bearings.reciprocal(240), 60); XCTAssertEqual(Bearings.reciprocal(60), 240)
  XCTAssertEqual(Bearings.offCourse(heading: 5, bearing: 355), 10)
  XCTAssertEqual(Bearings.offCourse(heading: 355, bearing: 5), -10)
  XCTAssertEqual(Bearings.offCourse(heading: 60, bearing: 240), 180)
  XCTAssertEqual(Bearings.magnetic(fromTrue: 5, declination: 12), 353)
  XCTAssertEqual(Bearings.cardinalIndex(359.6), 0); XCTAssertEqual(Bearings.cardinalIndex(275), 6)
}
func testGeometry() {
  let a = GeoPoint(lat: 0, lon: 0)
  XCTAssertEqual(Bearings.initialBearing(from: a, to: GeoPoint(lat: 0, lon: 1)), 90, accuracy: 0.01)
  XCTAssertEqual(Bearings.distanceMeters(from: a, to: GeoPoint(lat: 0, lon: 1)), 111_195, accuracy: 5)
  XCTAssertEqual(Bearings.distanceMeters(from: a, to: a), 0)
}
```

Trust: accuracy -1, 21 and a field of 150 are unreliable; accuracy 10 with a field of 45, or with no field, is trusted. Distance: 180 m in kilometres is `180 m`; 999.6 is `1.0 km`; 12,400 is `12 km`; 180 m in miles is `591 ft`; 1,700 m is `1.1 mi`.
- [ ] **Step 2:** `swift test --package-path ios/SubmersionWatch`; expect failures. **Step 3:** Implement. **Step 4:** Run; expect pass.
- [ ] **Step 5:** Add the new files to the project file. Commit `feat(watch-companion): compass maths for the watch`.

### Task 12: What the first screen shows

**Files:** `Core/PhoneState.swift`, `SurfaceStatus.swift`, `NoFlyEstimate.swift`; `CoreTests/SurfaceStatusTests.swift`, `PhoneStateTests.swift`.

**Interfaces:**

```swift
public struct PhoneState: Codable, Equatable { /* the state JSON of Task 4 */
  public static func decode(_ json: String) -> PhoneState? }      // nil for v != 1 or malformed
public enum NoFlyPreset: String, Codable { case standard, strict }
public enum NoFlyEstimate { public static func draftDeadline(surfacedAt: Date, preset: NoFlyPreset) -> Date } // 24 h, 48 h
public struct NoFlyLine: Equatable { public let until: Date; public let estimated: Bool }
public enum SurfaceStatus: Equatable {
  case notLinked                     // no state yet, or enabled == false
  case inWater(since: Date)
  case surface(since: Date, noFly: NoFlyLine?)   // noFly nil = OK to fly
  case idle                          // nothing in the last 48 hours
  public static func resolve(state: PhoneState?, lastEntered: Mark?, lastSurfaced: Mark?, now: Date) -> SurfaceStatus
}
```

`resolve`: with no state or `enabled == false`, `notLinked`. The watch's own marks win when newer than `state.computedAt`: an entered mark with no later surfaced mark is `inWater`; a surfaced mark gives `surface(since: mark.at, noFly: estimated draft deadline)`. Otherwise the phone's values, `estimated: false`. A deadline at or before `now` is nil. A last surfacing more than 48 hours before `now` with no deadline is `idle`.

- [ ] **Step 1: Write the failing tests:** each branch above, with fixed dates; the phone's state computed after the watch's surfaced mark replaces the estimate; a phone state computed before it does not; a state JSON produced by the Dart `toJson` of Task 4 (pasted as a fixture string) decodes; `v: 2` decodes to nil.
- [ ] **Step 2:** Run; expect failures. **Step 3:** Implement. **Step 4:** Run; expect pass.
- [ ] **Step 5:** Project file entries. Commit `feat(watch-companion): surface interval and no-fly on the watch`.

### Task 13: Marks and targets

**Files:** `Core/Mark.swift`, `MarkQueue.swift`, `SiteCatalog.swift`, `Targets.swift`; `CoreTests/MarkQueueTests.swift`, `TargetsTests.swift`.

**Interfaces:**

```swift
public struct Fix: Codable, Equatable { public let point: GeoPoint; public let accuracyMeters: Double; public let at: Date }
public struct Mark: Codable, Equatable {      // encodes to the mark JSON of Task 4
  public enum Action: String, Codable { case entered, surfaced }
  public let id: String; public let action: Action; public let at: Date
  public let enteredId: String?; public let fix: Fix?
  public func wireJSON() -> String }
public protocol MarkStorage { func load() -> Data?; func save(_ data: Data) }
public final class MarkQueue {
  public init(storage: MarkStorage)
  public func enter(at: Date, fix: Fix?) -> Mark          // new uuid
  public func surface(at: Date, fix: Fix?) -> Mark?       // nil when no dive is open; carries enteredId
  public var openEntered: Mark? { get }                   // entered with no surfaced yet
  public var lastSurfaced: Mark? { get }
  public var unsent: [Mark] { get }                       // oldest first
  public func confirmSent(id: String)
}
public struct SiteCatalog: Codable { public static func decode(_ data: Data) -> SiteCatalog? }
public struct Target: Equatable, Identifiable {
  public enum Kind { case entryPoint, site, feature, shoreBearing }
  public let id: String; public let name: String; public let kind: Kind
  public let point: GeoPoint?; public let magneticBearing: Double?     // shoreBearing has a bearing and no point
}
public enum Targets {
  public static func nearest(catalog: SiteCatalog?, entryPoint: GeoPoint?, from: GeoPoint, limit: Int) -> [Target] }
```

`nearest`: the entry point first when there is one; then sites by distance, each followed by its features and, when it has a bearing, its shore bearing; at most `limit` entries, limit 30 in the app. Sent marks are kept (the last 20) so `openEntered` and `lastSurfaced` survive a relaunch.

- [ ] **Step 1: Write the failing tests.** Queue: enter then surface yields two unsent marks, the second naming the first; `surface` with nothing open returns nil; a second `enter` while one is open returns the open mark and adds nothing; a new queue on the same storage sees the open dive; `confirmSent` removes from `unsent` and keeps `lastSurfaced`; corrupt storage loads as empty. Targets: three sites at 1, 5 and 50 km come back in that order; a catalog of 3,000 sites returns 30; an empty catalog with an entry point returns one target; a catalog JSON fixture produced by Task 4's Dart code, with an Arabic name and an emoji, decodes with the names intact; a site's shore bearing follows that site.
- [ ] **Step 2:** Run; expect failures. **Step 3:** Implement. **Step 4:** Run; expect pass.
- [ ] **Step 5:** Project file entries. Commit `feat(watch-companion): dive marks and targets on the watch`.

### Task 14: Recording format

**Files:** `Core/Recording.swift`, `RecordingSummary.swift`; `CoreTests/RecordingTests.swift`.

**Interfaces:**

```swift
public struct RecordingMeta: Codable, Equatable {
  public var version: Int                 // 1
  public var enteredMarkId: String; public var startedAt: Date; public var utcOffsetSeconds: Int
  public var model: String; public var systemVersion: String
  public var wrist: String; public var crown: String          // "left"/"right"
  public var sampleHz: Int                // 10
  public var endReason: EndReason?        // nil = still running or ended unexpectedly
  public enum EndReason: String, Codable { case surfaced, interrupted, timeLimit }
}
public struct RecordingSample: Equatable {   // 60 bytes, little endian
  public var t: Float                        // seconds since startedAt
  public var qw, qx, qy, qz: Float           // attitude, magnetic north reference
  public var ax, ay, az: Float               // user acceleration, g
  public var mx, my, mz: Float               // calibrated field, microtesla
  public var heading: Float                  // magnetic degrees, -1 when none
  public var headingAccuracy: Float          // degrees, -1 when invalid
  public var flags: UInt32                   // bit 0: field calibrated
}
public protocol RecordingSink { func append(_ data: Data); func flush() }
public final class RecordingWriter { public init(sink: RecordingSink, flushEvery: Int = 20)
  public func write(_ sample: RecordingSample) ; public func finish() }
public struct RecordingSummary: Equatable {
  public let durationSeconds: Double; public let sampleCount: Int
  public let longestGapSeconds: Double; public let trustedHeadingShare: Double
  public static func read(_ data: Data) -> RecordingSummary }
```

One recording is two files in the watch's documents folder: `<enteredMarkId>.meta.json`, written at the start and rewritten at the end, and `<enteredMarkId>.bin`, appended. The writer flushes every 20 samples, so at most two seconds are lost. `read` ignores a trailing partial record.

- [ ] **Step 1: Write the failing tests:** a sample encodes to exactly 60 bytes and decodes equal; 45 samples through a counting sink produce two flushes before `finish` and one after; a summary of 100 samples at 10 Hz with samples 40 to 69 removed reports a longest gap of about 3.1 seconds and a duration of 9.9; data cut mid-record still summarises the whole records; trusted share uses the Task 11 rule and is 0.5 for half and half; empty data gives zeros, not a crash; a meta round-trips through JSON with a nil end reason.
- [ ] **Step 2:** Run; expect failures. **Step 3:** Implement. **Step 4:** Run; expect pass.
- [ ] **Step 5:** Project file entries. Commit `feat(watch-companion): the watch's dive recording format`.

### Task 15: Surface screens and the link

**Files:** `App/AppModel.swift`, `PhoneLink.swift`, `LocationProvider.swift`, `App/Views/SurfaceView.swift`, `CompassView.swift`, `CompassRing.swift`, `TargetsView.swift`, `TargetDetailView.swift`, `NoticesView.swift`, `SettingsView.swift`, `Localizable.xcstrings` (English), `Info.plist` (usage strings).

Behaviour, from spec 2a to 2d:
- `PhoneLink` is the `WCSessionDelegate`: stores the newest application context `state`, saves a received sites file when its metadata `kind` is `sites`, sends each unsent mark with `transferUserInfo(["kind": "mark", "json": ...])` and calls `confirmSent` from `didFinish userInfoTransfer` without an error, and sends `["kind": "needSites"]` when the state's `sitesHash` differs from the stored catalog's.
- `LocationProvider` wraps `CLLocationManager` for when-in-use location and heading; publishes the latest fix, magnetic heading, accuracy, and declination (true minus magnetic heading when both are valid).
- `SurfaceView` renders `SurfaceStatus` (Task 12) with `Text(_, style: .timer)` so it ticks without the app; shows "estimated" beside an estimated no-fly; the one button is Entered water or Surfaced; `notLinked` shows how to turn the link on and leaves the compass reachable.
- Surfaced sends its mark at the tap, with no position, then waits up to 60 seconds for a fix newer than the tap and sends it as a second Surfaced mark for the same entry.
- `CompassView`: heading digits and cardinal, ring, set bearing by Digital Crown (1 degree steps), "Use current heading", clear; with a bearing set, degrees left or right and the return heading, always visible; an unreliable heading is drawn dimmed with a caution line.
- `TargetsView` lists `Targets.nearest`; `TargetDetailView` shows bearing (converted to magnetic) and distance in the diver's unit, and "Hold this bearing". With no fix, the list explains that targets need a position.
- First launch shows the navigation aid notice once.
- `#if DEBUG`: launch argument `-demoState <name>` seeds a state, a catalog and a fix for screenshots.

- [ ] **Step 1:** Implement, keeping each view under 200 lines and all decisions in `Core` (the views call Tasks 11 to 13).
- [ ] **Step 2:** Build the watch scheme for the simulator; expect success. Run the Task 10 Dart test (new files are in the project); expect pass.
- [ ] **Step 3:** In a paired iPhone and watch simulator pair, run both apps: turn the link on in Settings and see the watch leave `notLinked`; tap Entered water and Surfaced on the watch and see one draft on the phone with the simulated location; edit a site's bearing on the phone and see it among the watch's targets. Check the largest and smallest watch sizes, a long site name, and Arabic.
- [ ] **Step 4:** Commit `feat(watch-companion): surface interval, marks and compass on the watch`.

### Task 16: Underwater mode

**Files:** `App/DiveSession.swift`, `MotionRecorder.swift`, `App/Views/UnderwaterView.swift`, `RecordingSummaryView.swift`; modify `SettingsView.swift`, `AppModel.swift`, `Info.plist` (`WKBackgroundModes`: `workout-processing`; motion and Health usage strings), `SubmersionWatch.entitlements` (HealthKit), `Localizable.xcstrings`.

Behaviour, from spec 2e and 2f, all only when the "Underwater mode (experimental)" switch in `SettingsView` is on (stored in `UserDefaults`, default off):
- Entered water starts an `HKWorkoutSession` with activity type `.underwaterDiving`, never saves a workout, calls `WKInterfaceDevice.current().enableWaterLock()` when the session is running and the app is active, and starts `MotionRecorder`.
- `MotionRecorder` runs `CMMotionManager` device motion at 10 Hz in the `.xMagneticNorthZVertical` frame into a `RecordingWriter` whose sink is a `FileHandle`; writes the meta file first.
- `UnderwaterView` shows heading, degrees off the set bearing, the return heading and time in the water at once, and takes no input.
- Surfaced ends the session and the recording (`endReason: .surfaced`) and shows `RecordingSummaryView`.
- Six hours after Entered water with no Surfaced: end the session and the recording (`.timeLimit`); the dive stays open.
- A session ended by the system for another app's workout: finish the recording (`.interrupted`), keep the open dive and the Surfaced button, and do not start another session for this dive.
- On a watch whose `waterResistanceRating` is not `.wr100`, the first Entered water shows the one-time shallow water notice (shown with the switch on or off).
- The settings screen lists how many recordings are stored and their total size.

- [ ] **Step 1:** Implement. Authorisation is asked for only when the switch is turned on.
- [ ] **Step 2:** Build the watch scheme; expect success. In the watch simulator with the switch on: Entered water shows the underwater screen; Surfaced shows a summary with a duration close to the wall time and a non-zero sample count; with the switch off no session starts and no file is written. Run the Task 10 Dart test; expect pass.
- [ ] **Step 3:** Commit `feat(watch-companion): experimental underwater mode with motion recording`.

### Task 17: Twelve languages on the watch

**Files:** `ios/SubmersionWatch/Localizable.xcstrings`, `InfoPlist.xcstrings` (the three usage strings and the display name); project `knownRegions`; `test/platform/ios_watch_strings_test.dart`.

- [ ] **Step 1: Write the failing Dart test:** every key in both catalogs has a translated value for each of ar, de, en, es, fr, he, hu, it, ja, nl, pt and zh (the catalog spells Chinese `zh-Hans`); no value contains an em dash; every format placeholder in the English value appears in each translation.
- [ ] **Step 2:** Run; expect failure. **Step 3:** Translate, reusing the ARB wording for strings the phone already has (Entered water, Surfaced, no-fly, the guideline line). **Step 4:** Run; expect pass. Build the watch scheme and check Arabic and German in the simulator for clipping.
- [ ] **Step 5:** Commit `feat(watch-companion): translate the watch app`.

### Task 18: After screenshots and final checks

- [ ] **Step 1:** `dart format .`, `flutter analyze` on the whole repo, every Dart test file written or changed in this plan by path, `swift test --package-path ios/SubmersionWatch`, and the RunnerTests command.
- [ ] **Step 2:** Capture the after shots of the three phone screens of Task 0, plus the new Apple Watch settings section, and the watch screens from the simulator with `-demoState`: surface interval with no-fly, in the water, not linked, compass with a set bearing, compass unreliable, targets, target detail, underwater, recording summary, settings. Light and dark for the phone screens that gain colour; the smallest and largest watch.
- [ ] **Step 3:** Shrink with `pngquant`, add to the project's current screenshot gist (list gists again first), and keep the raw URLs for the pull request.
- [ ] **Step 4:** User docs: add an Apple Watch page under `docs/user/` beside the Apple Health page (what the watch shows, how to turn the link on, that it is a navigation aid, that underwater mode is experimental and off), and add the bearing to shore to the dive site page. Follow the pages already there for layout and voice.
- [ ] **Step 5:** Commit the docs as `docs(watch-companion): the Apple Watch app and the bearing to shore`, and anything the checks changed as `chore(watch-companion): formatting`.

## After this plan

This plan covers part 2 of the watch program. What follows, in the order the
spec's program section gives:

- The in-water check of underwater mode, by the maintainer on a real dive.
- Part 3, logging during the dive (#6244), in three steps, each with its own
  design and plan: event markers; a prepared dive chosen at entry with manual
  cylinder pressures; planned checklists and plan against actual. The spec's
  "Part 3" section holds what is decided and what is open.
- Part 4, path reconstruction. Part 5, Wear OS. Part 6, complications.
