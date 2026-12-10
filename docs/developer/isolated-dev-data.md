# Running a dev build next to the release app

A dev build and an installed release of Submersion use the same folders by
default: the same settings file, the same secure-storage entries (sync and
account credentials), the same database and the same logs. A dev build with a
newer schema then migrates the release app's database, and with the release
app's sync credentials it can publish that newer schema to the diver's live
sync store under the release app's device identity. The release app cannot
read it back.

To stop that, every app-owned location can be moved under one folder.

## The default for dev builds

A **debug or profile build on macOS, Windows or Linux** keeps its data in a
`-dev` sibling of the release app's support folder, with no setup:

| Platform | Release app support folder | Dev build data folder |
| --- | --- | --- |
| Windows | `%APPDATA%\Submersion\submersion` | `%APPDATA%\Submersion\submersion-dev` |
| macOS | `~/Library/Application Support/app.submersion` (or the sandbox container) | the same path with `-dev` added |
| Linux | `~/.local/share/app.submersion` | the same path with `-dev` added |

So `flutter run -d windows` starts with an empty logbook, no sync account and
no stored credentials. Set up what you need in that dev data; the release app
does not see it.

Release builds, and debug builds on Android and iOS, are not changed: a phone
installs one app per application ID, so a dev build there replaces the
release app instead of running next to it.

## Choosing the folder: `SUBMERSION_DATA_DIR`

Set `SUBMERSION_DATA_DIR` to put the data in a folder you choose, for example
one folder per worktree. It works for every build mode and platform.

```powershell
$env:SUBMERSION_DATA_DIR = "$HOME\submersion-dev\my-branch"
flutter run -d windows
```

```bash
SUBMERSION_DATA_DIR=~/submersion-dev/my-branch flutter run -d macos
```

When the process environment does not reach the app (a mobile device, a
build you start from the OS), compile the folder in instead:

```bash
flutter run --dart-define=SUBMERSION_DATA_DIR=/path/to/dev-data
```

The environment variable wins over the `--dart-define`.

## Using the live data on purpose

To run a dev build against the release app's data, as before, set
`SUBMERSION_LIVE_DATA=1` (as an environment variable or a `--dart-define`).
Close the release app first and make a backup: a newer schema migrates the
database, and the release app cannot open it afterwards.

## What moves

Under the chosen folder:

| Location | Folder |
| --- | --- |
| `getApplicationSupportDirectory()` (logs, local caches, sync state, the Windows secure-storage file) | `support/` |
| `getApplicationDocumentsDirectory()` (the database, backups, media) | `documents/` |
| `getTemporaryDirectory()` | `temp/` |
| `getApplicationCacheDirectory()` (map tiles, image cache) | `cache/` |
| `getLibraryDirectory()` (Apple platforms) | `library/` |
| Shared preferences | `shared_preferences.json` |

How each part is moved:

- **Folders.** `installDataIsolation()`
  (`lib/core/platform/data_isolation/`) replaces
  `PathProviderPlatform.instance` before anything else runs, so every
  `path_provider` call in the app and in plugins gets the isolated folder.
  The user's Downloads folder and Android external storage are not
  app-owned, so they are not moved.
- **Shared preferences.** The platform stores cannot be pointed at another
  folder (Windows and Linux resolve their own path; macOS and iOS use
  `NSUserDefaults`), so an isolated run uses a JSON file store instead.
- **Secure storage.** The macOS keychain and the Linux Secret Service are one
  store per user. An isolated run puts a prefix that names its folder before
  every key, so it cannot read or overwrite the release app's credentials.
  On Windows the encrypted file also moves with the support folder.
- **The Windows app-data migration** does not run: it moves the release
  app's folders.
- **MCP (agent access)** defaults to port 47832 instead of 47831, so both
  apps can serve MCP at the same time.

Every entry point calls `installDataIsolation()` first: `main()` (also for
pop-out windows, which are separate engines) and the background task
dispatcher. The log file names the folder in use at startup.

`SUBMERSION_DB_PATH` still works and still wins for the database file alone.

## What does not move

- **The macOS Google sign-in keychain item.** `google_sign_in` writes it
  itself and has no way to change the key. Do not sign in to Google Drive in a
  dev build on a Mac that also runs the release app with Google Drive sync.
- **OS-level registrations** that use the application ID, such as the URL
  scheme handler, notifications and the login item.
- **Anything you point the dev build at.** A sync store, backup folder or
  custom database folder you choose in the dev build is used as chosen. Do
  not connect a dev build to the sync store or the backup folder of your
  real logbook.
