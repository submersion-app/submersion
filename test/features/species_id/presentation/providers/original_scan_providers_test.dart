import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/services/network_credentials_service.dart';
import 'package:submersion/features/media/data/services/network_video_cache.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_playback_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_quality_settings_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_version_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/species_id/data/services/original_scan_record.dart';
import 'package:submersion/features/species_id/data/services/scan_video_downloads.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/presentation/providers/carry_on_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/dive_species_run_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/original_scan_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/scan_video_download_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

import '../../../../helpers/temp_dir.dart';
import '../../../../helpers/test_database.dart';

final _link = SynologyShareLink.tryParseShareLink(
  Uri.parse('https://nas.example.com:5001/mo/sharing/code1'),
)!;
final _smaller = _link.streamUri(id: 7, cacheKey: '7_1');
final _original = _link.originalUri(id: 7, cacheKey: '7_1');

class _Credentials extends Fake implements NetworkCredentialsService {
  @override
  Future<Map<String, String>?> headersFor(Uri uri) async => {'Cookie': 'sid=1'};
}

/// Hands a test the ref the reader functions take.
final _refProvider = Provider<Ref>((ref) => ref);

/// Which version of a server video each kind of scan reads (issue #6158),
/// on a Synology shared album's video.
void main() {
  late Directory dir;
  late List<Uri> asked;
  late NetworkVideoCache cache;
  late ScanVideoDownloads downloads;
  late OriginalScanRecord record;
  late ProviderContainer container;

  final item = MediaItem(
    id: 'm1',
    mediaType: MediaType.video,
    sourceType: MediaSourceType.manifestEntry,
    url: _smaller.toString(),
    takenAt: DateTime.utc(2026),
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    record = OriginalScanRecord(await SharedPreferences.getInstance());
    dir = await Directory.systemTemp.createTemp('original_scan_providers_');
    asked = [];
    final client = MockClient((request) async {
      asked.add(request.url);
      return http.Response.bytes(
        request.url == _original ? [1, 2, 3] : [9],
        200,
        headers: {'content-type': 'video/mp4'},
      );
    });
    cache = NetworkVideoCache(
      client: client,
      directory: () async => Directory(p.join(dir.path, 'videos')),
      headersFor: (_) async => null,
    );
    downloads = ScanVideoDownloads(root: () async => p.join(dir.path, 'scans'));
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        deviceCapabilitiesProvider.overrideWithValue(
          currentDeviceCapabilities(),
        ),
        networkVideoCacheProvider.overrideWithValue(cache),
        networkCredentialsServiceProvider.overrideWithValue(_Credentials()),
        httpClientProvider.overrideWithValue(client),
        mediaStoreRuntimeProvider.overrideWith((ref) async => null),
        scanVideoDownloadsProvider.overrideWithValue(downloads),
        originalScanRecordProvider.overrideWithValue(record),
        // Never what an automatic scan goes by.
        scanAtOriginalProvider.overrideWith(
          (ref) => ScanAtOriginalNotifier.unstored(true),
        ),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await downloads.dispose();
    await tearDownTestDatabase();
    await deleteTempDir(dir);
  });

  Ref ref() => container.read(_refProvider);

  Future<List<int>?> bytes(VideoFileReader? reader) async =>
      reader?.call((path) => File(path).readAsBytes());

  /// Plays [version] on screen, as the viewer does.
  Future<void> play(VideoVersion version) async {
    final page = container.listen(chosenVideoVersionProvider('m1'), (_, _) {});
    addTearDown(page.close);
    container.read(chosenVideoVersionProvider('m1').notifier).state = version;
    final open = container.listen(openVideoVersionProvider('m1'), (_, _) {});
    addTearDown(open.close);
    final held = container.listen(videoPlaybackProvider(item), (_, _) {});
    addTearDown(held.close);
    await container.read(videoPlaybackProvider(item).future);
    container.read(openVideoVersionProvider('m1').notifier).state = version;
  }

  Future<void> storeRun(String runId) => container
      .read(mediaIdentificationRepositoryProvider)
      .storeRun(
        MediaIdentificationRun(
          mediaId: 'm1',
          packVersion: '1',
          detectorId: 'det',
          classifierId: 'clf',
          analysedAt: DateTime.utc(2026),
          imageWidth: 0,
          imageHeight: 0,
          detectionCount: 0,
          scannedMs: 0,
          runId: runId,
        ),
        insert: const [],
        deleteIds: const [],
      );

  group('a scan nobody asked for reads the file the player holds', () {
    test('which is the smaller copy', () async {
      await play(VideoVersion.smaller);
      final reader = await container.read(videoFileReaderProvider(item).future);
      expect(await bytes(reader), [9]);
      expect(readsOriginal(reader!), isFalse);
      expect(asked, [_smaller]);
    });

    test('or the original, and says so', () async {
      await play(VideoVersion.original);
      final reader = await container.read(videoFileReaderProvider(item).future);
      expect(await bytes(reader), [1, 2, 3]);
      expect(readsOriginal(reader!), isTrue);
      expect(asked, [_original]);
    });

    test('and so does a Find species run', () async {
      await play(VideoVersion.original);
      expect(readsOriginal((await runVideoFileOf(ref(), item))!), isTrue);
      expect(asked, [_original]);
    });
  });

  group('a scan of the original carried on', () {
    setUp(() async {
      await storeRun('r1');
      await record.started('r1', original: true);
    });

    test('reads the original its scan downloaded', () async {
      await downloads.fetchOriginal(
        'm1',
        () async => (bytes: Stream.value([5, 6]), length: 2, type: 'video/mp4'),
      );
      final reader = await storedVideoFileOf(ref(), item);
      expect(await bytes(reader), [5, 6]);
      expect(readsOriginal(reader!), isTrue);
    });

    test('or the one the player downloaded', () async {
      await cache.fileFor(_original);
      final reader = await storedVideoFileOf(ref(), item);
      expect(await bytes(reader), [1, 2, 3]);
      expect(readsOriginal(reader!), isTrue);
    });

    test('and nothing else: not the conversion, and no download', () async {
      await cache.fileFor(_smaller);
      asked.clear();
      expect(await storedVideoFileOf(ref(), item), isNull);
      expect(asked, isEmpty);
    });
  });

  test('a scan of the smaller copy carried on reads the smaller '
      'copy', () async {
    await storeRun('r1');
    await cache.fileFor(_original);
    await cache.fileFor(_smaller);
    final reader = await storedVideoFileOf(ref(), item);
    expect(await bytes(reader), [9]);
    expect(readsOriginal(reader!), isFalse);
  });

  group('the smaller copy picked by name', () {
    test('is read while the player holds the original', () async {
      await play(VideoVersion.original);
      final reader = await smallerCopyReaderOf(ref(), item);
      expect(await bytes(reader), [9]);
      expect(readsOriginal(reader!), isFalse);
      expect(asked, [_original, _smaller]);
    });

    test('is not downloaded again when it is here', () async {
      await cache.fileFor(_smaller);
      expect(await bytes(await smallerCopyReaderOf(ref(), item)), [9]);
      expect(asked, [_smaller]);
    });
  });

  test('a video is known as scanned from the original, and no longer once '
      'another scan takes its place', () async {
    final watched = container.listen(
      scannedFromOriginalProvider('m1'),
      (_, _) {},
    );
    addTearDown(watched.close);
    Future<bool> scanned() =>
        container.read(scannedFromOriginalProvider('m1').future);
    expect(await scanned(), isFalse);
    await record.started('r1', original: true);
    await storeRun('r1');
    await pumpEventQueue();
    expect(await scanned(), isTrue);
    await record.replaced('r1');
    await pumpEventQueue();
    expect(await scanned(), isFalse);
  });
}
