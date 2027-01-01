# Debug Log in a Problem Report (app) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session (the owner's choice; never subagent-driven). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A bug report can carry the debug log: masked, shown in full before sending, encrypted for the maintainers on the device.

**Architecture:** A new folder `lib/features/problem_report/data/debug_log/` turns the log file into one immutable snapshot (read, mask, cut), and seals it. One provider holds the snapshot for a visit to the preview, so the page, the reader and the send use the same copy. Log calls that write the diver's own words are fixed at the source.

**Tech Stack:** Flutter, Riverpod, Drift, `cryptography` (already a dependency).

**Spec:** `docs/design/specs/2026-12-30-problem-report-debug-log-design.md`. Relay and byte layout: `docs/design/plans/2026-12-30-problem-report-debug-log-relay.md`.

## Global Constraints

- Off by default, bugs only, hidden while the list of public keys is empty.
- The text shown is the text sent. Nothing of it is written to disk.
- No log is ever sent with a rule skipped: a failure means no log, not less masking.
- At most 1,000,000 bytes of UTF-8 after masking, and 524,288 bytes sealed.
- 1 MB of log with 10,000 names in under two seconds on a desktop, off the interface's thread.
- Every string in all 12 ARB files. Styling from `docs/developer/ui-conventions.md`.
- Run only the test files written or changed, by path. `dart format .` and `flutter analyze` before each commit.

## Review Focus

- The reporter switches the log off or on between a lost send and the retry: never a second issue (Task 6).
- The library is locked or being restored while the preview opens: "could not be prepared", not an unmasked log (Task 3).
- A site called "Error" or a buddy called "Dive": log structure (time, category, level, placeholders, record IDs) survives (Task 2).
- An installed draft file from before this feature loads with its text, and the log off (Task 5).
- Back from the preview, more errors happen, preview again: the new lines are there and both boxes are clear (Task 7).

---

### Task 1: Masking rules

**Files:** Create `lib/features/problem_report/data/debug_log/log_masker.dart`, `log_mask_rules.dart`. Test: `test/features/problem_report/data/debug_log/log_masker_test.dart`.

**Interfaces (produces):**
- `typedef RawEntry = ({String header, List<String> lines})`; `List<RawEntry> splitEntries(List<String> lines)`: a line in `LogEntry`'s format starts an entry, `header` is its `[time] [category] [level] ` part.
- `class LogMasker { LogMasker(NameMatcher names); String mask(RawEntry entry); }`

- [ ] **Step 1: Failing tests,** one table per row of the spec's masking table, each with input and exact output. It includes: macOS, iOS, Android, Windows and Linux paths, with spaces, `file:` and `content:`; `"Cozumel trip.fit"` to `"[file].fit"`; `submersion.db` kept; `https://nas.example.net/dav/x` to `https://[host]/[path]` and `https://www.googleapis.com/drive/v3/files/x` to `https://www.googleapis.com/[path]`; an `SqliteException` whose parameters hold a note with line breaks, commas and `#0`, giving one statement line ending in `[values]`; a `FormatException` with a quoted excerpt, giving `[2 lines left out]`; stack frames kept; `lat: 20.5, lon: -87.3`; `AA:BB:CC:DD:EE:FF`, IPv4, IPv6; 32 hexadecimal digits; a base64 run of 40. Unchanged: UUIDs, versions such as `1.9.0.138`, times, sizes, depth and pressure values, `package:submersion/...` frames.
- [ ] **Step 2:** Run, expect failure. **Step 3:** Implement, rules in the spec's order, linear on a 100,000 character line (a test with a time limit). **Step 4:** Pass. **Step 5:** Commit `feat(problem-report): mask personal details in a log`.

### Task 2: Matching names

**Files:** Create `lib/features/problem_report/data/debug_log/name_matcher.dart`. Test: `name_matcher_test.dart` beside Task 1's.

**Interfaces (produces):**
- `enum NameKind { person, site, place, trip, gear, center, computer, course, certification, plan, account, device, item }`, each with its English label; `typedef KnownName = ({NameKind kind, String text})`
- `class NameMatcher { NameMatcher(Iterable<KnownName> names); String mask(String message); }`

- [ ] **Step 1: Failing tests:** ignores case; longest first (`Blue Hole Dahab` before `Blue Hole`); whole words (`Ann` not in `Annual`); same name, same number; two-character Latin names skipped; `山田` matched inside `山田さん`, one character skipped; accents composed or not; placeholders and UUIDs untouched; 1 MB with 10,000 names under two seconds.
- [ ] **Step 2:** Run, expect failure. **Step 3:** Implement with a map from a name's first word (first two characters for scripts without spaces) to its names, never one large pattern. **Step 4:** Pass. **Step 5:** Commit `feat(problem-report): mask names from the logbook`.

### Task 3: Names, snapshot and provider

**Files:** Create `data/debug_log/logbook_names.dart`, `data/debug_log/debug_log_builder.dart`, `domain/debug_log_snapshot.dart`; modify `presentation/providers/problem_report_providers.dart`. Test: `logbook_names_test.dart`, `debug_log_builder_test.dart`.

**Interfaces (produces):**
- `const maskedColumns`, `const unmaskedTextColumns` by table; `Future<List<KnownName>> loadLogbookNames(AppDatabase db)`, distinct values, skipping rows the app ships and gear or computers named by their brand or model.
- `class DebugLogSnapshot { String text; int lines; DateTime? first; DateTime? last; int bytes; bool get isEmpty; }`
- `Future<DebugLogSnapshot> buildDebugLogSnapshot({required List<String> lines, required String header, required List<KnownName> names, int maxBytes, int maxSealedBytes})`
- `final debugLogSnapshotProvider = FutureProvider<DebugLogSnapshot>(..., retry: never)`

- [ ] **Step 1: Failing tests.** Names: a database with one row per kind yields each; a guard goes through the schema and fails for a text column whose name suggests a name, title, label, email, phone or serial number and is in neither list. Builder: newest lines win, the cut is at an entry, the first line then says older entries were left out, the text never exceeds either limit, an empty log is `isEmpty`, a log of only a header is too. A test logbook run through a failing import, a unique constraint error and a failed buddy leaves none of its names, places or notes in the text. A database that cannot be read makes the provider fail.
- [ ] **Step 2:** Run, expect failure. **Step 3:** Implement; work above 256 KB goes through `runOffIsolate`. **Step 4:** Pass. **Step 5:** Commit `feat(problem-report): prepare the debug log for a report`.

### Task 4: Log calls that write the diver's words

**Files:** Modify the repositories and services whose calls write a name, a search text, a place or an email address (about 55 calls, among them `buddy_repository.dart`, `site_repository_impl.dart`, `location_service.dart`, `google_sign_in_authenticator.dart`); quote file names of the diver's own files. Modify `log_mask_rules.dart`. Test: `test/architecture/log_calls_keep_names_out_test.dart`, `log_masker_test.dart`.

- [ ] **Step 1: Failing tests:** a guard scans the log calls in `lib/` for interpolated values ending in name, title, query, address, email, locality, region, country, notes or nickname, with a short list of technical names that may stay, each with its reason. In the masker, every old wording gives `[name]` or `[text]`, for example `Failed to find or create buddy: Ann Smith | error: x` to `Failed to find or create buddy: [name] | error: x`.
- [ ] **Step 2:** Run, expect failure. **Step 3:** Write the record's ID instead, or nothing. **Step 4:** Pass, with the existing tests of the changed files that check log text. **Step 5:** Commit `fix(logging): keep the diver's own words out of the log`.

### Task 5: Draft, text format 2 and sealing

**Files:** Modify `domain/problem_report_draft.dart`, `domain/report_text_format.dart`, `domain/sent_report.dart`. Create `data/debug_log/log_sealer.dart`, `data/debug_log/maintainer_log_keys.dart`, fixtures `format_v2.json` and `sealed_log_v1.json` copied from the relay. Test: the domain tests, `log_sealer_test.dart`.

**Interfaces (produces):**
- `ProblemReportDraft.includeLog` (default false, absent in old files), in `copyWith`, not in `isEmpty`, `hasSameText` or the fingerprint; `UnconfirmedSend` and `SentReport` gain `hasLog` (default false).
- `formatReport(draft, env, {bool hasLog = false})`; `int reportFormatVersionFor({required bool hasLog})`.
- `const List<String> maintainerLogKeys` (base64, empty until the key exists); `Future<Uint8List> sealLog({required String text, required String reportId, required List<String> publicKeys})`; `SentReport.isLogStored(DateTime now)`: 90 days.

- [ ] **Step 1: Failing tests:** both fixtures; a round trip for one and two keys; a wrong report ID fails; an old draft and an old sent report load.
- [ ] **Step 2:** Run, expect failure. **Step 3:** Implement. **Step 4:** Pass, and the relay's `openLog` opens a log sealed here. **Step 5:** Commit `feat(problem-report): seal the log for the maintainers`.

### Task 6: Sending

**Files:** Modify `data/report_relay_client.dart`, `presentation/providers/problem_report_notifier.dart`, `problem_report_providers.dart`, `support/fake_report_relay.dart`. Test: client and notifier tests.

**Interfaces (produces):**
- `ReportRelayClient.send(..., {Uint8List? sealedLog})`, two minutes instead of `timeout`; `RelayError.logRefused`.
- `ProblemReportNotifier.sendWithoutLog()`; the preview page invalidates the snapshot for each visit, unless a send is open; `ProblemReportState.logNotSent`.

- [ ] **Step 1: Failing tests:** the sealed text opens to the snapshot's text; a change request, an empty snapshot and a failed one send format 1 with no log; choosing among similar issues and a retry send the same snapshot; `log_refused` publishes nothing and `sendWithoutLog` then sends format 1 to the same target; a lost send without a log that did arrive ends the draft with the log switched on, with `logNotSent`; the sent report's `hasLog` follows the text hash.
- [ ] **Step 2:** Run, expect failure. **Step 3:** Implement. **Step 4:** Pass. **Step 5:** Commit `feat(problem-report): send the log with the report`.

### Task 7: Screens

**Files:** Create `presentation/widgets/report_log_switch.dart`, `presentation/widgets/private_log_card.dart`, `presentation/pages/report_log_page.dart`. Modify the form, preview, error card, sent view, My reports, routes and paths (`/report-problem/preview/log`), all ARB files. Test: page tests, `report_log_page_test.dart`.

- [ ] **Step 1: Failing tests:** no switch without keys or for a change request; the notice with debug mode off, its button, and the browser wording; both boxes needed; leaving and returning clears them and reads the log again; empty and failed logs send without one and need one box; the reader shows every line and filters by search; **Send without the log** in the card and after a failure; My reports shows the log line for 90 days and Remove mentions it; no overflow at 320 and 1200 wide with text twice as large, in German and Arabic.
- [ ] **Step 2:** Run, expect failure. **Step 3:** Implement as in the approved mockup; run `flutter gen-l10n`. **Step 4:** Pass. **Step 5:** Commit `feat(problem-report): choose, read and agree to the debug log`.

### Task 8: Privacy texts

**Files:** Modify `PRIVACY.md`, `docs/developer/app-store-privacy.md`, `docs/developer/play-production-access.md`, both `PrivacyInfo.xcprivacy`, `test/platform/privacy_manifest_problem_report_test.dart`.

- [ ] **Step 1:** The manifest test expects `NSPrivacyCollectedDataTypeOtherDiagnosticData`, linked, not for tracking, app functionality; run, expect failure. **Step 2:** Update manifests and texts as the spec's "Privacy texts". **Step 3:** Pass, with `python3.14 scripts/checks/check_docs_links.py`. **Step 4:** Commit `docs(privacy): cover the debug log in a problem report`.
