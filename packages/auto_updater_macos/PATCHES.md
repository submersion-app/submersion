# Local patches to auto_updater_macos 1.0.0

Vendored from pub.dev (`auto_updater_macos` 1.0.0, MIT, see `LICENSE`) and
used through `dependency_overrides` in the app's pubspec, as
`auto_updater_windows` is. The package's `analysis_options.yaml` is left out
because it includes a lint package the app does not depend on, and the
package has no Dart code to analyze. Everything else is the published package
plus the patches below.

## Check for Updates waits out a background session

`-[SPUUpdater checkForUpdates]` returns without showing anything while an
update session is in progress (`canCheckForUpdates` is NO). The app downloads
updates automatically (`SUAutomaticallyUpdate`), so a background session can
last as long as the download, and Check for Updates chosen during it did
nothing at all (issue #5346).

`AutoUpdater.checkForUpdates()` now goes through `UserUpdateCheckGate`
(`macos/Classes/UserUpdateCheckGate.swift`). The gate checks at once when
Sparkle can take the request. Otherwise it holds the request and replays it
when a key-value observation of `canCheckForUpdates` reports a change and the
property reads YES. The replay runs on a later main-queue turn, because on one
of Sparkle's teardown paths `canCheckForUpdates` turns YES while
`sessionInProgress` is still YES, and `checkForUpdates` ignores a call made in
between. Background checks (`checkForUpdatesInBackground`) are unchanged.

## Routine aborts are not reported as errors

Sparkle ends every check that finds nothing with `updater:didAbortWithError:`
and `SUNoUpdateError`, after `updaterDidNotFindUpdate:error:` has already
reported it, and aborts with `SUInstallationCanceledError` when the user
cancels the install's authorization prompt. The plugin sent both on as an
`error` event, which the app now shows in its Settings updates card, so every
quiet check would have read as a failure. `AutoUpdater.isQuietAbort(_:)`
drops these two codes in `SUSparkleErrorDomain`; every other abort is still
sent.

When updating the package, re-apply these patches and keep the RunnerTests
cases `UserUpdateCheckGateTests` and `AutoUpdaterQuietAbortTests` passing.
