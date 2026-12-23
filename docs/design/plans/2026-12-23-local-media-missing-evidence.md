# Local media missing evidence Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A local photo or video is marked missing only when its file is
confirmed gone, and a cached thumbnail stays up in every other case.

**Architecture:** A pure classifier turns an error into a `LocalFailure`. A
`MissingFileCheck` confirms "no such file" on shares and external drives.
`LocalFileResolver` combines the path's and the bookmark's evidence into one
`UnavailableKind`. Native handlers send error facts and gain a check that opens
without reading.

**Tech Stack:** Flutter, Riverpod, Swift (macOS, iOS), Kotlin (Android).

**Spec:** `docs/design/specs/2026-12-23-local-media-missing-evidence-design.md`
**Issue:** 5589 (the PR says `Refs #5589`).

**Changed in review:** a folder's answer is shared by the files waiting on it and
never kept (`SingleFlight`, so there is no `expiring_memo.dart`), and Android
does not believe the media library while a memory card is out. The spec has the
rules as built.

## Global Constraints

- "No such file": errno 2 or 20 (macOS, iOS, Linux, Android), 2 or 3 (Windows),
  Cocoa 4 or 260. An underlying POSIX code wins over the Cocoa code.
- "Denied": errno 1 or 13, Windows 5, Cocoa 257, and the channel codes
  `ACCESS_DENIED` and `PERMISSION_DENIED`. Everything else is "other".
- Decide on error codes, never on `PathNotFoundException`.
- The folder answer is kept for 5 s (`kVolumeProbeTtl`). A tile of a row marked
  missing waits at most 2 s (`kOrphanCheckWait`).
- New string, exactly: "No access to this file", in all 12 locales.
- No schema, sync or settings change. No file over 800 lines
  (`local_file_resolver.dart` is at 765).
- Run only the test files named here, by path. Paths in tests use `p.join`.
- Never launch a dev build for screenshots; use throwaway widget goldens.

## Review Focus

1. A photo from another device whose path means nothing here still says "From
   {device}" and still asks the media store (Task 4).
2. A file moved on a share, whose bookmark still finds it, is served with no
   folder check (Task 4).
3. A share that hangs in the middle of the folder check says "Still loading"
   and marks nothing (Task 4).
4. A whole deleted folder of photos on a healthy share is marked missing after
   one folder lookup, not one per photo (Task 2).
5. A deleted photo that sat at the top level of an external drive is still
   marked missing on macOS, where the root cannot be listed (Tasks 2 and 3).

---

### Task 1: Classify a local failure

**Files:**
- Create: `lib/features/media/data/services/local_failure.dart`
- Test: `test/features/media/data/services/local_failure_test.dart`

**Interfaces, produces:**

```dart
enum LocalFailure { noSuchFile, denied, other }

/// What a failed bookmark read says about where the file was.
class BookmarkPlace {
  const BookmarkPlace({this.path, this.volumePath, this.internal, this.local, this.mounted});
  final String? path;
  final String? volumePath;
  final bool? internal;
  final bool? local;
  final bool? mounted;
  /// `volumePath == '/'`, or internal and local when [isIOS].
  bool onSystemVolume({required bool isIOS});
}

LocalFailure localFailureOf(Object error, {bool? isWindows}); // default HostPlatform.isWindows
BookmarkPlace? bookmarkPlaceOf(Object error);
```

Both functions unwrap `BookmarkReadFailure.cause`. Channel details keys:
`domain`, `code`, `posixCode`, `path`, `volumePath`, `volumeIsInternal`,
`volumeIsLocal`, `volumeIsMounted`. Android sends code `NOT_FOUND` with
`deviceStorage`: true means `noSuchFile`, anything else means `other`.

- [ ] **Step 1: Write the failing table test.** One case per code in Global
  Constraints, plus: Windows 53 and 67 as `PathNotFoundException` are `other`;
  errno 5, 32, 57, 60, 64 and 70 are `other`; Cocoa 260 with `posixCode` 60 is
  `other`; `READ_FAILED` without details is `other`; a `FileSystemException`
  with no `osError` is `other`; `NOT_FOUND` with `deviceStorage` false is
  `other`; a wrapped `BookmarkReadFailure` gives the same answers.
- [ ] **Step 2:** `flutter test test/features/media/data/services/local_failure_test.dart`. Expect a compile failure.
- [ ] **Step 3:** Implement. Malformed or missing details never throw.
- [ ] **Step 4:** Run again. Expect PASS.
- [ ] **Step 5:** Commit `feat(media): classify local file failures by error code`.

### Task 2: Confirm that a file is missing

**Files:**
- Create: `lib/features/media/data/services/missing_file_check.dart`
- Create: `lib/features/media/data/services/expiring_memo.dart` (the memo now
  private to `volume_status.dart`, made generic; `VolumeStatus` uses it)
- Modify: `lib/features/media/data/services/volume_status.dart`
- Test: `test/features/media/data/services/missing_file_check_test.dart`;
  the existing `volume_status_test.dart` stays green unchanged

**Interfaces, produces:**

```dart
class MissingFileCheck {
  MissingFileCheck({
    required Future<bool> Function(String path) volumeOnline,
    Future<void> Function(String dir)? lookUpFolder, // Directory(dir).resolveSymbolicLinks()
    Future<bool> Function(String dir)? hasEntries,
    Duration ttl = const Duration(seconds: 5),
    DateTime Function()? clock,
    bool? isWindows,
  });

  /// notFound, volumeOffline or networkError. [root] null: system volume.
  Future<UnavailableKind> confirm(
    String path, {
    required String? root,
    bool? rootMounted,
    required Future<LocalFailure?> Function() again, // null when it opened
  });
}
```

Order: a null root is `notFound`. Otherwise folder, volume, second try. Walk up
from the parent while a lookup fails with `noSuchFile`; stop at `root`; any other
error means "did not answer". At `root`, require `rootMounted == true` or
`hasEntries`. Volume offline is `volumeOffline`; every other failed condition is
`networkError`.

- [ ] **Step 1: Write the failing tests:** parent answers gives `notFound`;
  parent gone and grandparent answers gives `notFound`; empty root gives
  `networkError`; root that cannot be listed gives `networkError`, and `notFound`
  with `rootMounted: true`; folder lookup errno 60 gives `networkError` and walks
  no further; volume offline gives `volumeOffline`; `again` answering null or
  `other` gives `networkError`; null root looks nothing up; 60 files in one
  folder, concurrently, make one lookup; a lookup 5 s later is made again.
- [ ] **Step 2:** Run the file. Expect a compile failure.
- [ ] **Step 3:** Implement, moving the memo first.
- [ ] **Step 4:** Run it with `volume_status_test.dart`. Expect PASS.
- [ ] **Step 5:** Commit `feat(media): confirm a missing file through its folder`.

### Task 3: Native facts and a check that does not read

**Files:**
- Modify: `macos/Runner/LocalMediaHandler.swift`, `ios/Runner/LocalMediaHandler.swift`
- Modify: `android/app/src/main/kotlin/app/submersion/LocalMediaHandler.kt`
- Modify: `lib/features/media/data/services/local_media_platform.dart`
- Test: `macos/RunnerTests/RunnerTests.swift`, `ios/RunnerTests/RunnerTests.swift`,
  `android/app/src/test/kotlin/app/submersion/DeviceStorageTest.kt`,
  `test/features/media/data/services/local_media_platform_test.dart`

**Interfaces, produces:**

```dart
/// Opens and closes the file without reading. Throws as readBookmarkBytes does.
Future<void> checkBookmark(Uint8List bookmarkBlob); // iOS, macOS
Future<void> checkUri(String uri);                  // Android
```

```swift
static func failureDetails(_ error: Error, blob: Data, refreshed: FlutterStandardTypedData?) -> [String: Any]
static func checkReadable(blob: Data) throws // .withoutMounting; FileHandle open and close
```

```kotlin
/** media, downloads, and externalstorage documents whose id starts "primary:" */
internal fun isDeviceStorage(authority: String?, documentId: String?): Boolean
```

- [ ] **Step 1: Swift tests:** a deleted file gives domain `NSCocoaErrorDomain`,
  code 4, its path and `volumePath` "/"; a mode 000 file gives a denied code
  from `checkReadable`; a readable file does not throw. Kotlin tests: media,
  downloads and `primary:DCIM/a.jpg` are true; `1A2B-3C4D:DCIM/a.jpg`, a Drive
  authority and null are false. Dart tests: both methods refuse the wrong host.
- [ ] **Step 2:** Run them and see them fail.
- [ ] **Step 3:** Implement. Both `READ_FAILED` replies of `readBookmarkBytes`
  carry the details; `mounted` comes from `mountedVolumeURLs` (macOS only).
  Android `readUriBytes` answers `NOT_FOUND` for `FileNotFoundException`;
  `checkUri` never opens a URI that is not device storage and answers
  `READ_FAILED` for it. Update the method lists in the class comments.
- [ ] **Step 4:** `dart run build_runner build --delete-conflicting-outputs`
  (mocks of `LocalMediaPlatform`), then the Dart test, the two Xcode runner test
  targets and `./gradlew :app:testDebugUnitTest --tests '*DeviceStorageTest'`.
  Expect PASS.
- [ ] **Step 5:** Commit `feat(media): report why a linked file did not read`.

### Task 4: One verdict in the resolver

**Files:**
- Create: `lib/features/media/data/resolvers/local_file_resolver_evidence.dart`
  (a `part`, as `local_file_resolver_cached_thumbnails.dart` is)
- Modify: `lib/features/media/data/resolvers/local_file_resolver.dart`
  (`_attributed`, `_resolveInner`, `_afterFailedUriRead`, `probe`, `verify`)
- Modify: `lib/features/media/domain/value_objects/media_source_data.dart`
  (`UnavailableData.deniedFile`, a `bool` defaulting to false)
- Test: create `test/features/media/data/resolvers/local_file_resolver_evidence_test.dart`;
  modify `local_file_resolver_test.dart`, `local_file_resolver_content_uri_test.dart`

**Interfaces:**
- Consumes: Tasks 1 to 3.
- Produces: constructor parameters `MissingFileCheck? missingCheck` and
  `Future<void> Function(String path)? openFile` (opens and closes).

Rules the tests pin:

- Open first, never `exists()` as evidence. Try the bookmark after any path
  failure except an offline volume. Confirm only once every pointer has failed,
  so a bookmark that works costs no folder check.
- The row is `notFound` only if every pointer tried is confirmed. Otherwise the
  first of `volumeOffline`, `accessDenied`, `networkError` among them. A
  bookmark missing from the keychain adds no evidence; with no path either, the
  answer stays `notFound`.
- `accessDenied` from a file carries `deniedFile: true`; from the photo library
  search it does not.
- `_attributed`: on a row imported elsewhere, `notFound`, `accessDenied` and
  `networkError` all become `fromOtherDevice`.
- `verify`: `networkError` is `transientError`; `accessDenied` is
  `transientError` when the row has a path, else `accessDenied`.
- `probe` stays null for a row only its bookmark could settle.

- [ ] **Step 1: Write the failing tests.** For each of bookmark errno 32, 60 and
  5, and path errno 60: `resolve` gives `networkError`, `verify` gives
  `transientError`. Path "no such file" with bookmark errno 60 gives
  `networkError`. Both "no such file" on the system drive give `notFound`. Both on
  a share whose folder answers give `notFound`; whose folder does not,
  `networkError`. A denied file gives `accessDenied` with `deniedFile`. A moved
  file served by its bookmark makes no folder lookup. A folder lookup that never
  completes gives `stillFetching`. A foreign row gives `fromOtherDevice` with its
  label for each kind. A video tile's stand-in and `probe` agree with `resolve`
  on every path case.
- [ ] **Step 2:** Run the new file. Expect FAIL.
- [ ] **Step 3:** Implement. Keep `local_file_resolver.dart` under 800 lines by
  putting the evidence code in the part file.
- [ ] **Step 4:** Update the two tests the spec changes on purpose: a plain
  Android `READ_FAILED` is `networkError` (add `NOT_FOUND` on device storage as
  `notFound`), and "missing file on a mounted volume stays notFound" injects a
  folder that answers. Run every `local_file_resolver_*_test.dart` by name.
  Expect PASS.
- [ ] **Step 5:** Commit `fix(media): mark a local file missing only on evidence`.

### Task 5: Rows already marked missing keep their thumbnail

**Files:**
- Modify: `lib/features/media/data/resolvers/local_file_resolver_cached_thumbnails.dart`
- Test: `local_file_resolver_thumbnail_cache_test.dart`,
  `local_file_resolver_video_poster_cache_test.dart`,
  `local_file_resolver_share_reads_test.dart` (all in
  `test/features/media/data/resolvers/`)

**Interfaces, consumes:** `probe`, `checkBookmark`, `checkUri`, `_originGate`,
`_onOriginChecked`. **Produces:** `const Duration kOrphanCheckWait` and the
constructor parameter `Duration orphanCheckWait`.

The check is `probe`, then the bookmark or URI check when `probe` is null, under
`_originGate`. Present: thumbnail, `originUntouched: false`. Missing: on Android
`resolve(item)`, which runs the library search; elsewhere `notFound`. Undecided
or no answer in time: thumbnail, `originUntouched: true`. A late answer goes to
`_onOriginChecked`.

- [ ] **Step 1: Write the failing tests,** for a photo and a video each: file
  back clears; confirmed gone is `notFound`; share offline, denied and errno 60
  each give the cached thumbnail marked untouched; a hanging check gives the
  thumbnail once `orphanCheckWait` passes and reports its late verdict; a
  bookmark-only photo makes zero whole-file reads in every case. An Android
  photo whose URI is gone is still recovered by the library search. Change the
  existing test of a stalled poster comparison from `stillFetching` to the
  cached poster.
- [ ] **Step 2:** Run the three files. Expect the new tests to FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the three files. Expect PASS.
- [ ] **Step 5:** Commit `fix(media): keep the thumbnail of a photo that cannot be checked`.

### Task 6: Placeholder text

**Files:**
- Modify: `lib/features/media/presentation/widgets/unavailable_media_placeholder.dart`
- Modify: all 12 `lib/l10n/arb/app_*.arb`, then `flutter gen-l10n`
- Test: `test/features/media/presentation/widgets/unavailable_media_placeholder_test.dart`

- [ ] **Step 1:** Render "before" goldens of the grid tile for a denied file and
  for a row marked missing on an offline share, outside the repository, from the
  commit before Task 4.
- [ ] **Step 2: Write the failing tests:** `accessDenied` with `deniedFile` shows
  "No access to this file" and `Icons.lock_outline`; without it, "No photo library
  access" as before.
- [ ] **Step 3:** Add `media_unavailablePlaceholder_fileAccessDenied` beside
  `media_unavailablePlaceholder_accessDenied` in every ARB, translated, then the
  widget case.
- [ ] **Step 4:** Run the widget test and the ARB guard test files by path.
  Expect PASS. Render the "after" goldens.
- [ ] **Step 5:** Commit `feat(media): say when a linked file refuses access`.

### Task 7: Check the whole change

- [ ] **Step 1:** `dart format .` and `flutter analyze`. Expect no issues.
- [ ] **Step 2:** On macOS, compile and run the native check against a disk image
  as in the design (ejected, then remounted with the file deleted). Expect
  `volumeIsMounted` false, then true with code 4.
- [ ] **Step 3:** Build the iOS and Android debug targets. Expect both to build.
