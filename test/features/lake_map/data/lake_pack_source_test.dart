import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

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
  _Repo({this.fail}) : super(cache: LakeTileCache(Directory.systemTemp));

  final Exception? fail;
  int reads = 0;
  final Uint8List _bytes = _tile();

  @override
  Future<Uint8List?> tile(LakeWater water, int z, int x, int y) async {
    reads++;
    if (fail != null) throw fail!;
    return _bytes;
  }
}

/// Every other tile is a broken WebP the image package throws on.
class _HalfBrokenRepo extends _Repo {
  static final _broken = Uint8List.fromList([
    ...'RIFF'.codeUnits, 0xff, 0xff, 0, 0, ...'WEBP'.codeUnits, //
    ...'VP8L'.codeUnits, 0x10, 0, 0, 0, 0x2f, 0xff, 0xff, 0xff, 0xff,
    ...List.filled(16, 0xab),
  ]);

  @override
  Future<Uint8List?> tile(LakeWater water, int z, int x, int y) async {
    reads++;
    return reads.isOdd ? _broken : _bytes;
  }
}

LakeWater _water() => LakeWater(
  id: 'ch-test',
  name: 'Testsee',
  country: 'CH',
  sourceId: 'swissbathy3d',
  bbox: const LakeBbox(west: 9.0, south: 47.0, east: 9.1, north: 47.1),
  waterLevelM: _level,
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

  LakePackSource source({_Repo? repo, Object? locatorError}) => LakePackSource(
    locator: () async {
      if (locatorError != null) throw locatorError;
      return _locator();
    },
    tiles: () async => repo ?? _Repo(),
  );

  test('declines outside its lakes, names the survey inside', () async {
    expect(await source().probe(outside), isNull);
    final cap = await source().probe(inLake);
    expect(cap!.detail, 'swissBATHY3D');
    expect(cap.cellSizeMeters, lessThan(1.0)); // z17 at 47 N is about 0.8 m
  });

  test(
    'a point within a cell of a water counts, one farther off not',
    () async {
      // Outside the Swiss lakes the repository resolves at its 0.02 degree
      // cell's centre, up to about 1.3 km from the dive site: a Danube site's
      // centre is almost always on land.
      expect(await source().probe(const GeoPoint(47.05, 9.112)), isNotNull);
      expect(await source().probe(const GeoPoint(47.05, 9.14)), isNull);
    },
  );

  test('a pack that cannot be reached now is a transient failure', () async {
    // Not "does not cover": the resolver must not cache another source's
    // grid as final for a lake the pack covers.
    await expectLater(
      source(locatorError: Exception('offline')).probe(inLake),
      throwsA(isA<BathymetryFetchException>()),
    );
  });

  group('outside the waters known without the network', () {
    // The locator never answers, as when GitHub does not respond: a point
    // outside every known water must not wait for it.
    LakePackSource offline({required void Function() onRead}) => LakePackSource(
      locator: () {
        onRead();
        return Completer<LakeLocator?>().future;
      },
      tiles: () async => _Repo(),
      mayCover: (point) => point == inLake,
    );

    test('the probe declines at once and checks for a pack once', () async {
      var reads = 0;
      final s = offline(onRead: () => reads++);
      expect(await s.probe(outside), isNull);
      expect(await s.probe(outside), isNull);
      // One background read, so a new release still becomes known.
      expect(reads, 1);
    });

    test('a fetch there is "no data", not a failure', () async {
      final s = offline(onRead: () {});
      await expectLater(
        s.fetch(outside, spanMeters: 2000),
        throwsA(isA<BathymetryNoDataException>()),
      );
    });

    test('inside them a pack that never answers fails in time', () {
      // While the network is down the lake pack providers keep retrying, and
      // their future stays pending until one try succeeds: a depth request
      // must not wait that long.
      fakeAsync((async) {
        Object? failure;
        offline(
          onRead: () {},
        ).probe(inLake).then<void>((_) {}, onError: (Object e) => failure = e);
        async.elapse(LakePackSource.locatorWait - const Duration(seconds: 1));
        expect(failure, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(failure, isA<BathymetryFetchException>());
      });
    });

    test('inside them an unreachable pack is still a failure', () async {
      final s = LakePackSource(
        locator: () async => throw Exception('offline'),
        tiles: () async => _Repo(),
        mayCover: (point) => point == inLake,
      );
      await expectLater(
        s.probe(inLake),
        throwsA(isA<BathymetryFetchException>()),
      );
    });
  });

  test('checkForUpdates reads the manifest in the background, once', () async {
    final seen = <LakePackManifest>[];
    final s = LakePackSource(
      locator: () async => _locator(),
      tiles: () async => _Repo(),
      onManifest: (m) async => seen.add(m),
    );
    s.checkForUpdates();
    s.checkForUpdates();
    await pumpEventQueue();
    expect(seen, hasLength(1));
  });

  test('a failed background check is tried again on the next call', () async {
    var reads = 0;
    final s = LakePackSource(
      locator: () async {
        reads++;
        if (reads == 1) throw Exception('offline');
        return _locator();
      },
      tiles: () async => _Repo(),
    );
    s.checkForUpdates();
    await pumpEventQueue();
    s.checkForUpdates();
    await pumpEventQueue();
    expect(reads, 2);
  });

  group('a cache hit', () {
    // Served from the bathymetry cache, it never reaches the probe: the
    // check for a newer pack starts here (PR review).
    LakePackSource counting(void Function() onRead) => LakePackSource(
      locator: () async {
        onRead();
        return null;
      },
      tiles: () async => _Repo(),
      mayCover: (point) => point == inLake,
    );

    test('of a pack grid checks for updates', () async {
      var reads = 0;
      counting(() => reads++).cacheHit('lakepack:src:ch-a:abc', outside);
      await pumpEventQueue();
      expect(reads, 1);
    });

    test('of another answer in a pack water checks too', () async {
      var reads = 0;
      final s = counting(() => reads++);
      s.cacheHit('swissbathy3d', inLake);
      await pumpEventQueue();
      s.cacheHit(null, inLake); // a cached "no water"
      await pumpEventQueue();
      expect(reads, 2);
    });

    test('far from every pack water reads nothing', () async {
      var reads = 0;
      counting(() => reads++).cacheHit('gmrt', outside);
      await pumpEventQueue();
      expect(reads, 0);
    });
  });

  test('a background check that found no pack is tried again', () async {
    // An unusable manifest (a captive portal's page) answers null, like no
    // pack published; the check must not stop for the rest of the session.
    var reads = 0;
    final s = LakePackSource(
      locator: () async {
        reads++;
        return reads == 1 ? null : _locator();
      },
      tiles: () async => _Repo(),
    );
    s.checkForUpdates();
    await pumpEventQueue();
    s.checkForUpdates();
    await pumpEventQueue();
    s.checkForUpdates();
    await pumpEventQueue();
    expect(reads, 2);
  });

  test('a manifest whose callback failed is reported again', () async {
    // The cleanup it drives (stale grids, waters new to the device) must be
    // tried again in this session, not only after a relaunch.
    var calls = 0;
    final locator = _locator();
    final s = LakePackSource(
      locator: () async => locator,
      tiles: () async => _Repo(),
      onManifest: (m) async {
        calls++;
        if (calls == 1) throw Exception('database busy');
      },
    );
    await s.probe(inLake);
    await pumpEventQueue();
    await s.probe(inLake);
    await pumpEventQueue();
    await s.probe(inLake);
    expect(calls, 2);
  });

  test('reports each manifest once and takes its captions', () async {
    var calls = 0;
    final locator = _locator();
    final s = LakePackSource(
      locator: () async => locator,
      tiles: () async => _Repo(),
      onManifest: (m) async => calls++,
    );
    await s.probe(inLake);
    await s.probe(inLake);
    expect(calls, 1);
    expect(
      bathymetrySourceDisplayName('lakepack:swissbathy3d:ch-test:x'),
      'swissBATHY3D (© swisstopo)',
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

  test('a tile that does not decode is skipped, not the whole grid', () async {
    final grid = await source(
      repo: _HalfBrokenRepo(),
    ).fetch(inLake, spanMeters: 2000);
    expect(grid.depthsMeters.whereType<double>().toSet(), {30.0});
  });

  test('the zoom follows the span', () {
    final s = source();
    final w = _water();
    expect(s.zoomFor(8000, 47, w), lessThan(s.zoomFor(1000, 47, w)));
    expect(s.zoomFor(10, 47, w), w.maxZoom);
    expect(s.zoomFor(1e7, 47, w), w.minZoom);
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
