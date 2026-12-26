# Original Quality for Server Videos Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let the diver watch and scan the original of an Immich or Synology shared album video, with a per-device default for each, and never fetch an original they did not ask for.

**Architecture:** One shared step (pure rules plus a size probe) answers which version of a server video applies. The player reads it when a video opens and falls back to the smaller copy. For scans, an original is downloaded by its own lane before anything enters the identification queue, so nothing waits behind it and a failed download has cleared nothing. A per-device record of run ids says which stored scans read an original.

**Tech Stack:** Flutter, Riverpod, `video_player`, `package:http`, SharedPreferences, `connectivity_plus` through `NetworkStatusService`.

**Spec:** `docs/design/specs/2026-12-25-original-quality-video-design.md` (issue #6158)

## Global Constraints

- "Play originals": Never (default), On Wi-Fi, Always. "Scan videos at": Smaller copy (default), Original. Both per device, never synced. No database schema change.
- No original is fetched by identifying on opening, a Find species run, a carried-on scan, share, export or the white-point picker.
- Immich smaller copy `/assets/<id>/video/playback`, original `/assets/<id>/original` (needs `asset.download`). Synology: the row's URL and `SynologyShareLink.originalFor`.
- Keys and share cookies go in request headers, never in a log or a message.
- Sizes go through `formatBytes` in `lib/core/utils/byte_format.dart`. Every string is added to all 12 `lib/l10n/arb/app_*.arb` files, then `flutter gen-l10n`.
- Nothing new is shown in a browser.
- Colours, spacing and radii come from `docs/developer/ui-conventions.md`. No em-dashes, no emojis. Files stay under 800 lines (`media_identification_service.dart` is over already: add to its parts, not to it, beyond fields and constructor parameters).
- Run only the test files a task names, wrapped in `timeout 900`. Run `dart format .` before each commit.

## Review Focus

1. A key without `asset.download`, or a share with downloads off: no choice is offered, and "Always" still plays the video (Tasks 1, 4).
2. Swiping to another video while a switch or an original's download is under way: the late result is dropped and no player leaks (Task 5).
3. The disk fills part way through an original: partial file gone, earlier results intact, the diver told (Tasks 6, 9).
4. Another logbook opened while an original downloads for a scan: nothing is written to the new logbook (Task 9).
5. The video deleted or unlinked while its original downloads: the download ends and no scan starts (Task 9).

## File Structure

| File | Responsibility |
| --- | --- |
| `lib/features/media/domain/value_objects/video_version.dart` | `VideoVersion`, `PlayOriginals`, `VideoVersionSizes` |
| `lib/features/media/domain/services/video_version_rules.dart` | which version plays or is scanned (pure) |
| `lib/features/media/data/services/video_size_probe.dart` | the one-byte range request |
| `lib/features/media/presentation/providers/video_version_providers.dart` | server addresses, sizes, choice, open version |
| `lib/features/media/presentation/providers/video_quality_settings_providers.dart` | the two stored defaults, and whether to show them |
| `lib/features/media/presentation/widgets/video_quality_button.dart` | the Auto/Original menu |
| `lib/features/media/presentation/widgets/original_download_view.dart` | loading state for a downloading original |
| `lib/features/media/presentation/widgets/play_originals_tile.dart` | setting row |
| `lib/features/species_id/data/services/original_scan_record.dart` | run ids that read an original |
| `lib/features/species_id/data/services/original_scan_lane.dart` | downloads originals, one at a time, then asks for the scan |
| `lib/features/species_id/data/services/media_identification_original.dart` | part: the service's rules for originals |
| `lib/features/species_id/domain/services/analyse_choices.dart` | the menu's analyse items (pure) |
| `lib/features/species_id/presentation/providers/original_scan_providers.dart` | wiring for the record and the lane |
| `lib/features/species_id/presentation/widgets/analyse_original_flow.dart` | mobile data dialog and failure notice |
| `lib/features/species_id/presentation/widgets/scan_quality_section.dart` | setting row |

---

### Task 1: Version rules and the size probe

**Files:** Create the first three files above. Test: `test/features/media/domain/services/video_version_rules_test.dart`, `test/features/media/data/services/video_size_probe_test.dart`.

**Interfaces, produces:**

```dart
enum VideoVersion { smaller, original }
enum PlayOriginals { never, onWifi, always } // stored by .name
class VideoVersionSizes {
  const VideoVersionSizes({this.smaller, this.original, this.originalRefused = false});
  final int? smaller; final int? original; final bool originalRefused;
  bool get offersChoice; // false when refused, or both lengths known and equal
}
VideoVersion versionToPlay({required bool hasOriginal, required VideoVersion? chosen,
    required PlayOriginals setting, required NetworkKind? network});
bool asksBeforeScanningOriginal({required bool byDefault, required NetworkKind? network});
typedef SizeProbe = ({int? length, bool refused});
Future<SizeProbe> probeVideoSize(http.Client client, Uri url,
    {Map<String, String> headers = const {}, Duration timeout = const Duration(seconds: 10)});
```

- [ ] **Step 1: Failing rule tests.** A table: `never` gives smaller on every network; `onWifi` gives original only for `NetworkKind.unmetered` (null, cellular and offline give smaller); `always` gives original; `chosen` wins over each; `hasOriginal: false` always gives smaller. `asksBeforeScanningOriginal` is true only when `byDefault` and network is not `unmetered`. `offersChoice`: `(10, 10)` false, `(10, 20)` true, `(null, 20)` true, `(10, null)` true, refused false.
- [ ] **Step 2: Failing probe tests** with `MockClient.streaming`: the request carries `Range: bytes=0-0` and the given headers; 206 with `Content-Range: bytes 0-0/4080218931` gives that length; 200 with a content length gives it and cancels the body unread; 401, 403, 404 give `refused`; 200 with `application/json` or `text/html` gives `refused` (Synology reports errors so); 500, a thrown `SocketException` and a timeout give `(length: null, refused: false)`; `bytes 0-0/*` gives a null length.
- [ ] **Step 3:** Run both files, expect failure; implement; run, expect pass.
- [ ] **Step 4: Commit** `feat(media): rules for which version of a server video applies`

### Task 2: The two stored defaults

**Files:** Create `video_quality_settings_providers.dart`. Modify `settings_providers.dart` (`SettingsKeys`), `lib/core/providers/root_overrides.dart`. Test: `test/core/providers/root_overrides_test.dart`, `test/features/media/presentation/providers/video_quality_settings_providers_test.dart`.

**Produces:** `SettingsKeys.playOriginals = 'play_originals'`, `SettingsKeys.scanVideosAtOriginal = 'scan_videos_at_original'`; `playOriginalsProvider` (`StateNotifierProvider<PlayOriginalsNotifier, PlayOriginals>`, `set(PlayOriginals)`), `scanAtOriginalProvider` (`StateNotifierProvider<ScanAtOriginalNotifier, bool>`, `set(bool)`), each with an `.unstored` constructor and `SerialPreferenceWrites`, as `BoxLimitNotifier`; `networkKindProvider` (`Provider<Future<NetworkKind?> Function()>`, null when the check throws); `serverVideosHereProvider` (`FutureProvider<bool>`).

- [ ] **Step 1: Failing tests.** Defaults are `never` and `false`; an unknown stored name reads as `never`; a set value is stored and read back through `rootProviderOverrides`. `serverVideosHereProvider` is true with a signed-in Immich account, true with an active subscription whose URL `SynologyShareLink` parses, false with neither, false in a browser, and follows `watchSubscriptionsChanges`.
- [ ] **Step 2:** Run, fail, implement, pass.
- [ ] **Step 3: Commit** `feat(media): per-device defaults for original quality`

### Task 3: Server addresses, sizes and the choice

**Files:** Create `video_version_providers.dart`. Modify `immich_api_client.dart` (add `Uri originalUri(String id)` and `originalDownload(String id)`, the `/original` twin of `playbackDownload`), `network_video_providers.dart` (remove `playVideoOriginalProvider`). Test: `video_version_providers_test.dart`, `network_video_providers_test.dart`, `immich_api_client_test.dart`.

**Consumes:** Tasks 1, 2. **Produces:**

```dart
typedef ServerVideo = ({Uri smaller, Uri original, Future<Map<String, String>> Function(Uri) headersFor});
Future<ServerVideo?> serverVideoOf(Ref ref, MediaItem item);      // null: not a server video, no original, or a browser
final videoVersionSizesProvider;   // FutureProvider.autoDispose.family<VideoVersionSizes?, MediaItem>
final chosenVideoVersionProvider;  // StateProvider.autoDispose.family<VideoVersion?, String>: by hand, this viewing
final openVideoVersionProvider;    // StateProvider.autoDispose.family<VideoVersion?, String>: what the player has open
Future<VideoVersion> playVersionOf(Ref ref, MediaItem item);
```

- [ ] **Step 1: Failing tests.** `serverVideoOf` for Immich with a key, without one, a photo, Lightroom, a Synology stream URL, one with `dl=0`, a plain network video, and a browser. Sizes are asked once per version per session (count requests over two reads with a dispose between), and an unknown length is asked again. `playVersionOf` with `never` and nothing chosen makes no network check and no request.
- [ ] **Step 2:** Run, fail, implement, pass.
- [ ] **Step 3: Commit** `feat(media): know both versions of a server video and their sizes`

### Task 4: Playing the wanted version

**Files:** Modify `immich_providers.dart`, `video_playback_providers.dart`, `resolved_asset_providers.dart`, `video_playback_opener.dart`, `network_video_cache.dart`. Test: `immich_providers_test.dart`, `video_playback_providers_test.dart`, `video_playback_opener_test.dart`, `network_video_cache_test.dart`.

**Produces:** `immichStreamPlayback(Ref, MediaItem, {required VideoVersion version})`; `VideoPlaybackOpener.playing` (`StreamCandidate?`); on `NetworkVideoCache`: `double? progressOf(Uri)`, `Stream<void> get changes`, `void cancel(Uri)`; `bool isOriginalCopy(Ref ref, MediaItem item, String path)` in `video_version_providers.dart`.

- [ ] **Step 1: Failing tests, Immich.** `original` gives candidates `[original, rendition]` at `/original` and `/video/playback`, both with the key header; `smaller` gives `[rendition]` alone. The opener reports `playing.tier` after opening, after the first candidate fails to open, and after a reopen that moved on.
- [ ] **Step 2: Failing tests, Synology.** `videoPlaybackProvider` with the original wanted downloads the original URL and gives its path; when that download fails it gives the conversion's path; it rebuilds when `chosenVideoVersionProvider` changes.
- [ ] **Step 3: Failing tests, no leak.** With "Always" set and nothing open, `resolvedFilePathProvider` gives the conversion and requests no original. With `openVideoVersionProvider` at original and the file cached, it gives the original.
- [ ] **Step 4: Failing tests, cache.** Progress runs 0 to 1 when the length is known and is null otherwise; `cancel` ends the download with null, leaves no `.part` file, and a later `fileFor` starts afresh; cancelling one URL leaves another running.
- [ ] **Step 5:** Run the four files, fail; implement (`offDeviceFilePath` reads `openVideoVersionProvider` in place of the removed provider); run, pass.
- [ ] **Step 6: Commit** `feat(media): play the original of a server video, falling back to the smaller copy`

### Task 5: The player's control

**Files:** Create `video_quality_button.dart`, `original_download_view.dart`. Modify `media_viewer_video_item.dart`, all arb files. Test: `test/features/media/presentation/widgets/video_quality_button_test.dart`, `test/features/media/presentation/pages/media_viewer_video_quality_test.dart` (harness: `video_viewer_test_harness.dart`), plus the existing `media_viewer_video_test.dart`.

**Strings:** `media_quality_auto` "Auto", `media_quality_autoHint` "Smaller copy from the server", `media_quality_original` "Original", `media_quality_tooltip` "Video quality", `media_quality_originalFailed` "The original could not be played", `media_quality_downloading` "Downloading original", `media_quality_downloadingPercent` "Downloading original, {percent}", `media_quality_playSmaller` "Play smaller copy". Remove `media_viewer_playOriginal`.

**Produces:** `VideoQualityButton({required VideoVersion playing, required int? originalBytes, required ValueChanged<VideoVersion> onPick})`; `OriginalDownloadView({required Uri url, required VoidCallback onPlaySmaller})`; in the page, `_switchVersion(VideoVersion)` and `_initializeVideo({Duration? at, bool play = false})`.

- [ ] **Step 1: Failing button tests.** Shows the version playing with a check in the menu; shows "3.8 GB" for 4080218931 bytes and no size for null; picking the version playing does nothing; no overflow at 320 px wide with text scale 2 and the German strings.
- [ ] **Step 2: Failing page tests.** The button shows where `offersChoice` is true, and not for equal sizes, a refused original, people tag mode, hidden controls or a neighbour page. Switching at 0:42 while playing opens the other version at 0:42 playing, with the viewer's volume; while paused it stays paused. An original picked by hand that fails shows the message once and "Auto"; one the default picked shows no message. A Synology original that downloads but will not open plays the conversion. The downloading view shows progress, and "Play smaller copy" cancels and plays the conversion.
- [ ] **Step 3: Failing swipe test (Review Focus 2).** Swipe on while the original opens: the late controller is released, and coming back plays the default again.
- [ ] **Step 4:** Run, fail, implement (seek before play; `markDiverMoved` on the new controller so a sighting does not move it; set `openVideoVersionProvider` once open, watched by the page to keep it alive), run, pass.
- [ ] **Step 5: Commit** `feat(media): switch a server video between Auto and Original`

### Task 6: Scan downloads by version

**Files:** Modify `scan_video_downloads.dart`, `scan_video_download_providers.dart`. Test: `scan_video_downloads_test.dart`, `immich_scan_video_reader_test.dart`.

**Produces:** on `ScanVideoDownloads`: constructor adds `bool Function(String mediaId)? inUse`; `Future<String?> fetchOriginal(String mediaId, Future<ScanVideoSource> Function() open, {String extension})`; `String? originalPathOf(String mediaId)`; `bool cancel(String mediaId, {required VideoVersion version})`; `double? originalProgressOf(String mediaId)`. `readerFor`, `progressOf` and `failedLast` keep meaning the smaller copy. Also `markOriginalReader(VideoFileReader)` and `bool readsOriginal(VideoFileReader)` in `original_scan_record.dart` (an `Expando<bool>`, so no signature changes); and `Future<ScanVideoSource> Function()? originalSourceOf(ServerVideo, http.Client)` for Synology.

- [ ] **Step 1: Failing tests.** An original is not answered with a smaller copy of the same media, nor the reverse. Two smaller copies and one original stay. An original `inUse` is not evicted by a newer one, and goes once it is not. Cancelling mid-body gives null and leaves no `.part` file. A sink that throws (Review Focus 3) does the same.
- [ ] **Step 2:** Run, fail, implement, pass.
- [ ] **Step 3: Commit** `feat(species-id): keep scan downloads by video and version`

### Task 7: The record, and the service's rules

**Files:** Create `original_scan_record.dart`, `media_identification_original.dart` (part). Modify `media_identification_service.dart` (constructor and fields), `media_identification_video.dart`, `media_identification_video_divers.dart`, `media_identification_run_lane.dart`, `media_identification_carry_on.dart`, `media_identification_readiness.dart`. Test: `test/features/species_id/data/original_scan_record_test.dart`, `test/features/species_id/data/media_identification_service_original_test.dart` (fixtures: `media_identification_service_fixtures.dart`), plus the existing `_video_`, `_carry_on_`, `_run_lane_`, `_fresh_`, `_revive_`, `_readiness_` and `_video_divers_` files.

**Produces:**

```dart
class OriginalScanRecord { // SharedPreferences string list 'species_id_original_runs'
  bool contains(String? runId);
  Future<void> started(String runId, {required bool original, String? replaces});
}
extension OriginalScans on MediaIdentificationService {
  void awaitOriginal(String mediaId);    // stops and withholds automatic scans of it
  void originalAbandoned(String mediaId);
  Future<void> requestOriginal(MediaItem item, {GeoPoint? location, required bool again,
      required bool onScreen, required Future<VideoFileReader?> Function(MediaItem) resolveVideo});
}
```

`request` gains `Future<VideoFileReader?> Function(MediaItem)? resolveVideo`. `_Job` gains `bool original`; one waiting or carried on keeps its resolver and its `fresh` when the viewer returns or leaves, since the default resolver would read the smaller copy.

**Rules,** where `ofOriginal = record.contains(run?.runId)`:

| Situation | What happens |
| --- | --- |
| Start over stored | record the new run id as original or not, by `readsOriginal(reader)`; drop the replaced id |
| Resume or divers-only pass, reader's version is not the run's | leave it, outcome `done`, rows untouched |
| Rescan, `ofOriginal`, not by hand | leave it |
| Request from a Find species run, `ofOriginal`, fresh or not | leave it; a carried-on scan it took over is handed back |
| Rename | as today |
| `requestOriginal` | fresh when a run exists and either `again` or not `ofOriginal`; otherwise ordinary |

- [ ] **Step 1: Failing record tests.** Survives a new instance; `replaces` drops the old id; a null id is never contained.
- [ ] **Step 2: Failing service tests,** one per table row, each asserting stored rows and which reader was read. Also: `awaitOriginal` stops a running automatic scan without carrying it on, and an automatic `request` then completes with nothing read until `originalAbandoned`; `requestOriginal(onScreen: false)` goes to the carry-on lane and waits for `BackgroundHolds`; leaving a running original scan carries on from the original; readiness counts an original scan as nothing to do.
- [ ] **Step 3:** Run the new files, fail; implement; run them and the listed existing files, pass.
- [ ] **Step 4: Commit** `feat(species-id): never mix the versions one scan reads`

### Task 8: Readers for each source

**Files:** Create `original_scan_providers.dart`. Modify `species_id_providers.dart` (`videoFileReaderProvider`, service wiring), `carry_on_providers.dart` (`onDeviceVideoPathOf`), `dive_species_run_providers.dart` (`runVideoFileOf`). Test: `species_id_providers_test.dart`, `stored_video_reader_test.dart`, `carry_on_providers_test.dart`, `immich_scan_video_reader_test.dart`.

**Produces:** `originalScanRecordProvider`; `Future<VideoFileReader?> smallerCopyReaderOf(Ref, MediaItem)` for "Analyse smaller copy" by name; `scannedFromOriginalProvider` (`FutureProvider.autoDispose.family<bool, String>`).

- [ ] **Step 1: Failing tests.** An automatic Synology scan reads the file the player holds, marked original when `isOriginalCopy`, with no download. An automatic Immich scan reads the smaller copy with "Scan videos at: Original" set. A stored-video reader for an original run gives the original from `ScanVideoDownloads` or `NetworkVideoCache`, else null, never the conversion. `smallerCopyReaderOf` gives the conversion while the player holds the original.
- [ ] **Step 2:** Run, fail, implement, pass.
- [ ] **Step 3: Commit** `feat(species-id): read the right version for each scan`

### Task 9: The original download lane

**Files:** Create `original_scan_lane.dart`; add its provider to `original_scan_providers.dart`. Test: `test/features/species_id/data/original_scan_lane_test.dart`.

**Produces:**

```dart
sealed class OriginalScanState {} // OriginalScanQueued, OriginalScanDownloading(double? progress), OriginalScanFailed
class OriginalScanLane extends StateNotifier<Map<String, OriginalScanState>> {
  Future<void> ask(MediaItem item, {GeoPoint? location, required bool again});
  void stop(String mediaId);
  bool Function(String mediaId) isOnScreen; // set by the viewer's trigger
}
final originalScanLaneProvider; // app-long StateNotifierProvider
```

- [ ] **Step 1: Failing tests** with fake downloads and a fake service: the second `ask` waits for the first; no third download starts while two originals wait for their scans; an original already in `NetworkVideoCache` is not downloaded; success calls `requestOriginal` with `onScreen` as reported then; failure and a full disk give `OriginalScanFailed`, call `originalAbandoned` and never `requestOriginal`; `stop` works both queued and downloading; asking again after a failure clears it.
- [ ] **Step 2: Failing tests, Review Focus 4 and 5.** The database generation moving, or the media row gone when the download ends, asks for no scan and removes the file. A row deleted mid-download cancels it.
- [ ] **Step 3:** Run, fail, implement, pass.
- [ ] **Step 4: Commit** `feat(species-id): download originals outside the scan queue`

### Task 10: The labels menu

**Files:** Create `analyse_choices.dart`, `analyse_original_flow.dart`. Modify `labels_menu.dart`, `labels_menu_model.dart`, `identification_trigger.dart` (reports what is on screen), all arb files. Test: `test/features/species_id/domain/analyse_choices_test.dart`, `labels_menu_model_test.dart`, `labels_menu_test.dart`, `labels_menu_notice_test.dart`.

**Strings:** `media_labels_analyseOriginal` "Analyse original", `media_labels_analyseSmaller` "Analyse smaller copy", `media_labels_stopOriginal` "Stop downloading original", `media_labels_statusOriginalWaiting` "Waiting to download original", `media_labels_originalFailed` "The original could not be downloaded", `media_labels_originalConfirmTitle` "Download the original?", `media_labels_originalConfirmBody` "You are not on Wi-Fi. The original is {size}.", `media_labels_originalConfirmBodyNoSize` "You are not on Wi-Fi, and the size of the original is not known."

**Produces:**

```dart
typedef AnalyseChoice = ({VideoVersion? version, bool enabled, int? bytes}); // null version: "Analyse"
({AnalyseChoice first, AnalyseChoice? second, bool stop}) analyseChoices({
  required bool offersChoice, required bool originalByDefault, required bool actionEnabled,
  required bool busy, required bool scanningOriginal, required OriginalScanState? original,
  required int? originalBytes, required bool originalHere});
```

- [ ] **Step 1: Failing choice tests:** both rows of the spec's menu table; no second item without a choice; "Analyse original" enabled during a scan of the smaller copy and disabled during one of the original; `stop` only while queued or downloading; no bytes when `originalHere`.
- [ ] **Step 2: Failing widget tests.** The size shows on the item. Analyse with the default at Original asks first when not on Wi-Fi, and each of the three answers does its thing; on Wi-Fi it does not ask; "Analyse original" by name never asks. The ring and status follow the lane. The failure notice shows only while the item is on screen, its action asks for the smaller copy, and later the menu's status line still says it failed. "Analyse smaller copy" over an original scan starts over. No overflow at 320 px with the German strings.
- [ ] **Step 3:** Run, fail, implement, pass.
- [ ] **Step 4: Commit** `feat(species-id): choose which version of a video to analyse`

### Task 11: The settings rows

**Files:** Create `play_originals_tile.dart`, `scan_quality_section.dart`. Modify `photos_videos_page.dart` (after the photo library row), `marine_life_identification_page.dart` (after `BoxLimitSection`, where `visionVideoRuns`), all arb files. Test: `play_originals_tile_test.dart`, `scan_quality_section_test.dart`, `photos_videos_page_test.dart`, `marine_life_identification_page_test.dart`.

**Strings:** `settings_playOriginals_title` "Play originals", `_description` "For videos from Immich and Synology shared albums. Originals can be several GB.", `_never` "Never", `_onWifi` "On Wi-Fi", `_always` "Always"; `settings_scanQuality_title` "Scan videos at", `_description` "For videos from Immich and Synology shared albums, when you tap Analyse. Automatic scans use the smaller copy.", `_smaller` "Smaller copy", `_original` "Original".

- [ ] **Step 1: Failing tests.** Hidden when `serverVideosHereProvider` is false; each option stores its value; laid out as `BoxLimitSection` (`LabelWithControl` and a dropdown) with no overflow at 320 px and text scale 2.
- [ ] **Step 2:** Run, fail, implement, pass.
- [ ] **Step 3: Commit** `feat(settings): defaults for playing and scanning originals`

### Task 12: Whole-feature check

- [ ] **Step 1:** `dart format .`, then `flutter analyze` over the whole repo: no issues. `git grep -n playVideoOriginalProvider` and `git grep -n media_viewer_playOriginal` find nothing in `lib` or `test`.
- [ ] **Step 2:** Run every test file this plan names, by path: all pass.
- [ ] **Step 3:** Walk the spec section by section against the diff and fix what is missing.
- [ ] **Step 4:** After screenshots: player button and menu, downloading view, labels menu in both defaults, the mobile data dialog, both settings rows. Phone and desktop width, light and dark for the pages that follow the theme.
