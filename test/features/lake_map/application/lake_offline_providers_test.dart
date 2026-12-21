import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

import '../presentation/lake_map_fixtures.dart';

final _data = Uint8List.fromList(List.generate(5000, (i) => i % 251));

LakeWater _water() {
  final base = lakeWater();
  return LakeWater(
    id: base.id,
    name: base.name,
    country: base.country,
    sourceId: base.sourceId,
    bbox: base.bbox,
    waterLevelM: base.waterLevelM,
    minZoom: base.minZoom,
    maxZoom: base.maxZoom,
    asset: LakePackAsset(
      url: Uri.parse('https://example.org/ch-test.pmtiles'),
      size: _data.length,
      sha256: sha256.convert(_data).toString(),
    ),
  );
}

void main() {
  late Directory temp;
  late LakeOfflineStore store;
  late LakeTileCache cache;
  late ProviderContainer container;
  var failNext = false;

  http.StreamedResponse serve(http.BaseRequest req) {
    if (failNext) {
      failNext = false;
      return http.StreamedResponse(const Stream.empty(), 500);
    }
    final m = RegExp(r'bytes=(\d+)-').firstMatch(req.headers['Range']!)!;
    final start = int.parse(m[1]!);
    // Several chunks, so the progress has steps to report.
    final body = _data.sublist(start);
    return http.StreamedResponse(
      Stream.fromIterable([
        for (var i = 0; i < body.length; i += 1000)
          body.sublist(i, (i + 1000).clamp(0, body.length)),
      ]),
      206,
    );
  }

  setUp(() async {
    failNext = false;
    temp = await Directory.systemTemp.createTemp('lake_offline_');
    store = LakeOfflineStore(
      Directory(p.join(temp.path, 'offline')),
      client: MockClient.streaming((req, _) async => serve(req)),
    );
    cache = LakeTileCache(Directory(p.join(temp.path, 'cache')));
    final water = _water();
    container = ProviderContainer(
      overrides: [
        lakePackManifestProvider.overrideWith(
          (ref) async => lakeManifest(waters: [water]),
        ),
        lakeOfflineStoreProvider.overrideWith((ref) async => store),
        lakeTileCacheProvider.overrideWith((ref) async => cache),
        lakeTileRepositoryProvider.overrideWith(
          (ref) async => LakeTileRepository(cache: cache, offline: store),
        ),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('a download makes the lake offline and counts its bytes', () async {
    final water = _water();
    final seen = <LakeDownloadProgress?>[];
    container.listen(
      lakeDownloadsProvider.select((s) => s[water.id]),
      (_, next) => seen.add(next),
    );
    expect(await container.read(lakeOfflineLakesProvider.future), isEmpty);

    final failure = await container
        .read(lakeDownloadsProvider.notifier)
        .download(water);

    expect(failure, isNull);
    expect(seen.whereType<LakeDownloadProgress>(), isNotEmpty);
    expect(seen.last, isNull, reason: 'the finished download is gone');
    expect(await container.read(lakeOfflineLakesProvider.future), {
      water.id: LakeOfflineState.current,
    });
    final usage = await container.read(lakeStorageUsageProvider.future);
    expect(usage.offlineBytes, _data.length);
  });

  test('the offline lakes let the manifest go with the last screen', () async {
    final sub = container.listen(lakeOfflineLakesProvider, (_, _) {});
    expect(await container.read(lakeOfflineLakesProvider.future), isEmpty);
    sub.close();
    await container.pump();
    expect(container.exists(lakeOfflineLakesProvider), isFalse);
  });

  test('a failed download reports why and leaves the lake online', () async {
    failNext = true;
    final water = _water();
    final failure = await container
        .read(lakeDownloadsProvider.notifier)
        .download(water);
    expect(failure, LakeDownloadFailure.httpStatus);
    expect(container.read(lakeDownloadsProvider), isEmpty);
    expect(await container.read(lakeOfflineLakesProvider.future), isEmpty);
  });

  test('a cancelled download stops at the next chunk', () async {
    final water = _water();
    final notifier = container.read(lakeDownloadsProvider.notifier);
    // Cancelled once it shows as running, as the cancel button would.
    container.listen(lakeDownloadsProvider.select((s) => s[water.id]), (
      _,
      next,
    ) {
      if (next != null) notifier.cancel(water.id);
    });
    expect(await notifier.download(water), LakeDownloadFailure.cancelled);
    expect(await container.read(lakeOfflineLakesProvider.future), isEmpty);
  });

  test('removing an offline lake deletes its copy', () async {
    final water = _water();
    final notifier = container.read(lakeDownloadsProvider.notifier);
    await notifier.download(water);
    await notifier.remove(water);
    expect(await container.read(lakeOfflineLakesProvider.future), isEmpty);
    final usage = await container.read(lakeStorageUsageProvider.future);
    expect(usage.offlineBytes, 0);
  });

  test('clearing the cache empties it', () async {
    final water = _water();
    await cache.put(water, 10, 1, 2, Uint8List.fromList([1, 2, 3]));
    expect(
      (await container.read(lakeStorageUsageProvider.future)).cacheBytes,
      3,
    );
    await container.read(lakeDownloadsProvider.notifier).clearCache();
    expect(
      (await container.read(lakeStorageUsageProvider.future)).cacheBytes,
      0,
    );
  });

  test('a copy of a water the manifest no longer has is removed', () async {
    final orphan = File(
      p.join(temp.path, 'offline', 'ch-renamed-${'c' * 12}.pmtiles'),
    );
    await orphan.create(recursive: true);
    await orphan.writeAsBytes([1, 2, 3]);
    expect(await container.read(lakeOfflineLakesProvider.future), isEmpty);
    expect(await orphan.exists(), isFalse);
  });

  test('a cleanup that cannot list the folder fails neither the download '
      'nor the list of offline lakes', () async {
    final water = _water();
    final failing = ProviderContainer(
      overrides: [
        lakePackManifestProvider.overrideWith(
          (ref) async => lakeManifest(waters: [water]),
        ),
        lakeOfflineStoreProvider.overrideWith(
          (ref) async => _Unlistable(
            Directory(p.join(temp.path, 'offline')),
            client: MockClient.streaming((req, _) async => serve(req)),
          ),
        ),
        lakeTileCacheProvider.overrideWith((ref) async => cache),
        lakeTileRepositoryProvider.overrideWith(
          (ref) async => LakeTileRepository(cache: cache),
        ),
      ],
    );
    addTearDown(failing.dispose);
    expect(
      await failing.read(lakeDownloadsProvider.notifier).download(water),
      isNull,
    );
    expect(await failing.read(lakeOfflineLakesProvider.future), {
      water.id: LakeOfflineState.current,
    });
  });

  test('progress reports a fraction of the total', () {
    expect(const LakeDownloadProgress(50, 200).fraction, 0.25);
    expect(const LakeDownloadProgress(5, 0).fraction, isNull);
  });

  test(
    'an older offline revision still serves the lake, as outdated',
    () async {
      final water = _water();
      // A finished archive of an earlier release of the same lake.
      final older = File(
        p.join(temp.path, 'offline', '${water.id}-${'b' * 12}.pmtiles'),
      );
      await older.create(recursive: true);
      await older.writeAsBytes([1, 2, 3]);
      // And an unrelated lake whose id starts the same.
      await File(
        p.join(temp.path, 'offline', '${water.id}-ober-${'c' * 12}.pmtiles'),
      ).writeAsBytes([4]);

      expect(await container.read(lakeOfflineLakesProvider.future), {
        water.id: LakeOfflineState.outdated,
      });
      expect((await store.anyFileFor(water))?.path, older.path);
      expect(await store.fileFor(water), isNull);

      // Updating replaces it with the current revision.
      await container.read(lakeDownloadsProvider.notifier).download(water);
      expect(await older.exists(), isFalse);
      container.invalidate(lakeOfflineLakesProvider);
      expect(await container.read(lakeOfflineLakesProvider.future), {
        water.id: LakeOfflineState.current,
      });
    },
  );

  group('outlines', () {
    final outlines = utf8.encode(
      jsonEncode({
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'id': 'ch-test',
            'properties': {'name': 'Testsee'},
            'geometry': {
              'type': 'Polygon',
              'coordinates': [
                [
                  [9.0, 47.0],
                  [9.1, 47.0],
                  [9.1, 47.1],
                  [9.0, 47.0],
                ],
              ],
            },
          },
        ],
      }),
    );
    final outlinesUrl = Uri.parse('https://example.org/outlines.geojson');

    LakePackManifest manifestWithOutlines(LakeWater water) =>
        lakeManifest(waters: [water]).copyWith(
          outlines: LakePackAsset(
            url: outlinesUrl,
            size: outlines.length,
            sha256: sha256.convert(outlines).toString(),
          ),
        );

    ({ProviderContainer container, LakePackClient client}) withOutlines(
      Future<http.Response> Function(http.Request) handler,
    ) {
      final water = _water();
      final client = LakePackClient(
        client: MockClient(handler),
        url: Uri.parse('https://example.org/manifest.json'),
        store: () async => Directory(p.join(temp.path, 'pack')),
      );
      final c = ProviderContainer(
        overrides: [
          lakePackManifestProvider.overrideWith(
            (ref) async => manifestWithOutlines(water),
          ),
          lakePackClientProvider.overrideWithValue(client),
          lakeOfflineStoreProvider.overrideWith((ref) async => store),
          lakeTileCacheProvider.overrideWith((ref) async => cache),
          lakeTileRepositoryProvider.overrideWith(
            (ref) async => LakeTileRepository(cache: cache, offline: store),
          ),
        ],
      );
      addTearDown(c.dispose);
      return (container: c, client: client);
    }

    test('a download keeps the lake outlines for use offline', () async {
      final (:container, :client) = withOutlines(
        (req) async => req.url == outlinesUrl
            ? http.Response.bytes(outlines, 200)
            : http.Response('', 404),
      );
      final water = _water();
      final failure = await container
          .read(lakeDownloadsProvider.notifier)
          .download(water);
      expect(failure, isNull);
      expect(await client.keepsOutlines(manifestWithOutlines(water)), isTrue);
      expect(await container.read(lakeOfflineLakesProvider.future), {
        water.id: LakeOfflineState.current,
      });
    });

    test('without the outlines the download fails and the lake stays '
        'online', () async {
      final (:container, client: _) = withOutlines(
        (req) async => throw http.ClientException('offline'),
      );
      final water = _water();
      final failure = await container
          .read(lakeDownloadsProvider.notifier)
          .download(water);
      expect(failure, LakeDownloadFailure.network);
      expect(await container.read(lakeOfflineLakesProvider.future), isEmpty);
      expect(await store.anyFileFor(water), isNull);
    });

    test('outlines that do not match the manifest fail the download', () async {
      final (:container, client: _) = withOutlines(
        (req) async => http.Response('{"type":"FeatureCollection"}', 200),
      );
      final failure = await container
          .read(lakeDownloadsProvider.notifier)
          .download(_water());
      expect(failure, LakeDownloadFailure.checksumMismatch);
    });

    test('outlines gone at the URL still let the download go on when a '
        'verified copy for the manifest is kept', () async {
      final water = _water();
      final (container: _, :client) = withOutlines(
        (req) async => req.url == outlinesUrl
            ? http.Response.bytes(outlines, 200)
            : http.Response('', 404),
      );
      // A first, online fetch keeps the outlines on disk.
      await client.fetchOutlines(manifestWithOutlines(water));
      final (container: later, client: _) = withOutlines(
        (req) async => http.Response('', 404),
      );
      final failure = await later
          .read(lakeDownloadsProvider.notifier)
          .download(water);
      expect(failure, isNull);
    });

    test('outlines the release no longer has fail as an HTTP error, not '
        'as a damaged file', () async {
      final (:container, client: _) = withOutlines(
        (req) async => http.Response('', 404),
      );
      final failure = await container
          .read(lakeDownloadsProvider.notifier)
          .download(_water());
      expect(failure, LakeDownloadFailure.httpStatus);
    });
  });

  test('a cache that cannot be cleared reports it', () async {
    final failing = ProviderContainer(
      overrides: [lakeTileCacheProvider.overrideWith((ref) async => _Busy())],
    );
    addTearDown(failing.dispose);
    expect(
      await failing.read(lakeDownloadsProvider.notifier).clearCache(),
      isFalse,
    );
  });
}

/// A cache whose files are in use.
class _Busy extends LakeTileCache {
  _Busy() : super(Directory.systemTemp);

  @override
  Future<void> clear() async =>
      throw const FileSystemException('in use', 'tile.webp');

  @override
  Future<int> sizeBytes() async => 0;
}

/// An offline store whose cleanups cannot list their folder.
class _Unlistable extends LakeOfflineStore {
  _Unlistable(super.root, {super.client});

  @override
  Future<void> removeOlderRevisions(LakeWater water) async =>
      throw const FileSystemException('cannot list', 'offline');

  @override
  Future<void> removeOrphans(Set<String> waterIds) async =>
      throw const FileSystemException('cannot list', 'offline');
}
