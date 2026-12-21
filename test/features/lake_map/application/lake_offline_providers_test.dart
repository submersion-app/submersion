import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/data/lake_pack_source.dart';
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

/// Records the sweeps of stale lake grids.
class _Grids implements BathymetryRepository {
  final sweeps = <Set<String>>[];

  @override
  Future<void> clearStaleLakePackRows(Set<String> current) async =>
      sweeps.add(current);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A client that says whether the manifest came from the network.
class _Client extends LakePackClient {
  _Client() : super(client: MockClient((req) async => http.Response('', 500)));

  /// Whether the manifest in use was fetched from the network.
  bool live = true;

  @override
  bool fetchedLive(LakePackManifest manifest) => live;
}

/// A store whose folder cannot be read: no LakeDownloadException, just
/// the file system's own error.
class _Unreadable extends LakeOfflineStore {
  _Unreadable(super.root);

  @override
  Future<File> download(
    LakeWater water, {
    required LakePackManifest manifest,
    void Function(int received, int total)? onProgress,
    bool Function()? cancelled,
  }) async => throw const FileSystemException('permission denied');
}

void main() {
  late Directory temp;
  late _Grids grids;
  late LakeOfflineStore store;
  late LakeTileCache cache;
  late ProviderContainer container;
  late _Client client;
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
    grids = _Grids();
    client = _Client();
    final water = _water();
    container = ProviderContainer(
      overrides: [
        bathymetryRepositoryProvider.overrideWithValue(grids),
        lakePackClientProvider.overrideWithValue(client),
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
    // The archive and the manifest entry kept beside it for offline starts.
    final entry = Directory(p.join(temp.path, 'offline'))
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .single;
    expect(usage.offlineBytes, _data.length + entry.lengthSync());
  });

  test('a download or a removal drops grids of revisions no longer '
      'current', () async {
    // A grid read from an older offline copy is cached under that copy's
    // revision; once the current archive is here, or the copy is gone, it
    // must not keep serving.
    final water = _water();
    final current = LakePackSource.gridSourceIds(lakeManifest(waters: [water]));
    final downloads = container.read(lakeDownloadsProvider.notifier);
    expect(await downloads.download(water), isNull);
    expect(grids.sweeps, [current]);
    await downloads.remove(water);
    expect(grids.sweeps, [current, current]);
  });

  test('a manifest read from disk while offline sweeps no grids', () async {
    // It can be older than the revision the cached grids carry, which
    // would then look stale and be dropped while they cannot be read again.
    client.live = false;
    final water = _water();
    final downloads = container.read(lakeDownloadsProvider.notifier);
    expect(await downloads.download(water), isNull);
    await downloads.remove(water);
    expect(grids.sweeps, isEmpty);
  });

  test(
    'a download that fails in an unexpected way is still reported',
    () async {
      final broken = ProviderContainer(
        overrides: [
          bathymetryRepositoryProvider.overrideWithValue(grids),
          lakePackManifestProvider.overrideWith(
            (ref) async => lakeManifest(waters: [_water()]),
          ),
          lakeOfflineStoreProvider.overrideWith(
            (ref) async => _Unreadable(temp),
          ),
        ],
      );
      addTearDown(broken.dispose);
      final downloads = broken.read(lakeDownloadsProvider.notifier);
      expect(await downloads.download(_water()), LakeDownloadFailure.storage);
      expect(broken.read(lakeDownloadsProvider), isEmpty);
    },
  );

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
