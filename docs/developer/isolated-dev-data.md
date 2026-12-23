# Running a dev build next to the release app

A dev build that shares the release app's data can migrate its database and
sync with its credentials. So a dev build keeps its data in its own folder.

```mermaid
flowchart TD
    A[App starts] --> R{Release build?}
    R -- yes --> L[Normal locations]
    R -- no --> B{SUBMERSION_DATA_DIR set?<br/>env, then --dart-define}
    B -- yes --> D[Use that folder]
    B -- no --> C{Desktop build?}
    C -- no --> L
    C -- yes --> E{SUBMERSION_LIVE_DATA=1?}
    E -- yes --> L
    E -- no --> F[Use the -dev folder<br/>next to the release folder]
```

The `-dev` folder is the release support folder with `-dev` added, for
example `%APPDATA%\Submersion\submersion-dev`.

```powershell
$env:SUBMERSION_DATA_DIR = "$HOME\submersion-dev\my-branch"
flutter run -d windows
```

A sandboxed macOS build can only write inside its container, so give it a
folder there, such as
`~/Library/Containers/app.submersion/Data/tmp/my-branch`. A leading `~` is
your home folder, also inside a `--dart-define`.

The folder must not hold the release app's data. `~` on Windows, or the
container's `Data` on macOS, does: its `Documents` is the `documents` a dev
build would use. Startup stops when the two would share a folder. It also
stops when the folder already has a `temp`, `documents`, `support`, `cache` or
`library` that no dev run made, since a dev run clears old files out of `temp`.

A release build ignores `SUBMERSION_DATA_DIR` and says so in the console,
so nothing outside a shipped app can move its data. To chase a bug that
only shows in release, use `flutter run --profile`: it is compiled the same
way and still isolates.

`SUBMERSION_LIVE_DATA` is on only for `1`, `true`, `yes` or `on`; any other
value keeps the dev folder.

If a dev build cannot set up its folder, it stops at startup and shows the
`DataIsolationException` in its window and the console. It never falls back
to the release app's data.

## Your real dives, safely

`SUBMERSION_SEED_FROM_LIVE=1` copies the release app's library into a dev
folder that has none yet, from its documents folder or the custom folder it
chose (through its bookmark on macOS, so a moved folder is still found).
Set it to a path instead to copy that database file; `0`, `false`, `no` or
`off` turn it off. Later runs leave the copy alone; delete it to copy again,
and the copy clears the old library's journal and key files first. While one
run copies, another one started on the same folder waits for it, with or
without the switch; a library that appears there all the same is kept. A
library on a share that does not answer within 10 seconds stops the start.

- A plain library is copied consistently, even while the release app is open.
  If it cannot be read, startup stops rather than copying a mixed state.
- An encrypted library is copied as it is, with its key file, and asks for
  its passphrase once, like a new device. Quit the release app first so the
  copy is not taken mid-write.
- Nothing else comes across: no settings, no keychain entries, no sync
  accounts. The copy cannot reach your sync store unless you connect it.
- A macOS debug build is sandboxed and reads only its container. The Mac app
  from GitHub Releases keeps its library outside, in `~/Documents/Submersion`,
  so quit that app, copy `submersion.db` into
  `~/Library/Containers/app.submersion/Data/tmp`, and set the variable to
  that file. Copy whichever of `submersion.db-wal`, `submersion.db-journal`
  and `submersion.keys` are beside it too: after a crash the first two hold
  the newest changes. `1` finds only a library in the container: a TestFlight
  app's, or one left by an earlier dev build.
- The copy gets a sync identity of its own on its first launch, so it never
  uploads as the release device.

`SUBMERSION_LIVE_DATA=1` runs on the release data itself, with everything
shared. Prefer the copy.

## What moves

| Storage | Isolated location |
| --- | --- |
| `path_provider` support, documents, temp, cache, library; `Directory.systemTemp` is `temp/` too | `support/`, `documents/`, `temp/`, `cache/`, `library/`; startup removes temp entries unchanged for 3 days, as the OS would |
| Database, backups, logs, caches | follow the folders above |
| Shared preferences | `shared_preferences.json`; a lock file keeps two runs on one folder from losing each other's changes |
| Secure storage (keychain, Secret Service, the Windows encrypted file) | every key prefixed `submersion-dev.` and a hash of the folder, the same through a link to it, so neither the release app's keys nor another folder's can be read, listed or deleted; the Windows file also moves with `support/` |
| MCP agent access | a port of the folder's own, 47832 to 48831, stored in its preferences |
| Google sign-in on macOS | not used: Drive signs in through the browser when the build has `GOOGLE_DRIVE_CLIENT_SECRET`, and otherwise says how |

Each redirect replaces the plugin's platform instance at startup, so no
Dart caller changes and new Dart code on the main isolate is covered without
knowing. Native code that finds its own folders or preferences is not, nor is
a worker isolate that asks for `Directory.systemTemp` (see below). The Windows
app-data migration does not run.

`SUBMERSION_DB_PATH` still overrides the database file, and a dev build can
still move to a folder you choose. Neither may name the release app's library,
on any screen that opens, moves or replaces one: the dev build would upgrade it
to its own schema, and its own preferences would make the release app take it
for a restored backup and reset its sync. The guard looks the release app's
library up again for each check, so moving it while the dev build is open is
noticed. On macOS it also follows that app's bookmark, and startup checks the
folder the dev build's own bookmark leads to before it reads the library. A
folder that does not answer within 10 seconds, such as one on a network share
that is down, is refused as well, since it may be that library.

## What does not move

- Native code that keeps its own storage. On macOS the dive computer
  plugin stores BLE access codes in `NSUserDefaults` (`BleIoStream.swift`),
  shared with the release app; they belong to the dive computer, not the
  logbook. The updaters (Sparkle and WinSparkle) keep their settings the
  same way. New native storage must take its location from Dart to be
  isolated.
- `Directory.systemTemp` in a worker isolate, which starts without the
  redirect. Pass the folder in from the main isolate.
- OS registrations by application ID. A cylinder passport link opens
  whichever copy the OS picks; no data crosses. Notifications are scheduled
  on phones only.
- A sync store or backup folder you connect the dev build to. Never connect
  it to your real logbook's.

## Checks

`integration_test/data_isolation_test.dart` checks every row of the table
with the real plugins: on Linux in CI's Integration Test job on every pull
request, on macOS in its macOS job, and on Windows in
`data-isolation-windows.yml`.
