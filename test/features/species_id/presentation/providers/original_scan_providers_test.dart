import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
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
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/data/repositories/identification_embedding_repository.dart';
import 'package:submersion/features/species_id/data/services/identification_crop_store.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/original_scan_record.dart';
import 'package:submersion/features/species_id/data/services/scan_video_downloads.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/original_scan_state.dart';
import 'package:submersion/features/species_id/presentation/providers/carry_on_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/dive_species_run_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/original_scan_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/scan_video_download_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

import '../../../../helpers/temp_dir.dart';
import '../../../../helpers/test_database.dart';
import '../../../../helpers/wait_until.dart';
import '../../data/fake_vision_engine.dart';
import '../../data/media_identification_service_fixtures.dart';

final _link = SynologyShareLink.tryParseShareLink(
  Uri.parse('https://nas.example.com:5001/mo/sharing/code1'),
)!;
final _smaller = _link.streamUri(id: 7, cacheKey: '7_1');
final _original = _link.originalUri(id: 7, cacheKey: '7_1');

class _Credentials extends Fake implements NetworkCredentialsService {
  @override
  Future<Map<String, String>?> headersFor(Uri uri) async => {'Cookie': 'sid=1'};
}

/// A store with a pack installed.
class _PackStore extends SpeciesPackStore {
  _PackStore() : super(supportPath: () async => '/unused', engine: 'fake');

  final _loaded = pack();

  @override
  Future<InstalledPack?> installed() async => _loaded.pack;

  @override
  Future<LoadedPack> load(InstalledPack pack) async => _loaded;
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
  late List<Override> overrides;
  late ProviderContainer container;
  late MediaIdentificationService service;

  /// What the player's cache may hold.
  const maxBytes = 3;

  /// Holds the server's answers, when set.
  Future<void>? hold;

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
    hold = null;
    final client = MockClient((request) async {
      asked.add(request.url);
      await hold;
      return http.Response.bytes(
        request.url == _original ? [1, 2, 3] : [9],
        200,
        headers: {'content-type': 'video/mp4'},
      );
    });
    cache = NetworkVideoCache(
      client: client,
      maxBytes: maxBytes,
      directory: () async => Directory(p.join(dir.path, 'videos')),
      headersFor: (_) async => null,
    );
    downloads = ScanVideoDownloads(root: () async => p.join(dir.path, 'scans'));
    overrides = [
      deviceCapabilitiesProvider.overrideWithValue(currentDeviceCapabilities()),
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
    ];
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        // Read by the lane's tests only.
        mediaIdentificationServiceProvider.overrideWith((ref) => service),
        ...overrides,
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

    test('and is not held up by an original still downloading', () async {
      final answer = Completer<void>();
      hold = answer.future;
      final playing = play(VideoVersion.original);
      // Asked before the download began, and again while it runs.
      final early = container.read(videoFileReaderProvider(item).future);
      expect(await early.timeout(const Duration(seconds: 5)), isNull);
      await waitUntil(() async => cache.isDownloading(_original));
      final late = container.read(videoFileReaderProvider(item).future);
      expect(await late.timeout(const Duration(seconds: 5)), isNull);

      answer.complete();
      await playing;
      final reader = await container.read(videoFileReaderProvider(item).future);
      expect(await bytes(reader), [1, 2, 3]);
    });

    test('and so does a Find species run', () async {
      await play(VideoVersion.original);
      final reader = await runVideoFileOf(ref(), item);
      expect(await bytes(reader), [1, 2, 3]);
      expect(readsOriginal(reader!), isTrue);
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

  test('whether the original is here is answered with nobody else '
      'watching', () async {
    Future<bool> here() => container
        .read(originalHereProvider(item).future)
        .timeout(const Duration(seconds: 5));
    expect(await here(), isFalse);
    await cache.fileFor(_original);
    expect(await here(), isTrue);
  });

  test('an original that cannot be looked for is not here', () async {
    final unreachable = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        scanVideoDownloadsProvider.overrideWithValue(downloads),
        networkVideoCacheProvider.overrideWithValue(
          NetworkVideoCache(
            client: MockClient((_) async => http.Response('', 500)),
            directory: () async => throw const FileSystemException('no cache'),
            headersFor: (_) async => null,
          ),
        ),
      ],
    );
    addTearDown(unreachable.dispose);
    expect(await unreachable.read(originalHereProvider(item).future), isFalse);
  });

  group('the smaller copy picked by name', () {
    test('is read while the player holds the original', () async {
      await play(VideoVersion.original);
      final reader = await container.read(smallerCopyReaderProvider)(item);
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

  test('the smaller copy stays in the player\'s cache while it is '
      'scanned', () async {
    marineLifeIdEnabled = true;
    addTearDown(resetMarineLifeIdEnabled);
    await MediaRepository().createMedia(item);
    final engine = FakeEngine();
    final local = LocalCacheDatabase(NativeDatabase.memory());
    addTearDown(local.close);
    // With the app's own scan service.
    final app = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        visionEngineProvider.overrideWithValue(engine),
        speciesPackStoreProvider.overrideWithValue(_PackStore()),
        identificationEmbeddingRepositoryProvider.overrideWithValue(
          IdentificationEmbeddingRepository(database: local),
        ),
        identificationCropStoreProvider.overrideWithValue(
          IdentificationCropStore(supportPath: () async => dir.path),
        ),
        ...overrides,
      ],
    );
    addTearDown(app.dispose);
    final path = (await cache.fileFor(_smaller))!;
    await File(path).setLastModified(DateTime(2020));
    final gate = engine.videoGate = Completer<void>();
    final scanned = app
        .read(mediaIdentificationServiceProvider)
        .request(
          item,
          byHand: true,
          resolveVideo: app.read(smallerCopyReaderProvider),
        );
    await waitUntil(() async => engine.detectCalls.isNotEmpty);

    // The player's original arrives, past what its cache may hold.
    await cache.fileFor(_original);
    expect(File(path).existsSync(), isTrue);

    engine.videoGate = null;
    gate.complete();
    await scanned;
    final run = await app
        .read(mediaIdentificationRepositoryProvider)
        .runFor('m1');
    expect(run?.scanComplete, isTrue);
    await cache.fileFor(Uri.parse('https://nas.example.com/next.mp4'));
    expect(File(path).existsSync(), isFalse);
  });

  group('the lane', () {
    late FakeEngine engine;
    late List<String> events;

    setUp(() async {
      await MediaRepository().createMedia(item);
      engine = FakeEngine();
      events = [];
      final local = LocalCacheDatabase(NativeDatabase.memory());
      addTearDown(local.close);
      service = MediaIdentificationService(
        engine: engine,
        loadPack: () async => pack(),
        identifications: container.read(mediaIdentificationRepositoryProvider),
        embeddings: IdentificationEmbeddingRepository(database: local),
        crops: IdentificationCropStore(supportPath: () async => dir.path),
        resolveImage: (_) async => null,
        resolveVideo: (_) async {
          events.add('player');
          return null;
        },
        originalScans: record,
        taggedSpecies: (_) async => const [],
        enabled: () => true,
      );
      addTearDown(service.dispose);
    });

    Future<MediaIdentificationRun?> run() =>
        container.read(mediaIdentificationRepositoryProvider).runFor('m1');

    test('downloads the original with the share\'s cookie, and scans '
        'it', () async {
      container.read(originalScanLaneProvider.notifier).ask(item, again: false);
      expect(
        container.read(originalScanLaneProvider)['m1'],
        isA<OriginalScanQueued>(),
      );
      await waitUntil(() async => (await run())?.scanComplete ?? false);
      expect(asked, [_original]);
      expect(events, isEmpty);
      expect(record.contains((await run())?.runId), isTrue);
      expect(container.read(originalScanLaneProvider), isEmpty);
    });

    test('scans the one the player downloaded without another '
        'download', () async {
      await cache.fileFor(_original);
      asked.clear();
      container.read(originalScanLaneProvider.notifier).ask(item, again: false);
      await waitUntil(() async => (await run())?.scanComplete ?? false);
      expect(asked, isEmpty);
      expect(record.contains((await run())?.runId), isTrue);
    });

    test('waits for the one the player is downloading, and fetches no '
        'second', () async {
      final answer = Completer<void>();
      hold = answer.future;
      final playing = cache.fileFor(_original);
      await waitUntil(() async => asked.isNotEmpty);
      final scanned = container
          .read(originalScanLaneProvider.notifier)
          .ask(item, again: false);
      await pumpEventQueue();
      expect(asked, [_original]);

      answer.complete();
      await playing;
      await scanned;
      expect(asked, [_original]);
      final run = await container
          .read(mediaIdentificationRepositoryProvider)
          .runFor('m1');
      expect(record.contains(run?.runId), isTrue);
    });

    test('does not wait for the player\'s when an earlier scan left '
        'one', () async {
      await downloads.fetchOriginal(
        'm1',
        () async =>
            (bytes: Stream.value([1, 2, 3]), length: 3, type: 'video/mp4'),
      );
      final answer = Completer<void>();
      hold = answer.future;
      final playing = cache.fileFor(_original);
      await waitUntil(() async => asked.isNotEmpty);

      await container
          .read(originalScanLaneProvider.notifier)
          .ask(item, again: false)
          .timeout(const Duration(seconds: 10));
      expect((await run())?.scanComplete, isTrue);
      expect(cache.isDownloading(_original), isTrue);
      answer.complete();
      await playing;
    });

    test('fetches its own when the player gives up the one it waits '
        'for', () async {
      hold = Completer<void>().future;
      final playing = cache.fileFor(_original);
      await waitUntil(() async => asked.isNotEmpty);
      final scanned = container
          .read(originalScanLaneProvider.notifier)
          .ask(item, again: false);
      await pumpEventQueue();

      hold = Future.value();
      cache.cancel(_original);
      expect(await playing, isNull);
      await scanned;
      expect(asked, [_original, _original]);
      final run = await container
          .read(mediaIdentificationRepositoryProvider)
          .runFor('m1');
      expect(record.contains(run?.runId), isTrue);
    });

    test('can be stopped while it waits for the player\'s', () async {
      final answer = Completer<void>();
      hold = answer.future;
      final playing = cache.fileFor(_original);
      await waitUntil(() async => asked.isNotEmpty);
      final lane = container.read(originalScanLaneProvider.notifier);
      final scanned = lane.ask(item, again: false);
      await pumpEventQueue();
      lane.stop('m1');
      await scanned;
      expect(container.read(originalScanLaneProvider), isEmpty);
      // The player's own download goes on.
      expect(cache.isDownloading(_original), isTrue);
      answer.complete();
      expect(await playing, isNotNull);
      expect(service.isBusy('m1'), isFalse);
    });

    test('keeps the one the player downloaded until it is '
        'scanned', () async {
      final path = (await cache.fileFor(_original))!;
      final gate = engine.videoGate = Completer<void>();
      container.read(originalScanLaneProvider.notifier).ask(item, again: false);
      await waitUntil(() async => engine.detectCalls.isNotEmpty);
      // Another video played meanwhile, past what the cache may hold.
      await cache.fileFor(Uri.parse('https://nas.example.com/other.mp4'));
      expect(File(path).existsSync(), isTrue);

      engine.videoGate = null;
      gate.complete();
      await waitUntil(() async => !service.isBusy('m1'));
      await pumpEventQueue();
      await cache.fileFor(Uri.parse('https://nas.example.com/next.mp4'));
      expect(File(path).existsSync(), isFalse);
    });

    test('says so when no server has the video any more', () async {
      // Linked to a file on this device since: there is no version to pick.
      await container
          .read(originalScanLaneProvider.notifier)
          .ask(item.copyWith(localPath: '/videos/m1.mp4'), again: false);
      expect(
        container.read(originalScanLaneProvider)['m1'],
        isA<OriginalScanFailed>(),
      );
      expect(asked, isEmpty);
    });

    test('gives up its download when another logbook is opened', () async {
      final held = Completer<void>();
      hold = held.future;
      final scanned = container
          .read(originalScanLaneProvider.notifier)
          .ask(item, again: false);
      await waitUntil(() async => asked.isNotEmpty);
      final before = DatabaseService.instance.database;
      addTearDown(before.close);
      await setUpTestDatabase();
      await scanned.timeout(const Duration(seconds: 5));
      expect(container.read(originalScanLaneProvider), isEmpty);
      held.complete();
      await pumpEventQueue();
      expect(downloads.originalPathOf('m1'), isNull);
      expect(service.isBusy('m1'), isFalse);
    });

    test('gives up a video deleted while it downloads', () async {
      final held = Completer<void>();
      hold = held.future;
      container.read(originalScanLaneProvider.notifier).ask(item, again: false);
      await waitUntil(() async => asked.isNotEmpty);
      await MediaRepository().deleteMedia('m1');
      await waitUntil(
        () async => container.read(originalScanLaneProvider).isEmpty,
      );
      held.complete();
      await pumpEventQueue();
      expect(await run(), isNull);
    });
  });
}
