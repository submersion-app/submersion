# Managing the Google client id on the web Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A self-hosted web app keeps the pasted Google client id in the
browser and lets the user change it from the Sync page or a failed sign-in.

**Architecture:** The web storage core keeps one named key in local storage
whatever the remember switch says. The authenticator records which id the
Google SDK started with on this page. One new file holds the change flow
(dialog, then the reload question), which the Sync row, the failure button and
the sign-in itself all call.

**Tech Stack:** Dart, Flutter, Riverpod, google_sign_in 7.2 (web 1.1.3).

**Spec:** `docs/design/specs/2026-12-23-web-google-client-id-design.md`

## Global Constraints

- Nothing changes on a site with a built-in id
  (`googleBuiltInWebClientIdProvider` non-null) or in an installed app.
- The page never reloads without a tap on **Reload page**; only this tab
  reloads (`BrowserOriginStorage.reloadPage`, not `reloadEveryTab`).
- New strings go in all 12 ARB files, beside `web_googleClientId_help`.
- Run only the test files named here, by path.
- `account_sign_in.dart` stays under 800 lines.

## Review Focus

- Local storage refuses the write while an older id is stored there: the new id
  must win for this tab, not the old one.
- The user picks Later, then changes back to the id the page started with: no
  reload question.
- The account sheet or page closes while the failure message is still up: the
  button must still work, or be gone, never throw.
- The Google script failed to load on the first try: the SDK counts as started,
  so a changed id still needs the reload.
- A phone-width row and dialog with a 72-character id: no overflow.

---

### Task 1: Always keep the id

**Files:**
- Modify: `lib/core/platform/web/web_secure_storage_core.dart`
- Modify: `lib/core/services/cloud_storage/google_drive/google_web_client_id_store.dart`
- Test: `test/core/platform/web/web_secure_storage_core_test.dart`
- Test: `test/core/services/cloud_storage/google_drive/google_web_client_id_store_test.dart`

**Interfaces:**
- Produces: `static const Set<String> WebSecureStorageCore.alwaysKeptKeys`
  (`{'google_web_client_id'}`).
- Produces: `static bool GoogleWebClientIdStore.sameProject(String a, String b)`,
  comparing the digits before the first dash.

- [ ] **Step 1: Write the failing tests**, core first, `const id = 'google_web_client_id'`:
  - `the Google client id is kept with remember off`: write, then a new core over
    the same map reads it; `remember` is still false.
  - `the switch leaves it in place`: write, `setRemember(true)`,
    `setRemember(false)`; `local['submersion.secure.$id']` is unchanged each time.
  - `an id remembered before this change is still read`: write another key and
    the id with remember on, switch off, reload; the id reads, the other is null.
  - `Forget this device removes it`: write, `clearAll()`, reads null, `local.keys`
    is `['theme']`.
  - `a refused write keeps the new id for the tab`: a `MapBase` fake whose
    `[]=` throws once armed; old id stored, arm, write new; `read` gives the new
    id and a reloaded core gives the old one.
  - Store: `alwaysKeptKeys` contains `GoogleWebClientIdStore.key`; `sameProject`
    is true for `433-a...`/`433-b...` and false for `433-a...`/`434-a...`.
- [ ] **Step 2: Run both files, expect the new tests to fail**
- [ ] **Step 3: Implement.** For a kept key: `write` tries local storage and
  removes any session copy, and on a throw writes the session; `read` returns
  the session copy if there is one, else local; `setRemember(false)` skips it.
  Update both class docs.
- [ ] **Step 4: Run both files, expect PASS**
- [ ] **Step 5: Commit** `feat(settings): keep the Google client id in the browser (#4167)`

### Task 2: Know which id this page started with

**Files:**
- Modify: `lib/core/services/cloud_storage/google_drive/google_sign_in_authenticator.dart`
- Modify: `lib/core/providers/google_web_client_id_provider.dart`
- Test: `test/core/services/cloud_storage/google_drive/google_sign_in_authenticator_test.dart`

**Interfaces:**
- Produces: `static String? GoogleSignInAuthenticator.pageClientId` (getter) and
  `@visibleForTesting static void resetPageClientId()`.
- Produces: `googlePageClientIdProvider`, a `Provider<String? Function()>`
  returning that getter's value when called.
- Produces: `storedGoogleWebClientIdProvider`, a `FutureProvider<String?>` over
  `googleWebClientIdStoreProvider.read()`.
- Produces: `googleClientIdReloadProvider`, a `Provider<void Function()>`
  defaulting to `BrowserOriginStorage.reloadPage`.

- [ ] **Step 1: Write the failing tests** in the browser group, with
  `addTearDown(GoogleSignInAuthenticator.resetPageClientId)`:
  - `records the id the page started with`: null before, `clientId` after
    `attemptSilentAuth()`.
  - `records it when the SDK fails to start`: `_ThrowingInitPlatform`, then
    `pageClientId == clientId`.
  - `a native sign-in records none`: non-web authenticator, still null.
- [ ] **Step 2: Run the file, expect FAIL**
- [ ] **Step 3: Implement.** Set it just before the web `initialize` call: the
  plugin refuses a second call even when the first one failed.
- [ ] **Step 4: Run the file, expect PASS**
- [ ] **Step 5: Commit** `feat(settings): record the client id Google sign-in started with (#4167)`

### Task 3: The dialog and the reload question

**Files:**
- Modify: `lib/features/settings/presentation/widgets/google_web_client_id_dialog.dart`
- Create: `lib/features/settings/presentation/widgets/web/google_client_id_change.dart`
- Modify: `lib/l10n/arb/app_*.arb` (12 files) and the generated localizations
- Test: `test/features/settings/presentation/widgets/google_web_client_id_dialog_test.dart`
- Test: `test/features/settings/presentation/widgets/web/google_client_id_change_test.dart`

**Interfaces:**
- Consumes: Task 1 `sameProject`; Task 2 providers.
- Produces: `GoogleWebClientIdDialog({String? currentId, ...})`; pops true after
  a save, false when the id is unchanged or cancelled; invalidates
  `storedGoogleWebClientIdProvider` after a write.
- Produces: `Future<void> changeGoogleClientId(BuildContext context)`.
- Produces: `Future<bool> googleClientIdReady(BuildContext context)`: true when
  the page can sign in with the stored id; otherwise asks to reload and returns
  false.

English strings, exact:

| Key | Text |
| --- | --- |
| `web_googleClientId_body` (last sentence replaced) | It is kept in this browser until you forget this device. |
| `web_googleClientId_change` | Change client id |
| `web_googleClientId_otherProject` | This id is from a different Google Cloud project, so it opens a different Google Drive library. Anything synced with the current id stays in the old project. |
| `web_googleClientId_reloadTitle` | Reload to use the new client id? |
| `web_googleClientId_reloadBody` | Google sign-in has already started on this page with the old id. |
| `web_googleClientId_reloadForgets` | Reloading also forgets your other sign-in details and the passphrase. |
| `web_googleClientId_reloadLosesDives` | This browser cannot keep dives, so the ones on this page are lost. |
| `web_googleClientId_reloadLater` | Later |

The reload button reuses `settings_cloudSync_reloadPage`.

- [ ] **Step 1: Write the failing tests.** Dialog:
  - `opens filled in with the current id`.
  - `saving the same id writes nothing and pops false`.
  - `an id from another project warns before saving`: the warning is absent at
    first, present after typing a valid id with other digits, gone again for a
    same-project id, and absent when there is no `currentId`.
  - `fits a phone`: 360x640 surface, 72-character id, warning shown, no exception.

  Change flow, with fakes for the four providers:
  - `asks to reload when Google started with another id`, and Reload page calls
    the reload once.
  - `Later keeps the page`: reload not called, the new id stored.
  - `does not ask when Google has not started`.
  - `does not ask when the id goes back to the one the page started with`.
  - `says what a reload loses`: the sign-in line only with remember off, the
    dives line only when `webDatabaseStatusProvider` does not persist.
  - `googleClientIdReady`: true with no page id or an equal one; false after
    Later.
- [ ] **Step 2: Add the strings to all 12 ARB files, run `flutter gen-l10n`, run
  both test files, expect FAIL**
- [ ] **Step 3: Implement.** The dialog content becomes a `SingleChildScrollView`.
  The warning uses the existing warning row's layout.
- [ ] **Step 4: Run both files, the dialog failure test and the ARB guards the
  strings can trip (`arb_parity_test.dart`, `arb_no_duplicate_keys_test.dart`,
  `german_informal_address_test.dart`), expect PASS**
- [ ] **Step 5: Commit** `feat(settings): change a stored Google client id (#4167)`

### Task 4: The row on the Sync page

**Files:**
- Modify: `lib/features/settings/presentation/widgets/web/web_sync_rows.dart`
- Test: `test/features/settings/presentation/widgets/web/web_sync_rows_test.dart`

**Interfaces:**
- Consumes: `storedGoogleWebClientIdProvider`, `changeGoogleClientId`.

- [ ] **Step 1: Write the failing tests:**
  - `shows the stored client id between the switch and Forget this device`
    (compare the three rows' `getTopLeft().dy`).
  - `no row without a stored id`, `no row on a site with a built-in id`.
  - `changing it updates the row`: tap, enter another id, save, new subtitle.
  - `the row fits a phone`: 360 wide, 72-character id, no exception.
- [ ] **Step 2: Run the file, expect FAIL**
- [ ] **Step 3: Implement** a `ListTile` with `Icons.badge_outlined`, title
  `web_googleClientId_title`, the id as subtitle and a trailing `Icons.edit`.
- [ ] **Step 4: Run the file, expect PASS**
- [ ] **Step 5: Commit** `feat(settings): show the Google client id on the Sync page (#4167)`

### Task 5: The button on a failed sign-in

The account sheet covers the lower part of the Sync page, where a message is
drawn, so a failure inside the sheet needs a message area of the sheet's own.
Without it the button cannot be reached while the sheet is open.

**Files:**
- Modify: `lib/features/settings/presentation/widgets/accounts/account_sign_in.dart` (`_signInGoogle`)
- Modify: `lib/features/settings/presentation/widgets/accounts/account_sheet.dart` (`_showSheet`)
- Test: `test/features/settings/presentation/widgets/accounts/account_sign_in_test.dart`
- Test: `test/features/settings/presentation/widgets/accounts/account_sheet_test.dart`

**Interfaces:**
- Consumes: `changeGoogleClientId`, `googleClientIdReady`.

- [ ] **Step 1: Write the failing tests.** Sign-in, browser group:
  - `a failed sign-in offers to change the client id`: button present, tapping it
    opens the dialog filled in.
  - `so does a closed Google popup`: provider throws
    `CloudStorageException('Google Sign-In was cancelled')`.
  - `not with a built-in id`, `not in an installed app`.
  - `after Later the next sign-in asks to reload`: page id differs from the
    stored id; the reload question shows and `authenticate` is never called.
  - `the button outlives the page that asked`: replace the host page while the
    message is up, tap it, no exception.

  Sheet:
  - `a failed sign-in is said inside the sheet`: the message is hit-testable
    (`find.byType(SnackBar).hitTestable()`) while the sheet is open.
- [ ] **Step 2: Run both files, expect FAIL**
- [ ] **Step 3: Implement.** Call `googleClientIdReady` after the first-entry
  dialog and before `authenticateWithBrowserWait`. The action opens the dialog
  from the root navigator's context, taken before the sign-in. With the action,
  the message stays 10 seconds (`persist: false`) and uses the theme's `error`
  and `onError`. The sheet wraps its chooser in a `ScaffoldMessenger` and a
  transparent `Scaffold`, inside the draggable sheet so a tap outside still
  closes it.
- [ ] **Step 4: Run both files and `account_chooser_web_test.dart`, expect PASS**
- [ ] **Step 5: Commit** `feat(settings): offer to change the client id when Google sign-in fails (#4167)`

### Task 6: Guide, checks and screenshots

**Files:**
- Modify: `docs/user/web-app.md` (step 4 of Google Drive, Remember sign-in)

- [ ] **Step 1: Guide.** Step 4 says the id is kept in this browser until Forget
  this device, and that Settings, Cloud Sync, Google client id changes it. The
  Remember section drops "For Google Drive the remembered part is the client id"
  and says the id is kept either way.
- [ ] **Step 2: Run** `dart format .`, `flutter analyze`,
  `python3.14 scripts/checks/check_docs_links.py`; expect no changes and no issues.
- [ ] **Step 3: Build the web app and check it in a browser** on localhost with a
  made-up id: the row, both dialogs, the button in the sheet and in first-run
  setup, a kept id after a reload with remember off, Forget this device.
- [ ] **Step 4: After screenshots** of the same screens as before, phone and
  desktop, light and dark.
- [ ] **Step 5: Commit** `docs(web): how to change the Google client id (#4167)`
