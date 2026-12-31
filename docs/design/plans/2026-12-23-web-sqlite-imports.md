# Web SQLite Imports Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Shearwater Cloud, MacDive, Diving Log and DiveMate databases import in a browser, and a dive the browser cannot decode keeps the raw log so it can be decoded later.

**Architecture:** `withTempSqliteCopy` gets a browser version that reads the file from the page's memory; readers and parsers stay as they are. When libdivecomputer is unreachable, the two mappers that need it put the raw log on the dive map, and the importer writes it to the source columns Re-parse dives reads. The computer's name comes from a generated copy of libdivecomputer's descriptor table.

**Tech Stack:** Flutter, Riverpod, drift 2.35, package:sqlite3 (native and wasm), package:archive behind `PlatformZlib`.

**Spec:** [2026-12-23-web-sqlite-imports-design.md](../specs/2026-12-23-web-sqlite-imports-design.md). Issue: #4165 (first of two PRs, `Refs #4165`), release v1.8.9.

## Global Constraints

- Installed apps import exactly as before, apart from the NERD spelling fix: a device that can decode keeps no raw log and still asks libdivecomputer for its list.
- No size cap on the picked file.
- No em-dashes, no emojis, no mention of any AI tool, in code, docs, commits or the PR.
- Every changed string is changed in all ARB files under `lib/l10n/arb/`.
- Run only the test files written or changed, by path. Never a folder.
- Files stay under 800 lines; a file already over that gains as little as possible.

## Review Focus

1. **A computer libdivecomputer does not know** (MacDive's "No Computer", an unlisted Shearwater): the dive imports, no raw log is stored under a guessed name, and the notice does not promise a re-parse. Task 2.
2. **A Shearwater log whose gzip trailer is zeroed**, which some real files have: still unpacked in a browser. Task 3.
3. **A database saved in WAL mode**, which macOS apps write by default: opens in a browser. Task 4.
4. **A file with a SQLite header and damaged contents:** a readable failure in the wizard, not a stuck page. Task 4.
5. **An installed app importing the same file:** profile decoded, no raw log added. Task 2.

## Files

| File | Responsibility |
| --- | --- |
| `tool/generate_dive_computer_models.dart` | Reads `descriptor.c`, writes the Dart copy |
| `lib/features/universal_import/data/services/dive_computer_models.generated.dart` | `kDiveComputerModels`, in libdivecomputer's order |
| `lib/features/universal_import/data/models/undecoded_dive_log.dart` | The raw log and computer carried on a dive map |
| `lib/features/universal_import/data/services/sqlite_temp_copy{,_io,_web}.dart` | Facade, today's code, browser version |
| `test/fixtures/sqlite_logbooks/` | Fixture rows and expectations with no `dart:io` or `dart:ffi`, shared by the native and browser tests |
| `test/web/imports/web_sqlite_imports_test.dart` | The browser proof |

---

### Task 1: The computer list

**Files:** create the tool, the generated file and `test/features/universal_import/data/services/dive_computer_models_test.dart`; modify `dive_computer_descriptor_index.dart`, `shearwater_filename_parser.dart`, `scripts/README.md`.

**Interfaces, produces:**
- `const List<(String vendor, String product, int model)> kDiveComputerModels`
- `DiveComputerDescriptorIndex.fromModels(Iterable<DiveComputerModel> models)`
- `static final DiveComputerDescriptorIndex DiveComputerDescriptorIndex.bundled`
- `List<(String, String, int)> readDiveComputerModels(String descriptorSource)` and `String renderDiveComputerModels(...)` in the tool

- [ ] **Step 1:** Write failing tests: the committed file equals `renderDiveComputerModels(readDiveComputerModels(<descriptor.c>))`, ignoring CRLF, with the reason naming the command to run; the reader's count equals the number of lines in `g_descriptors` that open an entry, so an entry in a new shape fails rather than vanishing; `bundled.resolve('Shearwater Teric').single` is `(Shearwater, Teric, 8)`; `bundled.resolve('No Computer')` is empty; every product `ShearwaterFilenameParser.vendorProduct` returns exists letter for letter in `kDiveComputerModels`.
- [ ] **Step 2:** Run the file. Expected: fails to compile.
- [ ] **Step 3:** Write the tool, generate the file, add the constructor and `bundled`; correct `NERD` and `NERD 2` to the products `Nerd` and `Nerd 2` (the map keys, which match Shearwater's file names, stay). Index the tool in `scripts/README.md`.
- [ ] **Step 4:** Run the file plus `dive_computer_descriptor_index_test.dart` and `shearwater_filename_parser_test.dart`. Expected: pass.
- [ ] **Step 5:** Commit `feat(universal-import): name dive computers without libdivecomputer`.

### Task 2: Keep the raw log

**Files:** create `undecoded_dive_log.dart` and `test/features/dive_import/data/services/uddf_entity_importer_undecoded_log_test.dart`; modify `shearwater_dive_mapper.dart`, `shearwater_cloud_parser.dart`, `macdive_dive_mapper.dart`, `uddf_entity_importer.dart`; extend the tests of the first three.

**Interfaces, produces:**
- `class UndecodedDiveLog { const UndecodedDiveLog({required DiveComputerModel computer, required Uint8List bytes}); static const mapKey = 'undecodedLog'; static UndecodedDiveLog? from(Object? value); }`
- `static Map<String, dynamic> ShearwaterDiveMapper.mapUndecodedDive(ShearwaterRawDive rawDive)`: the metadata map, plus the log when the computer is known

- [ ] **Step 1:** Write failing mapper tests. Shearwater with no channel: three Teric dives each carry vendor `Shearwater`, product `Teric`, model 8 and the unpacked bytes; the dive with no log carries nothing; a dive from an unknown model carries nothing and is reported as `profileUnreadable`, not counted in `profileUndecodableOnPlatform`. MacDive with a `MissingPluginException`: a raw-only dive carries the log after `ShearwaterRawDecompressor` ran; a dive with `ZSAMPLES` carries none; an unknown computer counts under `macdiveProfileUndecodable`. MacDive with a working decoder: no dive carries a log.
- [ ] **Step 2:** Run them. Expected: fail.
- [ ] **Step 3:** Implement. MacDive resolves against `DiveComputerDescriptorIndex.bundled` only when `ffiAvailable` is false, and keeps the first candidate.
- [ ] **Step 4:** Write failing importer tests: importing a map with an `UndecodedDiveLog` writes `rawData`, `descriptorVendor`, `descriptorProduct` and `descriptorModel` on the primary source beside today's fields, and leaves `rawFingerprint` null; a map without one writes nulls; `ReparseBatchService` over the imported Shearwater and MacDive dives calls its parser with exactly those values, and the dive ends with a profile.
- [ ] **Step 5:** Implement in the ordinary source-row write. Run all changed test files. Expected: pass.
- [ ] **Step 6:** Commit `feat(universal-import): keep the raw log of a dive this device cannot decode`.

### Task 3: Unpack Shearwater logs without dart:io

**Files:** modify `shearwater_db_reader.dart` and its test.

- [ ] **Step 1:** `_decompressDataBytes1` uses `PlatformZlib.gunzip`, then `PlatformZlib.inflateBounded(framing: ZlibFraming.raw)` for a bad trailer, bounded by `rawLogCeilingBytes` (64 MiB). Drop the `dart:io` import. The existing tests, including the zeroed trailer, are the native guard; Task 4 proves the browser.
- [ ] **Step 2:** Run `shearwater_db_reader_test.dart`. Expected: pass.
- [ ] **Step 3:** Commit with Task 4, which holds the test that fails without it.

### Task 4: Read the database in the page

**Files:** split `sqlite_temp_copy.dart`; create `test/fixtures/sqlite_logbooks/` and `test/web/imports/web_sqlite_imports_test.dart`; the existing fixture builders fill through the shared files.

**Interfaces, produces:** the same `withTempSqliteCopy<T>` signature on both platforms; per source, `void fill<Source>(CommonDatabase db)` and `void expect<Source>(ImportPayload payload)`.

- [ ] **Step 1:** Move the fixture rows to files that take a `CommonDatabase`. Write a native test that parses each and runs `expect<Source>`. Expected: pass, since native already works.
- [ ] **Step 2:** Write the browser test running the same parse and the same `expect<Source>` for all four, the MacDive one with its header set to WAL (bytes 18 and 19 are 2), a Shearwater log with a zeroed trailer, and a damaged file, which must throw. Run `scripts/web/compile_workers.sh`, then `flutter test --platform chrome test/web/imports/web_sqlite_imports_test.dart`. Expected: fails in `withTempSqliteCopy`.
- [ ] **Step 3:** Implement the split. The web version is `readScratchImage(withRollbackJournal(bytes), body)` with the same "body must not be async" assertion.
- [ ] **Step 4:** Run both files. Expected: pass.
- [ ] **Step 5:** Commit `feat(universal-import): read other apps' databases in a browser`.

### Task 5: Offer it, and say what was kept

**Files:** delete `import_formats_text.dart` and its test; modify `device_capabilities_{model,io}.dart`, `universal_import_providers.dart`, `transfer_list_content.dart`, `transfer_page.dart`, `file_selection_step.dart`, every ARB file, `test/l10n/kept_english_values.dart` and the tests that name the flag or the `...Web` strings.

- [ ] **Step 1:** Change the tests first: with `DeviceCapabilities.web`, the Transfer list, the File Import card and the wizard show the same text as an installed app; a Shearwater file is detected as `shearwaterDb` with those capabilities; the notice names Re-parse dives.
- [ ] **Step 2:** Remove the flag, the class, `_importSectionWithoutDatabases` and the four `...Web` strings in every language. The notice body becomes: "This device could not decode the dive computer data in the file, so these dives were imported without depth profiles. The data was kept: to add the profiles, open Settings > Data > Data tools > Re-parse dives in Submersion on a phone or computer." Regenerate l10n.
- [ ] **Step 3:** Run the changed test files, `dart format .` and `flutter analyze`. Expected: pass.
- [ ] **Step 4:** Commit `feat(universal-import): offer database imports in the web app`.

### Task 6: Measure and open the PR

- [ ] **Step 1:** In the browser test runner, with a throwaway test that is not committed, import a generated Shearwater database of 15,000 dives; record file size, parse time and any failure for the PR.
- [ ] **Step 2:** After screenshots of the Transfer page, the wizard's file step and the notice. Open the PR with `Refs #4165`.
