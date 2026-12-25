# Google sign-in script on demand: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in the session itself. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** In the web app, load Google's sign-in script only for Google Drive users.

**Architecture:** A local package registers a stand-in where `google_sign_in_web` would register itself, and builds the real plugin on first use. The authenticator shares one initialization and words the two new failures; the client id dialog warms the script up.

**Tech Stack:** Flutter federated plugins, `google_sign_in` 7, `google_sign_in_web` 1.1.3, Playwright (Python).

**Spec:** [2026-12-23-web-google-script-on-demand-design.md](../specs/2026-12-23-web-google-script-on-demand-design.md)

## Global Constraints

- Native behaviour and native error wording do not change.
- Load limit: 20 seconds.
- Blocked popup: `The browser blocked Google's sign-in window. Try again, or allow pop-ups for this site.`
- Script not loaded: `Google's sign-in could not be loaded. Check your connection or content blocker, then try again.`
- A test that replaces `GoogleSignInPlatform.instance` restores it in `addTearDown`.
- Run only the changed test files, by path.

## Review Focus

- A tap on Google Drive while launch's silent sign-in still waits for the script: one initialization, both finish (Task 2).
- The client id dialog closed and opened again: one script, not two (Task 1, `warmUp` twice).
- Offline or blocked, then tried again: a fresh load, not the dead one (Task 1).
- A content blocker that makes creating the plugin throw: the dialog still opens (Task 1, Task 3).
- Sign-out while the script is still loading: waits for it, then signs out (Task 1).

---

### Task 1: The stand-in package

**Files:**
- Create: `packages/submersion_google_sign_in_web/pubspec.yaml`, `README.md`, `analysis_options.yaml` (as `packages/submersion_nl` has them)
- Create: `packages/submersion_google_sign_in_web/lib/deferred_google_sign_in.dart` (no web imports)
- Create: `packages/submersion_google_sign_in_web/lib/submersion_google_sign_in_web.dart` (registration)
- Modify: `pubspec.yaml` (path dependency, beside `submersion_nl`), `pubspec.lock`
- Test: `test/core/services/cloud_storage/google_drive/deferred_google_sign_in_test.dart` (in the app, so CI runs it)

**Interfaces (produces):**

```dart
class GoogleScriptNotLoaded implements Exception { const GoogleScriptNotLoaded(); }

class DeferredGoogleSignIn extends GoogleSignInPlatform {
  DeferredGoogleSignIn({
    required GoogleSignInPlatform Function() create,
    Duration loadLimit = const Duration(seconds: 20),
  });
  void warmUp();
}

/// Warms up the installed stand-in; does nothing on any other platform.
void warmUpGoogleSignIn();

class SubmersionGoogleSignInWeb { static void registerWith(Registrar registrar); }
```

Package pubspec: `flutter: plugin: implements: google_sign_in, platforms: web: pluginClass: SubmersionGoogleSignInWeb, fileName: submersion_google_sign_in_web.dart`. Dependencies: `flutter`, `flutter_web_plugins`, `google_sign_in_platform_interface: ^3.1.0`, `google_sign_in_web: ^1.1.0`.

- [ ] **Step 1: Write the failing tests** over a fake platform whose `init` completes from a `Completer` and which records its calls:
  - `nothing is created until sign-in is used`: `created == 0` after construction, `supportsAuthenticate()` (false) and `authorizationRequiresUserInteraction()` (true).
  - `warm-up and init share one plugin`: `warmUp(); warmUp(); await init(p);` gives `created == 1` and one `init` carrying `p`.
  - `a warm-up that cannot create the plugin stays quiet, and init tries again`: `create` throws once; `warmUp` returns normally; `init` succeeds with `created == 2`.
  - `a script that never loads fails after the limit, and the next init starts afresh` (`fakeAsync`): at 19 s pending, at 20 s `GoogleScriptNotLoaded`; the second `init` uses a second plugin and succeeds.
  - `signing out before any init does nothing`: `signOut()` and `clearAuthorizationToken()` complete, `created == 0`; the same after only `warmUp()`, with nothing forwarded.
  - `signing out while the script loads waits for it`: not forwarded until `init` completes, then forwarded once.
  - `calls that need a session throw before init`: `clientAuthorizationTokensForScopes`, `serverAuthorizationTokensForScopes` and `disconnect` throw `StateError`; `authenticationEvents` is an empty stream.
  - `after init every call reaches the plugin`: each member forwarded once; `authenticationEvents` is the plugin's stream.
  - `warmUpGoogleSignIn` warms an installed `DeferredGoogleSignIn` and leaves any other platform alone.
- [ ] **Step 2: Run them.** `flutter test test/core/services/cloud_storage/google_drive/deferred_google_sign_in_test.dart`. Expected: fails to compile, the package does not exist.
- [ ] **Step 3: Write the package** to the interfaces above, add the dependency, `flutter pub get`. The registration installs `DeferredGoogleSignIn(create: GoogleSignInPlugin.new)`, wrapped in a closure. While an `init` runs, a second `init` is forwarded too: sharing it is the authenticator's job (Task 2).
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Check Flutter picks it.** `flutter build web --debug`, then find `web_plugin_registrant.dart` under `.dart_tool`. Expected: `SubmersionGoogleSignInWeb.registerWith` present, `GoogleSignInPlugin.registerWith` absent.
- [ ] **Step 6: Commit** `feat(web): register Google sign-in without loading its script`.

### Task 2: One initialization, two clear messages

**Files:**
- Modify: `lib/core/services/cloud_storage/google_drive/google_sign_in_authenticator.dart` (`_ensureInitialized`, `authenticate`)
- Modify: `lib/core/services/cloud_storage/google_drive/google_drive_errors.dart`
- Test: `test/core/services/cloud_storage/google_drive/google_sign_in_authenticator_test.dart`

**Interfaces:** consumes `GoogleScriptNotLoaded`. Produces `const String googlePopupBlocked` and `const String googleScriptNotLoaded`, worded as in Global Constraints.

- [ ] **Step 1: Write the failing tests**; the fake gains an `initGate` completer, an `initError` and an `authorizeError`:
  - `a tap during the silent sign-in shares its initialization`: start `attemptSilentAuth()`, then `authenticate()`, open the gate; both complete and `initCalls` has length 1.
  - `a failed initialization is tried again`: the first `authenticate()` throws, the second succeeds, `initCalls` has length 2.
  - `a script that does not load says so`: `initError = const GoogleScriptNotLoaded()`; `authenticate()` throws `CloudStorageException` with `displayMessage == googleScriptNotLoaded`.
  - `a blocked popup says so in a browser`: `uiUnavailable` gives `displayMessage == googlePopupBlocked`.
  - `uiUnavailable outside a browser keeps its wording`: the message starts with `Google Sign-In failed`.
- [ ] **Step 2: Run the file.** Expected: the new tests fail, the rest pass.
- [ ] **Step 3: Implement.** Single-flight `_ensureInitialized` with a `Future<void>? _initInFlight`, following `_silentAuthInFlight`. Neither new exception carries a cause, so `displayMessage` stays clean.
- [ ] **Step 4: Run the file.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(web): say why Google sign-in could not open`.

### Task 3: Warm-up in the client id dialog

**Files:**
- Modify: `lib/features/settings/presentation/widgets/google_web_client_id_dialog.dart` (`initState`)
- Test: `test/features/settings/presentation/widgets/google_web_client_id_dialog_test.dart`

**Interfaces:** consumes `warmUpGoogleSignIn()`.

- [ ] **Step 1: Write the failing tests:** `opening it starts loading Google's script` (installed `DeferredGoogleSignIn`, `created == 0` before the tap and 1 after) and `it opens even when the script cannot be created` (`create` throws; the dialog's title is found).
- [ ] **Step 2: Run the file.** Expected: the first new test fails.
- [ ] **Step 3: Call `warmUpGoogleSignIn()` in `initState`.**
- [ ] **Step 4: Run the file.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(web): load Google's script while the client id is entered`.

### Task 4: Prove it in the built app, and say so in the docs

**Files:**
- Modify: `scripts/web/smoke_test.py` (`open_page`)
- Modify: `docs/developer/web.md`

- [ ] **Step 1: Add the check.** `open_page` records every request whose host is `accounts.google.com`; after `yield page`, if the test itself passed, `assert not google_requests, "the page contacted Google: ..."`. All smoke tests share `open_page`, and none uses Drive.
- [ ] **Step 2: Watch it fail.** Build the bundle without the package dependency, serve it, run `test_fresh_first_run`. Expected: fails with the message above.
- [ ] **Step 3: Watch it pass.** Restore the dependency, rebuild, run it again. Expected: PASS. The S3 round trip needs CI's store and runs there.
- [ ] **Step 4: Update `web.md`:** when the browser contacts Google, which package does it, and the smoke's new check.
- [ ] **Step 5: Commit** `test(web): fail the smoke when a page contacts Google`.

### Task 5: Final checks

- [ ] `dart format .`, `flutter analyze` (whole repository), the three changed Dart test files. Expected: no changes, no issues, PASS.
- [ ] Screenshots of the two messages in the sign-in snackbar, for the PR.
