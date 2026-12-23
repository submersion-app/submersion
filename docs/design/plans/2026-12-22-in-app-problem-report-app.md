# In-app Problem Report (app) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session (the owner's choice; never subagent-driven). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A one-page form that sends a bug or change request through the relay, keeps a draft, shows exactly what becomes public, and lists sent reports with their status.

**Architecture:** New feature folder `lib/features/problem_report/` with `domain/` (draft, text format), `data/` (local store, relay client) and `presentation/`. The app renders the public text itself; the relay repeats the rendering and refuses a mismatch. The relay address is one constant; while it is empty, the entry points open GitHub as today.

**Tech Stack:** Flutter, Riverpod, go_router, `http`, `crypto`, `uuid` (all already dependencies).

**Spec:** `docs/design/specs/2026-12-22-in-app-problem-report-design.md`. Relay: `docs/design/plans/2026-12-22-report-relay.md`.

## Global Constraints

- Nothing typed leaves the device before "I agree to publish this report" is ticked and Send is tapped.
- Limits: title 120, description 10,000, steps 20 rows of 500, expected 2,000 (Unicode code points).
- Draft, tokens and installation ID: not in the dive database, not synced, not in the app's own backups, excluded from Android backup and transfer.
- Errors handled by code: `invalid`, `rate_limited`, `blocked`, `text_mismatch`, `target_closed`, `github_unavailable`.
- Every string in all 12 ARB files. Styling from `docs/developer/ui-conventions.md`; spacing from `Spacing`, radii from `Radii`.
- Run only the test files written or changed, by path. `dart format .` and `flutter analyze` before each commit.
- PR says `Refs #5979`, not `Closes`.

## Review Focus

- The reply to a send is lost and the diver edits the text: the app checks the first send before allowing a second (Task 6).
- The store file is damaged or half written: the app starts with an empty form instead of failing (Task 4).
- The form is opened from the planning disclaimer dialog: it appears above the dialog, not behind it (Task 10).
- Text with `</pre>`, `@name`, `#12`, emoji or right-to-left script: published literally, limits counted in code points (Task 2).
- Two quick taps on Send: one request (Task 6).

---

### Task 1: Draft model and validation

**Files:**
- Create: `lib/features/problem_report/domain/problem_report_draft.dart`
- Test: `test/features/problem_report/domain/problem_report_draft_test.dart`

**Interfaces (produces):**
- `enum ReportKind { bug, change }`
- `class ProblemReportDraft` with `kind`, `title`, `description`, `List<String> steps`, `expected`, `githubUsername`, `reportId`, `token`, `bool sendUnconfirmed`; `copyWith`, `toJson`, `fromJson`, `bool get isEmpty` (ignores IDs)
- `factory ProblemReportDraft.create({Random? random})`: UUID v4 `reportId`, 32 random bytes as 64 hex digits for `token`
- `enum ReportField { title, description, steps, expected, githubUsername }`, `enum FieldProblem { missing, tooLong, badFormat }`
- `Map<ReportField, FieldProblem> validateDraft(ProblemReportDraft draft)`

- [ ] **Step 1: Write failing tests:** JSON round trip keeps every field; blank title and description give `missing`; 120 emoji pass and 121 give `tooLong`; usernames `octo-cat` passes, `-a`, `a--b`, `a_b` and 40 characters give `badFormat`; a leading `@` is accepted; for `change`, an over-long hidden `expected` is not reported.
- [ ] **Step 2:** Run the file, expect compile failure.
- [ ] **Step 3:** Implement. Lengths use `runes.length`.
- [ ] **Step 4:** Run, expect pass. **Step 5:** Commit `feat(problem-report): draft model and validation`.

### Task 2: Public text format v1

**Files:**
- Create: `lib/features/problem_report/domain/report_text_format.dart`
- Create: `test/fixtures/problem_report/format_v1.json` (the shared cases; the relay repository copies this file)
- Test: `test/features/problem_report/domain/report_text_format_test.dart`

**Interfaces:**
- Consumes: Task 1.
- Produces: `const reportFormatVersion = 1`; `class ReportEnvironment { appVersion, platform, osVersion }`; `class PublicReport { String title; String body; String get hash }` (SHA-256 hex of `title + '\n' + body`, UTF-8); `PublicReport formatReport(ProblemReportDraft draft, ReportEnvironment env)`; `String reportReference(String reportId)` = `R-` plus the first 12 hex digits, upper case.

Rules, in order, for each user text: CRLF and CR become LF; control characters except LF and tab are removed; trailing whitespace is trimmed; lines over 100 code points wrap at the last space, or at 100 if there is none; `&`, `<`, `>` become entities; the result goes in `<pre>`. GitHub does not format, link or notify inside `<pre>`. The title is one line, trimmed, inner whitespace collapsed. Empty optional sections are left out.

```
### What happened
<pre>...</pre>

### Steps to reproduce
<pre>1. ...
2. ...</pre>

### Expected behavior
<pre>...</pre>

### Environment
<pre>Submersion 1.8.9.10192
android 16</pre>

Sent from the app without a GitHub account. Reference R-1A2B3C4D5E6F
GitHub user: @octo-cat
```

A change request uses `### What I would like` and has no steps or expected section. The last line appears only with a username.

- [ ] **Step 1:** Write the fixture as `[{name, input, environment, title, body, hash}]` with cases: full bug, minimal bug, change request with hidden bug fields, `</pre><script>`, mentions and `#12`, a 250-character word, German, Arabic and Japanese text, emoji at the wrap point, CRLF input, username. Write a test that loops over it. Compute hashes with `python3.14 -I`, not with the code under test.
- [ ] **Step 2:** Run, expect failure. **Step 3:** Implement. **Step 4:** Run, expect pass.
- [ ] **Step 5:** Commit `feat(problem-report): public text format shared with the relay`.

### Task 3: App version and system

**Files:**
- Create: `lib/features/problem_report/data/report_environment_loader.dart`, `lib/core/utils/browser_name.dart`
- Test: `test/core/utils/browser_name_test.dart`, `test/features/problem_report/data/report_environment_loader_test.dart`

**Interfaces (produces):** `String browserNameAndVersion(String userAgent)`; `Future<ReportEnvironment> loadReportEnvironment()` built on `LogEnvironment.capture()`.

- [ ] **Step 1: Write failing tests:** real user agents give `Chrome 143`, `Edge 143`, `Firefox 146`, `Safari 26`, and anything else `Unknown browser`; Edge and Chrome are told apart; platform `web` uses the parsed name; `android` passes through.
- [ ] **Step 2:** Run, fail. **Step 3:** Implement. **Step 4:** Run, pass.
- [ ] **Step 5:** Commit `feat(problem-report): read the app version and system for a report`.

### Task 4: Local store

**Files:**
- Create: `lib/features/problem_report/data/problem_report_store.dart`, with `_io.dart` and `_web.dart` variants behind a conditional export (pattern: `lib/core/network/platform_http_client.dart`)
- Create: `lib/features/problem_report/domain/sent_report.dart`
- Modify: `android/app/src/main/res/xml/backup_rules.xml`, `data_extraction_rules.xml` (exclude `problem_report/` in domain `file`, in both sections of the second)
- Test: `test/features/problem_report/data/problem_report_store_test.dart`, `test/platform/android_problem_report_backup_test.dart`

**Interfaces (produces):**
- `enum SentReportState { open, closed }`; `class SentReport { reportId, token, title, issueNumber, issueUrl, sentAt (UTC), state, bool isComment }` with JSON and `copyWith`
- `class ProblemReportData { String installationId; ProblemReportDraft? draft; List<SentReport> sent }`
- `abstract class ProblemReportStore { Future<ProblemReportData> load(); Future<void> save(ProblemReportData data); }`, `ProblemReportStore createProblemReportStore({String? directory})`

Native: `<application support>/problem_report/reports.json`, written to a temporary file and renamed; writes run one after another. Web: one browser storage key.

- [ ] **Step 1: Write failing tests:** round trip; the first load creates an installation ID that stays the same on the next load; a truncated file loads as empty data with a new installation ID and is kept as `reports.json.damaged`; two overlapping saves leave the later one; both XML files exclude the folder.
- [ ] **Step 2:** Run, fail. **Step 3:** Implement. **Step 4:** Run, pass.
- [ ] **Step 5:** Commit `feat(problem-report): keep the draft and sent reports on the device`.

### Task 5: Relay client

**Files:**
- Create: `lib/features/problem_report/data/report_relay_config.dart` (`const reportRelayUrl = '';`), `lib/features/problem_report/data/report_relay_client.dart`
- Test: `test/features/problem_report/data/report_relay_client_test.dart` (with `MockClient`)

**Interfaces (produces):**
- `sealed class SendResult`: `SendPublished(int issueNumber, Uri issueUrl, bool isComment)`, `SendNeedsChoice(List<SimilarIssue> issues)`
- `class SimilarIssue { int number; String title; Uri url }`
- `sealed class SendTarget`: `TargetUndecided`, `TargetNewIssue`, `TargetComment(int issueNumber)`
- `enum RelayError { invalid, rateLimited, blocked, textMismatch, targetClosed, githubUnavailable, offline, unexpected }`; `class RelayException { RelayError error; String? field; bool resultUnknown }`
- `class ReportRelayClient(Uri base, http.Client client)`: `send({draft, env, installationId, target})`, `Future<Map<String, SentReportState>> status(List<String> tokens)` (batches of 100, unknown tokens absent), `Future<void> delete(String token)`, `Future<SendPublished?> find(String token)`

Wire format: the relay plan's API section. Timeout 30 seconds.

- [ ] **Step 1: Write failing tests:** the request holds exactly the documented keys and no hidden bug fields; each error code maps to its enum; a timeout or dropped connection sets `resultUnknown`, a refused one does not; HTML with status 502 gives `unexpected`; an issue URL outside `https://github.com/submersion-app/submersion/` is rejected; 150 tokens make two status calls.
- [ ] **Step 2:** Run, fail. **Step 3:** Implement. **Step 4:** Run, pass.
- [ ] **Step 5:** Commit `feat(problem-report): relay client`.

### Task 6: State

**Files:**
- Create: `lib/features/problem_report/presentation/providers/problem_report_providers.dart`, `problem_report_notifier.dart`
- Test: `test/features/problem_report/presentation/providers/problem_report_notifier_test.dart`

**Interfaces (produces):**
- `reportRelayUriProvider` (`Uri?`, null when the constant is empty), `problemReportStoreProvider`, `reportRelayClientProvider`, `problemReportNotifierProvider`
- State: `ProblemReportState { ProblemReportData data; SendPhase phase; List<SimilarIssue> similar; RelayException? error }`, `enum SendPhase { idle, sending, choosing, published }`
- Methods: `edit(ProblemReportDraft)`, `flush()`, `discard()`, `send(SendTarget)`, `refreshStatuses()`, `remove(String reportId)`

- [ ] **Step 1: Write failing tests:** edits save after 500 ms and at once on `flush`; `published` clears the draft and adds the report first in the list; every error keeps the draft; two `send` calls in a row make one request; before a send, `sendUnconfirmed` is saved as true, and it is cleared by a definite answer; with it set, the next send calls `find` first and, if found, publishes nothing and records the found report; `target_closed` returns to choosing without that issue; `remove` deletes locally only after the relay confirms; a failed refresh keeps the last states.
- [ ] **Step 2:** Run, fail. **Step 3:** Implement. **Step 4:** Run, pass.
- [ ] **Step 5:** Commit `feat(problem-report): draft, send and status state`.

### Task 7: Form page

**Files:**
- Create: `lib/features/problem_report/presentation/pages/problem_report_page.dart`, `presentation/widgets/report_steps_field.dart`
- Modify: `lib/l10n/arb/app_*.arb` (12 files, keys `problemReport_*`), then `flutter gen-l10n`
- Test: `test/features/problem_report/presentation/pages/problem_report_page_test.dart`

Layout A from the design: kind selector, title, description, steps, expected, username, Preview button, "Draft saved on this device". Content at most 640 wide. Menu: "Open GitHub instead", "Discard draft" (with confirmation).

- [ ] **Step 1: Write failing tests:** Preview with a blank title shows the error on the field and stays; switching to Change request hides steps and expected, switching back restores their text; steps can be added, removed, and stop at 20; a stored draft fills the form; Discard asks first; leaving and pausing the app flush the draft; no overflow at 320 wide with text scale 2 and 20 steps.
- [ ] **Step 2:** Run, fail. **Step 3:** Implement, English and 11 translations. **Step 4:** Run, pass.
- [ ] **Step 5:** Commit `feat(problem-report): one-page report form`.

### Task 8: Preview, similar issues and confirmation

**Files:**
- Create: `presentation/pages/problem_report_preview_page.dart`, `presentation/widgets/similar_issues_view.dart`, `presentation/widgets/report_sent_view.dart` (under `lib/features/problem_report/`)
- Modify: the 12 ARB files
- Test: `test/features/problem_report/presentation/pages/problem_report_preview_page_test.dart`

- [ ] **Step 1: Write failing tests:** the page shows the title, every section, version, system and reference that `formatReport` produces; no client call happens before Send; Send without the tick explains why and sends nothing; similar issues offer Open, "This is my problem" and "Send as a new report"; each `RelayError` shows its own message, and `offline`, `githubUnavailable` and `unexpected` offer Retry and "Open GitHub instead"; the confirmation offers Open and Copy; the consent tick resets after an edit.
- [ ] **Step 2:** Run, fail. **Step 3:** Implement. **Step 4:** Run, pass.
- [ ] **Step 5:** Commit `feat(problem-report): preview, similar issues and confirmation`.

### Task 9: My reports

**Files:**
- Create: `lib/features/problem_report/presentation/pages/my_reports_page.dart`
- Modify: the 12 ARB files
- Test: `test/features/problem_report/presentation/pages/my_reports_page_test.dart`

- [ ] **Step 1: Write failing tests:** newest first, date in the diver's date format; open and closed each show an icon and a word; opening refreshes once; offline shows the last states and a notice; Remove states that the public issue stays, gives `privacy@submersion.app` and names the 30 days; a failed Remove keeps the entry; the empty list has its own text; 200 reports build lazily.
- [ ] **Step 2:** Run, fail. **Step 3:** Implement. **Step 4:** Run, pass.
- [ ] **Step 5:** Commit `feat(problem-report): list sent reports with their status`.

### Task 10: Entry points

**Files:**
- Modify: `lib/features/settings/presentation/about_links.dart` (add `openProblemReport(BuildContext, WidgetRef)`: pushes `/report-problem`, or calls `launchReportIssue` when `reportRelayUriProvider` is null)
- Modify: `lib/features/settings/presentation/pages/settings_page.dart:2166`, `lib/features/planning/presentation/widgets/planning_disclaimer_gate.dart:100`
- Modify: `lib/core/router/app_router.dart` (root-navigator routes `/report-problem`, `/report-problem/preview`, `/my-reports`)
- Create: `lib/features/problem_report/presentation/widgets/report_problem_tiles.dart` (the two About rows, so `settings_page.dart` does not grow)
- Test: `test/features/problem_report/presentation/widgets/report_problem_tiles_test.dart`, `test/features/planning/presentation/widgets/planning_disclaimer_gate_test.dart`

- [ ] **Step 1: Write failing tests:** without an address the row reads "Report an Issue" and opens GitHub; with one it reads "Report a problem" and opens the form; the subtitle shows "Draft saved" only with a non-empty draft; "My reports" appears only after a report was sent; from the disclaimer the form is on top, and going back returns to the dialog.
- [ ] **Step 2:** Run, fail. **Step 3:** Implement. **Step 4:** Run these files and `test/features/settings/presentation/pages/report_issue_test.dart`, pass.
- [ ] **Step 5:** Commit `feat(problem-report): open the form from About and the planning notice`.

### Task 11: Privacy texts

**Files:**
- Modify: `PRIVACY.md`, `TERMS.md:14`, `README.md:33`, `ios/Runner/PrivacyInfo.xcprivacy`, `macos/Runner/PrivacyInfo.xcprivacy`, `docs/user/` (a short page or section on reporting), `CONTRIBUTING.md` (the route without an account)
- Test: `test/platform/privacy_manifest_problem_report_test.dart`

Manifests gain `NSPrivacyCollectedDataTypeCustomerSupport` and `NSPrivacyCollectedDataTypeDeviceID`, not used for tracking, purpose app functionality. The policy covers each item in the spec's Privacy texts section and says it applies in versions that offer the form.

- [ ] **Step 1:** Write the failing test: both manifests declare both types. **Step 2:** Run, fail.
- [ ] **Step 3:** Edit the files; search the repository for other claims that no server exists. **Step 4:** Run, pass.
- [ ] **Step 5:** Commit `docs(privacy): describe in-app problem reports`.

### Task 12: Finish

- [ ] Screenshots of the form (both kinds), preview, similar issues, confirmation, My reports and About: light and dark, phone and desktop, with the relay address and client overridden.
- [ ] `dart format .`, `flutter analyze`, then the PR as `build-feature` step 5 describes. The PR says that the feature is off until the relay is live.
