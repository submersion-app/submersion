# Sharing media from a browser: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Share on photos, videos and documents downloads them in the web app.

**Architecture:** `shareMediaItems` branches to a browser flow that finds each
item's copy in the media store. Photos and documents save from memory. An S3
video follows a signed link that carries its file name. Any other video is read
in pieces into the browser's private storage by the compute worker, then saved.

**Tech Stack:** Flutter web, Riverpod, `package:web`, `package:image`, the
compute worker, Playwright 1.52.

**Spec:** `docs/design/specs/2026-12-23-web-media-share-design.md`.
**Issue:** 4169.

## Probed on 2026-12-23 (Chromium 136, Firefox 137, WebKit 18.4)

- Clicking two signed links in a row loses the first in Firefox and WebKit, and
  an error answer replaces the app's page. A hidden frame avoids both, but
  Firefox blocks it under the site's isolation headers.
- Reading one byte of a link first, clicking an anchor, then waiting before the
  next delivers three of three in all engines, and shows a refused link as 403.
- A 200 MB file staged in private storage saves under its name in Chromium and
  Firefox. Playwright's WebKit refuses that storage here, so Safari is unproven.

## Global Constraints

- The installed apps' sharing does not change.
- No video is ever held whole in memory, and there is no in-memory fallback.
- Never read `colorEncoderProvider` in the browser flow (`Platform` throws).
- Pieces are 8 MiB. Links are followed at least 2 seconds apart, saves 200 ms.
- Staged files go 10 minutes after saving, or at a start once a day old.
- The compute worker's imports stay plain Dart (no `dart:ui`, no Flutter).
- New text in all 12 ARB files, then `flutter gen-l10n`.
- Run named test files only, never a folder. No em-dashes.

## Review Focus

- A read fails briefly three gigabytes into a video: that piece is retried, not
  the whole download (Task 6).
- One item of a selection cannot be read: the rest still download and the
  message counts the one left out (Task 7).
- Twenty photos at once: every one arrives, although browsers drop downloads
  started in a burst (Task 1).
- Names with spaces, quotes, `%` or Japanese letters arrive intact (Task 2).
- A second tab opens while a video is staged: its start-up sweep leaves the
  file alone (Task 4).

## Files

| File | Responsibility |
| --- | --- |
| `scripts/web/media_download_test.py`, `scripts/web/fixtures/media_download/` | Browser proof, run in CI |
| `lib/core/utils/content_disposition.dart` | The attachment header value |
| `lib/core/platform/browser_downloads.dart` (`_io`, `_web`) | Save bytes, follow a link, stage a file, sweep |
| `lib/core/platform/compute/*`, `web/compute_worker.dart` | Staging and JPEG jobs |
| `lib/features/media/data/services/corrected_jpeg.dart` | Pure pixels-to-JPEG step, shared with the installed apps |
| `lib/features/media/data/browser_share/share_version.dart` | Which stored copy, under which name |
| `lib/features/media/data/browser_share/staged_copy.dart` | Reads a store object into a staged file |
| `lib/features/media/presentation/helpers/browser_media_share.dart` | The flow and its messages |

---

### Task 1: Prove the browser side

**Files:** Create `scripts/web/media_download_test.py` and
`scripts/web/fixtures/media_download/{index.html,stage_worker.js}`. Modify
`.github/workflows/ci.yaml` (after the stream worker step) and
`scripts/README.md`.

- [ ] **Step 1:** Write the tests over `serve_bundle.make_server`, with a second
  local server on another origin standing in for the store (one second to
  answer, CORS open, `/file/<name>` as an attachment, `/denied/<name>` as 403):
  - `test_checked_links_all_arrive`: three links, three names, page still alive.
  - `test_a_refused_link_leaves_the_page`: the check reads 403, no navigation.
  - `test_a_burst_of_saves_all_arrive`: 20 blobs, 200 ms apart, 20 downloads.
  - `test_a_staged_file_saves`: 20 MiB written through a sync access handle in a
    worker saves as `GOPR 0012.MP4` at 20971520 bytes. WebKit uses a persistent
    context, and is marked `xfail` with the reason if CI's build refuses too.
  - `test_a_named_minio_link_downloads`: needs `MINIO_ENDPOINT`; boto3's
    `ResponseContentDisposition` names the file.
- [ ] **Step 2:** Run it locally per engine in parallel with `STREAM_BROWSERS`.
  Expected: PASS, with the MinIO test skipped and WebKit staging as above.
- [ ] **Step 3:** Serve the fixture and open it in the real Safari on this Mac.
  It stages and saves a 5 MB file, then posts the result to the local server.
  Expected: the file is in Downloads at the right size; delete it. **If Safari
  cannot save a staged file, stop and ask the maintainer.**
- [ ] **Step 4:** Add the CI step, writing `download.xml` and checking it with
  `check_junit_ran.py download`. Commit `test(web): prove media downloads in
  three browsers`.

### Task 2: S3 links that name their file

**Files:** Create `lib/core/utils/content_disposition.dart` and its test. Modify
`sigv4_signer.dart`, `s3_api_client.dart`, `media_streaming.dart`,
`s3_media_object_store.dart` and their existing tests.

**Produces:**
- `String attachmentDisposition(String fileName)`
- `SigV4Signer.presign(..., Map<String, String> responseParams = const {})`
- `S3ApiClient.presignGet(key, {required expiresIn, String? downloadName})`
- `abstract interface class NamedLinkStore { Future<Uri> namedLink(String key, {required String fileName}); }`,
  implemented by `S3MediaObjectStore`

- [ ] **Step 1:** Failing tests: `GOPR 0012.MP4` gives
  `attachment; filename="GOPR 0012.MP4"; filename*=UTF-8''GOPR%200012.MP4`.
  `"`, `\`, `%`, control and non-ASCII characters become `_` in `filename` and
  are percent-encoded in `filename*`. A presigned URL with a name carries
  `response-content-disposition`, and its signature differs from the unnamed
  one. The existing AWS example signature is unchanged.
- [ ] **Step 2:** Run, see them fail, implement, run again. Expected: PASS.
- [ ] **Step 3:** Commit `feat(media-store): name the file in an S3 link`.

### Task 3: Ranged reads from Dropbox

**Files:** Modify `dropbox_media_object_store.dart` and its test.

**Produces:** `DropboxMediaObjectStore implements RangeReadStore`, over
`DropboxApiClient.downloadRange`, with errors through `_map('get', key, e)`.

- [ ] **Step 1:** Failing tests: `readRange('k', start: 2, endInclusive: 4)`
  sends `Range: bytes=2-4` and returns those bytes; a missing file throws
  `MediaStoreErrorKind.notFound`; and in `video_playback_plan_test.dart` a
  Dropbox video still plays from its link, with no relay.
- [ ] **Step 2:** Implement, run both files. Expected: PASS.
- [ ] **Step 3:** Commit `feat(media-store): read a byte range from Dropbox`.

### Task 4: Staged downloads

**Files:** Create `lib/core/platform/browser_downloads.dart`, `_io.dart` and
`_web.dart`. Modify `compute_protocol.dart`, `compute_job_handlers.dart`,
`opfs_files_web.dart`, `web/compute_worker.dart`, `web_forget_device_service.dart`
and `startup_page.dart`. Test in `compute_job_handlers_test.dart`,
`web_forget_device_service_test.dart` and
`test/web/platform/browser_downloads_test.dart`.

**Produces:**

```dart
enum BrowserDownloadProblem { noStorage, noRoom, linkRefused }
class BrowserDownloadException implements Exception { final BrowserDownloadProblem problem; }
abstract interface class StagedDownload {
  Future<void> add(Uint8List bytes);
  Future<void> save({required String fileName, required String mimeType});
  Future<void> discard();
}
abstract interface class BrowserDownloads {
  Future<void> saveBytes(Uint8List bytes, {required String fileName, required String mimeType});
  Future<void> followLink(Uri url);
  Future<StagedDownload> stage({required int sizeBytes});
  Future<void> sweep();
}
BrowserDownloads createBrowserDownloads();
const String kStagedDownloadDirectory = 'submersion-download-tmp';
```

- Jobs `downloadCreate`, `downloadAppend` and `downloadClose` write through a
  second `OpfsFiles` in the handler (`downloads`), a `WebOpfsFiles` on that
  directory with no memory fallback. The page itself reads, lists and deletes.
- A refused create is `noStorage`. Too little of `quota - usage` before the
  start, or a `QuotaExceededError` during it, is `noRoom`. A link check that is
  neither 200 nor 206 is `linkRefused`.

- [ ] **Step 1:** Failing tests: the jobs write in order to the download set and
  never touch `files`; a refusing set surfaces its error; Forget this device
  removes both directories; in Chrome, stage, add twice and save gives a blob URL
  with both pieces and the type; `discard` removes the file; `sweep` keeps a
  fresh file and removes one a day old (injected clock).
- [ ] **Step 2:** Implement. The start-up page calls `sweep` in a browser beside
  `sweepLeftoverSyncTempFiles`, unawaited, and logs a failure.
- [ ] **Step 3:** Run the VM files, then `scripts/web/compile_workers.sh` and the
  one Chrome file. Expected: PASS.
- [ ] **Step 4:** Commit `feat(web): stage a large download on disk`.

### Task 5: Corrected JPEG in a browser

**Files:** Create `lib/features/media/data/services/corrected_jpeg.dart` and its
test. Modify `corrected_photo_encoder.dart` and the compute files.

**Produces:** `Uint8List correctedJpeg({required Uint8List rgba, required int
width, required int height, required List<double> matrix, img.ExifData? exif})`,
`ComputeJob.correctedJpeg`, and `encodeCorrectedPhoto` working in a browser.

- [ ] **Step 1:** Failing tests: a red 2x2 image with a channel-swapping matrix
  decodes blue; EXIF capture time survives and orientation is 1; the job returns
  the same bytes as the function.
- [ ] **Step 2:** Move the pixel step out of the encoder. In a browser, decode
  with `decodeWithFlutterCodec` and post the pixels to the job, taking EXIF from
  a JPEG source only. The installed apps keep `compute` and
  `TransferableTypedData`.
- [ ] **Step 3:** Run the new test and the existing encoder test. Expected: PASS.
- [ ] **Step 4:** Commit `feat(media): correct a shared photo in a browser`.

### Task 6: Find and copy the stored file

**Files:** Create `share_version.dart`, `staged_copy.dart` and their tests in
`test/features/media/data/browser_share/`.

**Produces:**

```dart
class ShareVersion { final String key; final String fileName; final String mimeType; final int? sizeBytes; }
Future<ShareVersion?> findShareVersion(MediaItem item, MediaObjectStore store);
Future<bool> copyToStage(RangeReadStore store, ShareVersion version, StagedDownload stage,
    {required ColorEncodeCancel cancel, void Function(double fraction)? onProgress,
     int pieceBytes = 8 * 1024 * 1024, Duration retryDelay = const Duration(seconds: 1)});
```

- [ ] **Step 1:** Failing tests for `findShareVersion`: the original under
  `shareFilename`; a HEIC with only the smaller copy as `IMG_1.jpg`,
  `image/jpeg`; a MOV with only the smaller copy as `GOPR0012.mp4`, `video/mp4`;
  a document never falls to a smaller copy; no hash or neither object gives null.
- [ ] **Step 2:** Failing tests for `copyToStage`: 20 bytes in pieces of 8 give
  three adds and a last fraction of 1.0; a short read carries on from where it
  ended; an empty read throws; a transient error is retried twice, then thrown;
  a `notFound` is not retried; Cancel during a read returns false at once and
  discards; any throw discards.
- [ ] **Step 3:** Implement, run both files. Expected: PASS.
- [ ] **Step 4:** Commit `feat(media): copy a stored video to the browser's disk`.

### Task 7: The browser share flow

**Files:** Create `browser_media_share.dart` and
`test/features/media/presentation/helpers/browser_media_share_test.dart`. Modify
`media_share_helper.dart` and the 12 ARB files.

**Produces:** `final browserDownloadsProvider`, and `Future<bool>
shareMediaItemsInBrowser(BuildContext, WidgetRef, List<MediaItem>)`, called by
`shareMediaItems` when `deviceCapabilitiesProvider` says `isBrowser`.

- Order: the demo guard; the colour question for videos where
  `videoMayNeedCorrection` (declined means nothing downloads, as on Linux); the
  dialog; then each item in turn.
- A corrected photo starts from `mediaBytesProvider`, any other photo or
  document from `getBytes` on its `ShareVersion`, and an item with no stored
  copy from `mediaBytesProvider`.
- A video uses `NamedLinkStore`, else `RangeReadStore`. The "Preparing video"
  dialog shows only for the second kind, and the spinner otherwise.
- Nothing downloaded: the first problem's message. Some: `media_overlayExport_done`.
- New strings: `media_share_browserNoStorage`, "This browser window can't store
  a video while it downloads. Try a normal (non-private) window." and
  `media_share_browserNoRoom`, "There isn't enough free browser storage to
  download this video."

- [ ] **Step 1:** Failing widget tests, with a fake `BrowserDownloads` and store:
  a gallery photo saves its store original; a corrected photo saves a `.jpg`; a
  failed correction saves the original; an S3 video follows one named link with
  no video dialog; a Drive video stages, shows a percentage and saves; Cancel
  saves nothing and shows no error; the colour question comes before any store
  call; one failure in three gives two saves and "Exported: 2. Skipped: 1."; both
  new messages; a photo that exists only elsewhere shows "Cannot share this
  photo"; demo mode is refused; and an installed app never enters this flow.
- [ ] **Step 2:** Implement, `flutter gen-l10n`, run the new file with
  `share_flow_test.dart` and `share_preparation_test.dart`. Expected: PASS.
- [ ] **Step 3:** Commit `feat(media): share media from a browser`.

### Task 8: Docs, whole-app check and screenshots

- [ ] **Step 1:** Update the `mediaStore` row of the web app spec, the download
  non-goal in the web video spec, and `web_hosting/HOSTING.md` (private windows).
- [ ] **Step 2:** `dart format .`, `flutter analyze`, and the changed test files.
- [ ] **Step 3:** In the built web app against a local stand-in store, share a
  photo and a video. Capture before (from `main`) and after, at phone and
  desktop widths, for the PR.
- [ ] **Step 4:** Commit `docs(media): sharing from a browser`.
