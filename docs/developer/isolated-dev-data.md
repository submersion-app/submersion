# Running a dev build next to the release app

A dev build that shares the release app's data can migrate its database and
sync with its credentials. So a dev build keeps its data in its own folder.

```mermaid
flowchart TD
    A[App starts] --> B{SUBMERSION_DATA_DIR set?<br/>env, then --dart-define}
    B -- yes --> D[Use that folder]
    B -- no --> C{Debug or profile<br/>desktop build?}
    C -- no --> L[Normal locations]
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

## What moves

| Storage | Isolated location |
| --- | --- |
| `path_provider` support, documents, temp, cache, library | `support/`, `documents/`, `temp/`, `cache/`, `library/` |
| Database, backups, logs, caches | follow the folders above |
| Shared preferences | `shared_preferences.json` |
| Secure storage (keychain, Secret Service) | same store, keys prefixed `submersion-dev.` |
| MCP agent access | default port 47832, not 47831 |

The Windows app-data migration does not run. `SUBMERSION_DB_PATH` still
overrides the database file.

## What does not move

- The macOS Google sign-in keychain item (`google_sign_in` sets the key).
- OS registrations by application ID: URL scheme, notifications, login item.
- A sync store or backup folder you connect the dev build to. Never connect
  it to your real logbook's.
