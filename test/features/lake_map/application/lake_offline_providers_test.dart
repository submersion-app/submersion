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
    final water = _water();
    container = ProviderContainer(
      overrides: [
        bathymetryRepositoryProvider.overrideWithValue(grids),
        lakePackManifestProvider.overrideWith(
          (ref) async => lakeManifest(waters: [water]),
        ),
        lakeCoverage(lakeManifest(waters: [water])),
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
    expect(await notifier.remove(water), isTrue);
    expect(await container.read(lakeOfflineLakesProvider.future), isEmpty);
    final usage = await container.read(lakeStorageUsageProvider.future);
    expect(usage.offlineBytes, 0);
  });

  test('a copy that cannot be removed is reported, and the rows still '
      'refresh', () async {
    final water = _water();
    final stuck = ProviderContainer(
      overrides: [
        bathymetryRepositoryProvider.overrideWithValue(grids),
        lakePackManifestProvider.overrideWith(
          (ref) async => lakeManifest(waters: [water]),
        ),
        lakeOfflineStoreProvider.overrideWith(
          (ref) async => _Stuck(Directory(p.join(temp.path, 'stuck'))),
        ),
        lakeTileRepositoryProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(stuck.dispose);
    var refreshed = 0;
    stuck.listen(lakeOfflineLakesProvider, (_, _) => refreshed++);
    await stuck.read(lakeOfflineLakesProvider.future);
    refreshed = 0;
    expect(
      await stuck.read(lakeDownloadsProvider.notifier).remove(water),
      isFalse,
    );
    await stuck.read(lakeOfflineLakesProvider.future);
    // The sweep and the refresh ran all the same.
    expect(grids.sweeps, hasLength(1));
    expect(refreshed, greaterThan(0));
  });

  test('without coverage the lakes on the device are still listed, and '
      'nothing is removed as unknown', () async {
    final water = _water();
    // Downloaded while the pack was known.
    expect(
      await container.read(lakeDownloadsProvider.notifier).download(water),
      isNull,
    );
    // A lake of another release, which a known pack would sweep.
    final other = File(
      p.join(temp.path, 'offline', 'ch-gone-${'d' * 12}.pmtiles'),
    );
    await other.writeAsBytes([1]);
    final forgotten = ProviderContainer(
      overrides: [
        lakePackManifestProvider.overrideWith((ref) async => null),
        lakeOfflineStoreProvider.overrideWith((ref) async => store),
      ],
    );
    addTearDown(forgotten.dispose);
    expect(
      (await forgotten.read(
        lakeOfflineListProvider.future,
      ))?.waters.map((w) => w.id),
      [water.id],
    );
    expect(await forgotten.read(lakeOfflineLakesProvider.future), {
      water.id: LakeOfflineState.current,
    });
    expect(await other.exists(), isTrue);
  });

  test('an unreachable pack still lists the lakes on the device', () async {
    final water = _water();
    ProviderContainer unreachable() {
      final c = ProviderContainer(
        overrides: [
          lakePackManifestProvider.overrideWith(
            (ref) async =>
                throw const LakePackException(LakePackFailure.network, 'x'),
          ),
          lakeOfflineStoreProvider.overrideWith((ref) async => store),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    // With nothing downloaded the failure shows, so the page offers Retry.
    await expectLater(
      unreachable().read(lakeOfflineListProvider.future),
      throwsA(anything),
    );
    await container.read(lakeDownloadsProvider.notifier).download(water);
    final offline = unreachable();
    expect((await offline.read(lakeOfflineListProvider.future))?.waters, [
      water,
    ]);
    expect(await offline.read(lakeOfflineLakesProvider.future), {
      water.id: LakeOfflineState.current,
    });
    expect(await offline.read(lakePartialDownloadsProvider.future), isEmpty);
  });

  test('the copy a view draws follows its download and removal', () async {
    final water = _water();
    final notifier = container.read(lakeDownloadsProvider.notifier);
    Future<LakeWater?> copy() async => (await container.read(
      offlineLakeCopyProvider(water.id).future,
    ))?.waters.single;
    expect(await copy(), isNull);
    await notifier.download(water);
    expect(await copy(), water);
    await notifier.remove(water);
    expect(await copy(), isNull);
  });

  test(
    'a corrected level outlasts the release that replaces the archive',
    () async {
      final water = _water();
      await container.read(lakeDownloadsProvider.notifier).download(water);
      Future<LakeWater?> copyUnder(LakeWater published) async {
        final c = ProviderContainer(
          overrides: [
            lakeCoverage(lakeManifest(waters: [published])),
            lakeOfflineStoreProvider.overrideWith((ref) async => store),
          ],
        );
        addTearDown(c.dispose);
        final copy = await c.read(offlineLakeCopyProvider(water.id).future);
        return copy?.waters.single;
      }

      final corrected = water.copyWith(waterLevelM: 401);
      expect(await copyUnder(corrected), corrected);
      final replaced = water.copyWith(
        waterLevelM: 402,
        asset: water.asset.copyWith(sha256: 'c' * 64),
      );
      expect(await copyUnder(replaced), corrected);
    },
  );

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
    'an older offline revision is listed as outdated until it is updated',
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

  test('an update and a removal drop the grids held in memory', () async {
    final water = _water();
    var base = 0, map = 0, patch = 0;
    final holding = ProviderContainer(
      overrides: [
        bathymetryRepositoryProvider.overrideWithValue(grids),
        lakePackManifestProvider.overrideWith(
          (ref) async => lakeManifest(waters: [water]),
        ),
        lakeOfflineStoreProvider.overrideWith((ref) async => store),
        lakeTileRepositoryProvider.overrideWith((ref) async => null),
        bathymetryGridProvider.overrideWith((ref, cell) async {
          base++;
          return null;
        }),
        mapBathymetryGridProvider.overrideWith((ref, cell) async {
          map++;
          return null;
        }),
        bathymetryPatchGridProvider.overrideWith((ref, request) async {
          patch++;
          return null;
        }),
      ],
    );
    addTearDown(holding.dispose);
    const cell = (lat: 47.05, lon: 9.05);
    const square = (lat: 47.05, lon: 9.05, spanMeters: 500.0, maxDim: 256);
    // What an open depth map and an open seascape hold.
    holding
      ..listen(bathymetryGridProvider(cell), (_, _) {})
      ..listen(mapBathymetryGridProvider(cell), (_, _) {})
      ..listen(bathymetryPatchGridProvider(square), (_, _) {});
    Future<(int, int, int)> builds() async {
      await holding.read(bathymetryGridProvider(cell).future);
      await holding.read(mapBathymetryGridProvider(cell).future);
      await holding.read(bathymetryPatchGridProvider(square).future);
      return (base, map, patch);
    }

    expect(await builds(), (1, 1, 1));
    final notifier = holding.read(lakeDownloadsProvider.notifier);
    expect(await notifier.download(water), isNull);
    expect(await builds(), (2, 2, 2));
    expect(await notifier.remove(water), isTrue);
    expect(await builds(), (3, 3, 3));
  });

  group('after a storage folder lookup that failed once', () {
    ProviderContainer failingOnce({bool forGood = false}) {
      var stores = 0, caches = 0;
      final c = ProviderContainer(
        overrides: [
          bathymetryRepositoryProvider.overrideWithValue(grids),
          lakePackManifestProvider.overrideWith(
            (ref) async => lakeManifest(waters: [_water()]),
          ),
          lakeOfflineStoreProvider.overrideWith((ref) async {
            if (forGood || stores++ == 0) throw Exception('no folder');
            return store;
          }),
          lakeTileCacheProvider.overrideWith((ref) async {
            if (forGood || caches++ == 0) throw Exception('no folder');
            return cache;
          }),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('a download opens the store again', () async {
      final c = failingOnce();
      await expectLater(
        c.read(lakeOfflineStoreProvider.future),
        throwsA(anything),
      );
      expect(
        await c.read(lakeDownloadsProvider.notifier).download(_water()),
        isNull,
      );
      expect(await store.fileFor(_water()), isNotNull);
    });

    test('a download says when there is still no folder', () async {
      final c = failingOnce(forGood: true);
      expect(
        await c.read(lakeDownloadsProvider.notifier).download(_water()),
        LakeDownloadFailure.storage,
      );
      expect(c.read(lakeDownloadsProvider), isEmpty);
    });

    test('the tile cache can be cleared again', () async {
      final c = failingOnce();
      final notifier = c.read(lakeDownloadsProvider.notifier);
      expect(await notifier.clearCache(), isFalse);
      expect(await notifier.clearCache(), isTrue);
    });

    test('a depth grid opens the tiles again', () async {
      final c = failingOnce();
      final reader = Provider(
        (ref) =>
            () => openLakeTileRepository(ref),
      );
      await expectLater(c.read(reader)(), throwsA(anything));
      // The cache answers now, the store fails for the first time.
      await expectLater(c.read(reader)(), throwsA(anything));
      final repository = await c.read(reader)();
      expect(repository, isNotNull);
      // An open repository is kept, not opened anew by each read.
      expect(await c.read(reader)(), same(repository));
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

  group('what is on the device, read against the coverage it already '
      'knows', () {
    late int asked;

    /// A container whose lake pack counts who asks for it.
    ProviderContainer counting({bool coverage = true}) {
      asked = 0;
      final manifest = lakeManifest(waters: [_water()]);
      final known = ProviderContainer(
        overrides: [
          bathymetryRepositoryProvider.overrideWithValue(grids),
          lakePackManifestProvider.overrideWith((ref) async {
            asked++;
            return manifest;
          }),
          lakeCoverage(coverage ? manifest : null),
          lakeOfflineStoreProvider.overrideWith((ref) async => store),
          lakeTileCacheProvider.overrideWith((ref) async => cache),
          lakeTileRepositoryProvider.overrideWith(
            (ref) async => LakeTileRepository(cache: cache, offline: store),
          ),
        ],
      );
      addTearDown(known.dispose);
      return known;
    }

    test('says which lakes are kept offline, without asking for the lake '
        'pack', () async {
      final water = _water();
      await store.download(water, manifest: lakeManifest(waters: [water]));
      final known = counting();

      expect(await known.read(lakeKnownOfflineLakesProvider.future), {
        water.id: LakeOfflineState.current,
      });
      expect(
        await known.read(lakeKnownPartialDownloadsProvider.future),
        isEmpty,
      );
      expect(asked, 0);
    });

    test('says which downloads stopped part way, without asking for the '
        'lake pack', () async {
      final water = _water();
      var chunks = 0;
      await expectLater(
        store.download(
          water,
          manifest: lakeManifest(waters: [water]),
          onProgress: (_, _) => chunks++,
          cancelled: () => chunks > 0,
        ),
        throwsA(isA<LakeDownloadException>()),
      );
      final known = counting();

      final partial = await known.read(
        lakeKnownPartialDownloadsProvider.future,
      );
      expect(partial.keys, [water.id]);
      expect(partial[water.id], greaterThan(0));
      expect(await known.read(lakeKnownOfflineLakesProvider.future), isEmpty);
      expect(asked, 0);
    });

    test('says nothing while no coverage is known, and still does not '
        'ask', () async {
      final water = _water();
      await store.download(water, manifest: lakeManifest(waters: [water]));
      final known = counting(coverage: false);

      expect(await known.read(lakeKnownOfflineLakesProvider.future), isEmpty);
      expect(
        await known.read(lakeKnownPartialDownloadsProvider.future),
        isEmpty,
      );
      expect(asked, 0);
    });

    test('is read again when a download or a removal ends', () async {
      final water = _water();
      final known = counting();
      // Watched, as a row on screen watches it.
      final sub = known.listen(lakeKnownOfflineLakesProvider, (_, _) {});
      addTearDown(sub.close);
      expect(await known.read(lakeKnownOfflineLakesProvider.future), isEmpty);
      final downloads = known.read(lakeDownloadsProvider.notifier);

      expect(await downloads.download(water), isNull);
      expect(await known.read(lakeKnownOfflineLakesProvider.future), {
        water.id: LakeOfflineState.current,
      });

      expect(await downloads.remove(water), isTrue);
      expect(await known.read(lakeKnownOfflineLakesProvider.future), isEmpty);
    });
  });
}

/// A store whose files are held open by another program.
class _Stuck extends LakeOfflineStore {
  _Stuck(super.root);

  @override
  Future<void> remove(LakeWater water) async =>
      throw const LakeDownloadException(LakeDownloadFailure.storage, 'in use');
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
