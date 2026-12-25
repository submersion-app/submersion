import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_source.dart';
import 'package:submersion/features/bathymetry/presentation/bathymetry_labels.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/lake_pack_source.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/data/tiles/range_source.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';

const _level = 400.0;

/// Terrarium PNG: the left half of every tile 30 m deep, the right half
/// 5 m above the water (shore).
Uint8List _tile() {
  final image = img.Image(width: 256, height: 256);
  for (var y = 0; y < 256; y++) {
    for (var x = 0; x < 256; x++) {
      final elevation = x < 128 ? _level - 30 : _level + 5;
      final v = elevation + 32768;
      image.setPixelRgb(
        x,
        y,
        v ~/ 256,
        v.floor() % 256,
        ((v - v.floor()) * 256).round(),
      );
    }
  }
  return img.encodePng(image);
}

class _Repo extends LakeTileRepository {
  _Repo({
    this.fail,
    Uint8List? bytes,
    this.olderAt,
    this.damaged = false,
    this.missingAt,
    this.served,
    this.servedLater,
    this.failOnOlder,
  }) : _bytes = bytes ?? _tile(),
       super(cache: LakeTileCache(Directory.systemTemp));

  Exception? fail;

  /// Tiles an outdated offline copy serves; the rest are current.
  final bool Function(int x, int y)? olderAt;

  /// Every other tile is damaged: bytes the decoder throws on.
  final bool damaged;

  /// Tiles the archive read does not have.
  final bool Function(int x, int y)? missingAt;

  /// The older copy the lake is read from.
  final LakeWater? served;

  /// What serves the lake once tiles were read, when that changed meanwhile;
  /// given the lookups made before.
  final LakeWater Function(int lookups)? servedLater;
  int _lookups = 0;

  /// What a read of any other archive than the current one ends with.
  final Exception? failOnOlder;

  /// The revisions tiles were asked of.
  final revisionsAsked = <String>{};

  /// The zoom levels asked for.
  final zooms = <int>{};
  int reads = 0;
  final Uint8List _bytes;

  static final older = 'b' * 12;

  /// The tiles dropped from the cache, as z/x/y.
  final forgotten = <String>[];

  @override
  Future<void> forget(LakeWater water, int z, int x, int y) async {
    forgotten.add('$z/$x/$y');
  }

  @override
  Future<LakeWater> servedAs(LakeWater water) async {
    final later = reads > 0 ? servedLater?.call(_lookups) : null;
    _lookups++;
    return later ?? served ?? water;
  }

  @override
  Future<LakeTileRead> tileWithRevision(
    LakeWater water,
    int z,
    int x,
    int y,
  ) async {
    reads++;
    zooms.add(z);
    revisionsAsked.add(water.asset.revision);
    if (fail != null) throw fail!;
    if (failOnOlder != null && water.asset.sha256 != _water().asset.sha256) {
      throw failOnOlder!;
    }
    final old = olderAt?.call(x, y) ?? false;
    if (missingAt?.call(x, y) ?? false) {
      return (bytes: null, revision: old ? older : water.asset.revision);
    }
    final bytes = damaged && (x + y).isOdd
        ? (Uint8List.fromList(_bytes)..fillRange(60, 200, 0xff))
        : _bytes;
    return (bytes: bytes, revision: old ? older : water.asset.revision);
  }
}

LakeWater _water({double level = _level}) => LakeWater(
  id: 'ch-test',
  name: 'Testsee',
  country: 'CH',
  sourceId: 'swissbathy3d',
  bbox: const LakeBbox(west: 9.0, south: 47.0, east: 9.1, north: 47.1),
  waterLevelM: level,
  minZoom: 10,
  maxZoom: 17,
  asset: LakePackAsset(
    url: Uri.parse('https://example.org/a.pmtiles'),
    size: 1,
    sha256: 'a' * 64,
  ),
);

LakeLocator _locator() => LakeLocator(
  manifest: LakePackManifest(
    schemaVersion: 0,
    release: 'v0',
    prototype: true,
    sources: [
      LakeSource(
        id: 'swissbathy3d',
        name: 'swissBATHY3D',
        attribution: '© swisstopo',
        license: 'OGD',
        url: Uri.parse('https://www.swisstopo.admin.ch'),
      ),
    ],
    waters: [_water()],
  ),
  outlines: [
    LakeOutline(
      waterId: 'ch-test',
      name: 'Testsee',
      polygons: [
        LakePolygon(
          outer: const [
            GeoPoint(47.0, 9.0),
            GeoPoint(47.0, 9.1),
            GeoPoint(47.1, 9.1),
            GeoPoint(47.1, 9.0),
            GeoPoint(47.0, 9.0),
          ],
        ),
      ],
    ),
  ],
);

void main() {
  const inLake = GeoPoint(47.05, 9.05);
  const outside = GeoPoint(46.5, 8.0);

  LakePackSource source({
    _Repo? repo,
    Object? locatorError,
    DateTime Function()? clock,
  }) => LakePackSource(
    locator: () async {
      if (locatorError != null) throw locatorError;
      return _locator();
    },
    tiles: () async => repo ?? _Repo(),
    clock: clock,
  );

  test('declines outside its lakes, names the survey inside', () async {
    expect(await source().probe(outside), isNull);
    final cap = await source().probe(inLake);
    expect(cap!.detail, 'swissBATHY3D');
    expect(cap.cellSizeMeters, lessThan(1.0)); // z17 at 47 N is about 0.8 m
  });

  test('without known coverage it declines instead of throwing', () async {
    // A throw would keep every resolve anywhere from being cached while the
    // pack is unknown. Declining is safe: a pack lake point's cache key
    // names its water, so a fallback cached now is never served for it
    // once the coverage is known (BathymetryRepository.keyFor).
    final s = source(locatorError: Exception('no coverage'));
    expect(await s.probe(inLake), isNull);
    expect(await s.probe(outside), isNull);
    await expectLater(
      s.fetch(inLake, spanMeters: 2000),
      throwsA(isA<BathymetryNoDataException>()),
    );
  });

  test('captions come from the known coverage', () {
    final previous = LakePackCoverage.locator;
    addTearDown(() => LakePackCoverage.locator = previous);
    final locator = _locator();
    LakePackCoverage.locator = LakeLocator(
      manifest: locator.manifest.copyWith(
        sources: [
          locator.manifest.sources.single.copyWith(
            id: 'newsurvey',
            name: 'New survey',
            attribution: '© Somebody',
          ),
        ],
      ),
      outlines: const [],
    );
    expect(
      bathymetrySourceDisplayName('lakepack:newsurvey:ch-test:x'),
      'New survey (© Somebody)',
    );
  });

  test('the grid id names the revision, reference level included', () {
    // A corrected level changes every depth even with the same archive.
    expect(
      LakePackSource.gridSourceId(_water()),
      isNot(LakePackSource.gridSourceId(_water(level: _level + 0.3))),
    );
    expect(
      LakePackSource.gridSourceId(_water()),
      startsWith('lakepack:swissbathy3d:ch-test:aaaaaaaaaaaa-'),
    );
  });

  test('a wide span takes a coarser zoom rather than many tiles', () async {
    final repo = _Repo();
    await source(repo: repo).fetch(inLake, spanMeters: 8000);
    expect(repo.reads, lessThanOrEqualTo(64));
  });

  test('fetches a depth grid: lake bed deep, shore unknown', () async {
    final grid = await source().fetch(inLake, spanMeters: 2000);
    expect(grid.sourceId, startsWith('lakepack:swissbathy3d:ch-test:'));
    expect(
      LakePackSource.gridSourceIds(_locator().manifest),
      contains(grid.sourceId),
    );
    expect(grid.rows, greaterThan(100));
    final depths = grid.depthsMeters.whereType<double>().toSet();
    expect(depths, {30.0});
    expect(grid.knownFraction, closeTo(0.5, 0.1)); // the shore half is land
    expect(grid.resolutionMeters, lessThan(2000 / 1024 * 1.5));
  });

  test('a grid read from an outdated offline copy, even in part, carries '
      'that copy\'s revision', () async {
    final current = LakePackSource.gridSourceIds(_locator().manifest);
    expect(
      (await source().fetch(inLake, spanMeters: 2000)).sourceId,
      isIn(current),
    );
    // Every tile from the older copy.
    final old = await source(
      repo: _Repo(olderAt: (_, _) => true),
    ).fetch(inLake, spanMeters: 2000);
    expect(old.sourceId, endsWith(':${_Repo.older}-$_level'));
    // So the stale sweep drops it once the current archive is read.
    expect(current, isNot(contains(old.sourceId)));
    // Some tiles cached from the current archive, some from the older copy.
    final mixed = await source(
      repo: _Repo(olderAt: (x, _) => x.isOdd),
    ).fetch(inLake, spanMeters: 2000);
    expect(mixed.sourceId, old.sourceId);
  });

  test('an older copy is asked for the zooms it has', () async {
    final older = _water().copyWith(maxZoom: 12, sourceId: 'oldsurvey');
    final repo = _Repo(
      olderAt: (_, _) => true,
      served: older.copyWith(
        asset: older.asset.copyWith(sha256: _Repo.older.padRight(64, 'b')),
      ),
    );
    final grid = await source(repo: repo).fetch(inLake, spanMeters: 2000);
    // The published release goes to zoom 17, which that archive lacks.
    expect(repo.zooms, {12});
    // And it names the survey that was read, not the published one.
    expect(grid.sourceId, startsWith('lakepack:oldsurvey:ch-test:'));
  });

  test('a lake with an older copy is read from that copy alone, and its '
      'depths count from the copy\'s water level', () async {
    final older = _water(level: _level + 2);
    final served = older.copyWith(
      asset: older.asset.copyWith(sha256: _Repo.older.padRight(64, 'b')),
    );
    Set<int> depthsOf(BathymetryGrid grid) => {
      for (final d in grid.depthsMeters) ?d?.round(),
    };

    final repo = _Repo(served: served);
    final grid = await source(repo: repo).fetch(inLake, spanMeters: 2000);
    expect(repo.revisionsAsked, {_Repo.older}, reason: 'no current tiles');
    expect(depthsOf(grid), {32});
    expect(grid.sourceId, endsWith(':${_Repo.older}-${_level + 2}'));
  });

  test('a copy updated or removed while its tiles are read starts the grid '
      'over with the archive then served', () async {
    // Failing instead would hand the site a coarser source, which is kept
    // for the session.
    final older = _water(level: _level + 2);
    final served = older.copyWith(
      asset: older.asset.copyWith(sha256: _Repo.older.padRight(64, 'b')),
    );
    for (final failOnOlder in [
      null,
      const RangeReadException('gone', status: 410, transient: false),
    ]) {
      final repo = _Repo(
        served: served,
        servedLater: (_) => _water(),
        failOnOlder: failOnOlder,
      );
      final grid = await source(repo: repo).fetch(inLake, spanMeters: 2000);
      expect(repo.revisionsAsked, {_Repo.older, _water().asset.revision});
      expect(grid.sourceId, LakePackSource.gridSourceId(_water()));
      expect({for (final d in grid.depthsMeters) ?d?.round()}, {30});
    }
  });

  test('a copy that keeps changing while it is read fails for now', () async {
    LakeWater copy(int i) => _water().copyWith(
      asset: _water().asset.copyWith(sha256: '$i'.padLeft(64, 'c')),
    );
    final repo = _Repo(served: copy(0), servedLater: (i) => copy(i));
    await expectLater(
      source(repo: repo).fetch(inLake, spanMeters: 2000),
      throwsA(
        isA<BathymetryFetchException>().having(
          (e) => e is BathymetryNoDataException,
          'is final',
          isFalse,
        ),
      ),
    );
  });

  test('an older copy without tiles in the span fails for now', () async {
    // As "no data" a coarser source would be cached for the lake under the
    // current revision and stay after the copy is updated.
    await expectLater(
      source(
        repo: _Repo(olderAt: (_, _) => true, missingAt: (_, _) => true),
      ).fetch(inLake, spanMeters: 2000),
      throwsA(isA<BathymetryFetchException>()),
    );
    // The current archive has the last word on its own tiles.
    await expectLater(
      source(
        repo: _Repo(missingAt: (_, _) => true),
      ).fetch(inLake, spanMeters: 2000),
      throwsA(isA<BathymetryNoDataException>()),
    );
  });

  test('a hole left by an older copy marks the grid as that copy\'s', () async {
    final grid = await source(
      repo: _Repo(olderAt: (x, _) => x.isOdd, missingAt: (x, _) => x.isOdd),
    ).fetch(inLake, spanMeters: 2000);
    expect(grid.sourceId, endsWith(':${_Repo.older}-$_level'));
  });

  test('the zoom follows the span', () {
    final s = source();
    final w = _water();
    expect(s.zoomFor(8000, 47, w), lessThan(s.zoomFor(1000, 47, w)));
    expect(s.zoomFor(10, 47, w), w.maxZoom);
    expect(s.zoomFor(1e7, 47, w), w.minZoom);
  });

  test('a cut-off tile fails the grid for now and is fetched again', () async {
    // Cut off in the middle of its image data: the decoder answers null.
    // Left as unknown cells, its holes passed for no data, and the grid
    // was cached as final with the bad bytes kept in the tile cache.
    final cut = _tile();
    final repo = _Repo(bytes: Uint8List.sublistView(cut, 0, 60));
    await expectLater(
      source(repo: repo).fetch(inLake, spanMeters: 2000),
      throwsA(isA<BathymetryFetchException>()),
    );
    expect(repo.forgotten, hasLength(repo.reads));
  });

  test('a damaged tile fails the grid for now and is fetched again', () async {
    // Bytes the decoder throws on, among good tiles: only those go.
    final repo = _Repo(damaged: true);
    await expectLater(
      source(repo: repo).fetch(inLake, spanMeters: 2000),
      throwsA(isA<BathymetryFetchException>()),
    );
    expect(repo.forgotten, isNotEmpty);
    expect(
      repo.forgotten.every((t) {
        final [_, x, y] = t.split('/').map(int.parse).toList();
        return (x + y).isOdd;
      }),
      isTrue,
    );
  });

  test('a tile still damaged when fetched again is left out', () async {
    // Bad in the archive itself (or in an offline copy, which is never
    // cached): failing every time, the lake never got its grid and the
    // tiles were downloaded again on every resolve.
    final repo = _Repo(damaged: true);
    final s = source(repo: repo);
    await expectLater(
      s.fetch(inLake, spanMeters: 2000),
      throwsA(isA<BathymetryFetchException>()),
    );
    final dropped = repo.forgotten.length;
    final grid = await s.fetch(inLake, spanMeters: 2000);
    expect(grid.knownFraction, greaterThan(0));
    expect(grid.knownFraction, lessThan(1));
    expect(repo.forgotten, hasLength(dropped)); // not dropped again
  });

  test('a cut-off tile still cut when fetched again is no data', () async {
    final cut = _tile();
    final s = source(repo: _Repo(bytes: Uint8List.sublistView(cut, 0, 60)));
    await expectLater(
      s.fetch(inLake, spanMeters: 2000),
      throwsA(isA<BathymetryFetchException>()),
    );
    final grid = await s.fetch(inLake, spanMeters: 2000);
    expect(grid.knownFraction, 0);
  });

  test('network failures are transient, not "no data"', () async {
    final s = source(repo: _Repo(fail: const RangeReadException('offline')));
    await expectLater(
      s.fetch(inLake, spanMeters: 2000),
      throwsA(
        isA<BathymetryFetchException>().having(
          (e) => e is BathymetryNoDataException,
          'no data',
          isFalse,
        ),
      ),
    );
  });

  group('a missing archive', () {
    const missing = RangeReadException(
      'HTTP 404',
      transient: false,
      status: 404,
    );
    final failsForNow = throwsA(
      isA<BathymetryFetchException>().having(
        (e) => e is BathymetryNoDataException,
        'no data',
        isFalse,
      ),
    );
    final noData = throwsA(isA<BathymetryNoDataException>());

    test('is a failure at first: a release being replaced answers that way '
        'for a few minutes, and a fallback cached then would stay', () async {
      var now = DateTime(2026);
      final repo = _Repo(fail: missing);
      final s = source(repo: repo, clock: () => now);
      await expectLater(s.fetch(inLake, spanMeters: 2000), failsForNow);
      now = now.add(const Duration(minutes: 5));
      await expectLater(s.fetch(inLake, spanMeters: 2000), failsForNow);
      // Back again: the wait starts over at the next time it is missing.
      repo.fail = null;
      expect((await s.fetch(inLake, spanMeters: 2000)).wetFraction, isPositive);
      repo.fail = missing;
      now = now.add(const Duration(minutes: 30));
      await expectLater(s.fetch(inLake, spanMeters: 2000), failsForNow);
    });

    test('that stays so is "no data", so the source behind it can be cached '
        'instead of every lookup retrying for good', () async {
      var now = DateTime(2026);
      final s = source(
        repo: _Repo(fail: missing),
        clock: () => now,
      );
      await expectLater(s.fetch(inLake, spanMeters: 2000), failsForNow);
      now = now.add(s.goneAfter);
      await expectLater(s.fetch(inLake, spanMeters: 2000), noData);
    });

    test('is "no data" at once when the server says it is gone', () async {
      final s = source(
        repo: _Repo(
          fail: const RangeReadException(
            'HTTP 410',
            transient: false,
            status: 410,
          ),
        ),
      );
      await expectLater(s.fetch(inLake, spanMeters: 2000), noData);
    });
  });

  test('a refused archive stays a failure: a fallback cached for it would '
      'outlast the refusal', () async {
    final s = source(
      repo: _Repo(
        fail: const RangeReadException(
          'HTTP 403',
          transient: false,
          status: 403,
        ),
      ),
    );
    await expectLater(
      s.fetch(inLake, spanMeters: 2000),
      throwsA(
        isA<BathymetryFetchException>().having(
          (e) => e is BathymetryNoDataException,
          'no data',
          isFalse,
        ),
      ),
    );
  });

  test('serves a square a lake crosses away from its centre', () async {
    // 2.3 km east of the east shore (9.1): the 8 km square reaches the lake,
    // a 500 m patch does not.
    const offShore = GeoPoint(47.05, 9.13);
    expect(await source().probe(offShore), isNotNull);
    final grid = await source().fetch(offShore, spanMeters: 8000);
    expect(grid.sourceId, startsWith('lakepack:swissbathy3d:ch-test:'));
    expect(grid.depthsMeters.whereType<double>(), isNotEmpty);
    await expectLater(
      source().fetch(offShore, spanMeters: 500),
      throwsA(isA<BathymetryNoDataException>()),
    );
  });

  test('outside its lakes a fetch is "no data"', () async {
    await expectLater(
      source().fetch(outside, spanMeters: 2000),
      throwsA(isA<BathymetryNoDataException>()),
    );
  });

  test('captions name the survey and its licence holder', () {
    expect(
      bathymetrySourceDisplayName('lakepack:swissbathy3d:ch-a:1'),
      contains('swisstopo'),
    );
    expect(
      bathymetrySourceDisplayName('lakepack:ktn-woerthersee:at-w:1'),
      contains('Kärnten'),
    );
    expect(bathymetrySourceDisplayName('lakepack:other:xx-y:1'), 'other');
  });
}
