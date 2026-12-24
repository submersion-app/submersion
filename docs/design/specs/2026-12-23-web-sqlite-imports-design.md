# SQLite imports in the web app

Issue #4165, first of two parts. The second is the view-only mode
(`2026-12-23-web-view-only-mode-design.md`). Follow-up from #4121.

Status: approved 2026-12-23. Revised the same day with the maintainer's choice
to keep raw data for MacDive dives too.

## Why

A diver who picks a Shearwater Cloud, MacDive, Diving Log or DiveMate
database in the web app is told that this device cannot import it. The same
file imports on every installed app. The browser already loads sqlite3.wasm,
and backup restore already reads whole database files with it.

## Goals

- All four databases are recognised and imported in a browser, through the
  same wizard and the same parsers as the installed apps.
- A dive whose profile the browser cannot decode is never silently poorer:
  the diver is told, and the data needed to decode it later is kept.

Non-goals: new source apps, a browser build of libdivecomputer, and any change
to how the installed apps import.

## How it works today

- `DeviceCapabilities.web` has `sqliteImport: false`, so `_detectFormat` in
  `universal_import_providers.dart` stops at "generic SQLite database".
- Every reader opens its file through `withTempSqliteCopy`
  (`sqlite_temp_copy.dart`), which writes a temporary file with `dart:io`.
- `readScratchImage` in `scratch_database_web.dart` opens a file's bytes from
  the page's memory.

## Approaches

1. **Give `withTempSqliteCopy` a browser version (chosen).** The four readers
   and their parsers do not change. The browser version calls
   `readScratchImage`.
2. **Load the import into drift's worker.** It would keep the work off the
   page's thread, but the readers take a synchronous database handle, which
   a worker cannot give them. All four would have to be rewritten.
3. **Convert on a server.** Rejected: the web app has no server, and a
   logbook would leave the browser.

## Design

- `sqlite_temp_copy.dart` becomes a conditional export with an `_io` version
  (today's code, unchanged) and a `_web` version. The signature stays the same.
- The browser version passes the bytes through `withRollbackJournal` first, as
  backup inspection does. A database saved in WAL mode cannot be opened from
  the browser's in-memory file system otherwise.
- `sqliteImport` is then true on every platform, so the flag goes, along with
  the browser-only wording it selected: `ImportFormatsText`,
  `_importSectionWithoutDatabases` and the four `...Web` strings.

### Profiles that need native code

Diving Log and DiveMate profiles are decoded in Dart and import in full.
Shearwater Cloud profiles, and the MacDive dives that hold only the dive
computer's raw download, are decoded by libdivecomputer, which a browser does
not have. The parsers already handle this: they import the dive without a
profile and show "Profiles not decoded on this device".

On its own that leaves a trap. The dive syncs to the diver's phone without a
profile. A Shearwater Cloud file is stored with its dives, so there each dive
could be resynced one at a time, but a MacDive library is not stored at all.
So when a profile is left out for this reason, the import keeps the raw log
and the computer's vendor, product and model on the dive's data source, the
fields a dive computer download fills. The diver can then use the existing
Re-parse dives tool on a phone or computer, and the notice says so.

A MacDive dive can hold both MacDive's own copy of the profile and the raw
download. The browser reads the first, which records no gas switches, so the
raw log is kept beside it (the maintainer's choice after review). A second
notice, "More dive computer data kept", names those dives. Re-parsing one
replaces MacDive's profile with the computer's and adds the gas switches;
values MacDive recorded stay. A log that does not decode, or does not fit the
dive, leaves the dive as it was. The cost is a larger library: the raw log of
every such dive is stored and synced.

Three findings from planning shape how:

- **Naming the computer.** Re-parse dives needs a vendor, product and model.
  Native builds read them from libdivecomputer's own list, which a browser
  cannot reach. The maintainer chose to ship a copy: a generated Dart file,
  written from libdivecomputer's descriptor table by a tool, with a test that
  fails when the two differ.
- **The name must match exactly.** The native lookup compares names letter by
  letter. The Shearwater importer spells two computers `NERD` and `NERD 2`
  where libdivecomputer has `Nerd` and `Nerd 2`, so their profiles fail to
  decode on every platform today. The spelling is corrected, which fixes the
  installed apps too.
- **Unpacking Shearwater logs.** The reader unzips a log with `dart:io`,
  which throws in a browser and would lose the log without a word. It moves
  to the app's own zlib wrapper, which has a browser version.

A computer that is not in the list keeps today's result on an installed app:
the dive imports without a profile and is counted as not decodable.

The raw log travels in the same source columns as a downloaded dive's, which
sync already carries.

## Limits

The browser holds the picked file and a second copy of it in memory while
reading. There is no size cap. The plan measures a database of 15,000 dives
and records the result in the PR.

## Testing

- Browser tests in `test/web/` import a small database of each kind, one of
  them in WAL mode, and compare the result with the native parser's.
- A unit test covers a Shearwater dive with no native decoder: its raw log,
  vendor, product and model are kept, and the notice appears once. The same
  for a MacDive dive with only a raw download, and for one that has MacDive's
  own profile as well, with its own notice.
- One test imports such a dive of each kind and re-parses it, checking the
  decoder is handed the kept bytes and names.
- The existing native import tests pass unchanged.

## Left to the builder

File names, how fixtures are generated, and the wording of the notice in each
language.
