import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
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

  /// The archive revisions the tiles were read from.
  final Set<String> readFrom = {};
  final Uint8List _bytes = _tile();

  @override
  Future<Uint8List?> tile(LakeWater water, int z, int x, int y) async {
    reads++;
    readFrom.add(water.asset.sha256);
    if (fail != null) throw fail!;
    return _bytes;
  }
}

LakeWater _water({String sha = 'a'}) => LakeWater(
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
    sha256: sha * 64,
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
    Future<LakePackManifest?> Function()? offline,
  }) => LakePackSource(
    locator: () async {
      if (locatorError != null) throw locatorError;
      return _locator();
    },
    tiles: () async => repo ?? _Repo(),
    offline: offline,
  );

  test('declines outside its lakes, names the survey inside', () async {
    expect(await source().probe(outside), isNull);
    final cap = await source().probe(inLake);
    expect(cap!.detail, 'swissBATHY3D');
    expect(cap.cellSizeMeters, lessThan(1.0)); // z17 at 47 N is about 0.8 m
  });

  test(
    'a pack never reached counts as not covering, never as a failure',
    () async {
      // A failed probe would make every resolve in the world provisional, so
      // nothing would ever be cached while the release cannot be reached.
      expect(
        await source(locatorError: Exception('offline')).probe(inLake),
        isNull,
      );
    },
  );

  test(
    'a base cell whose centre is on land beside a lake still reaches it',
    () async {
      // About 1 km south of the shore: the repository quantizes lakes outside
      // Switzerland, so the cell centre is often off the water.
      const besideLake = GeoPoint(46.991, 9.05);
      expect(await source().probe(besideLake), isNotNull);
      expect(
        (await source().fetch(besideLake, spanMeters: 8000)).sourceId,
        startsWith('lakepack:'),
      );
      // About 3 km away is too far.
      expect(await source().probe(const GeoPoint(46.973, 9.05)), isNull);
    },
  );

  test('the wide reach is only for quantized cells: a raw point in a '
      'swissBATHY3D lake box does not claim a lake beside it', () {
    // A pack lake just west of the Zugersee box.
    final near = LakeLocator(
      manifest: _locator().manifest,
      outlines: [
        LakeOutline(
          waterId: 'ch-test',
          name: 'Testsee',
          polygons: [
            LakePolygon(
              outer: const [
                GeoPoint(47.15, 8.40),
                GeoPoint(47.15, 8.43),
                GeoPoint(47.16, 8.43),
                GeoPoint(47.16, 8.40),
                GeoPoint(47.15, 8.40),
              ],
            ),
          ],
        ),
      ],
    );
    // About 1.1 km north, outside every Swiss lake box: a cell centre.
    const quantized = GeoPoint(47.17, 8.415);
    expect(BathymetryRepository.quantumDegFor(quantized), greaterThan(0));
    expect(LakePackSource.waterFor(near, quantized)?.id, 'ch-test');
    // About 1.1 km east, inside the Zugersee box: the repository keys it
    // raw, so it stands for itself and is in another lake.
    const raw = GeoPoint(47.155, 8.445);
    expect(BathymetryRepository.quantumDegFor(raw), 0);
    expect(LakePackSource.waterFor(near, raw), isNull);
  });

  group('never waits for the network', () {
    // A pack still on its way: the release endpoint has not answered.
    Future<LakeLocator?> loading() => Completer<LakeLocator?>().future;

    test('a pack still loading answers at once, so the walk goes on', () async {
      final s = LakePackSource(locator: loading, tiles: () async => _Repo());
      expect(await s.probe(inLake).timeout(const Duration(seconds: 5)), isNull);
    });

    test('while the pack reloads, the locator decided with before still '
        'answers', () async {
      var reloading = false;
      final s = LakePackSource(
        locator: () async {
          if (reloading) return Completer<LakeLocator?>().future;
          return _locator();
        },
        tiles: () async => _Repo(),
      );
      expect(await s.probe(inLake), isNotNull);
      reloading = true;
      expect(await s.probe(inLake), isNotNull);
    });

    test('a pack still loading decides with the kept copy', () async {
      final s = LakePackSource(
        locator: loading,
        keptLocator: () async => _locator(),
        tiles: () async => _Repo(),
      );
      expect(await s.probe(outside), isNull);
      expect((await s.probe(inLake))!.detail, 'swissBATHY3D');
      final grid = await s.fetch(inLake, spanMeters: 2000);
      expect(grid.sourceId, startsWith('lakepack:swissbathy3d:ch-test:'));
    });

    test('an unreachable pack decides with the kept copy', () async {
      final s = LakePackSource(
        locator: () async => throw Exception('offline'),
        keptLocator: () async => _locator(),
        tiles: () async => _Repo(),
      );
      expect((await s.probe(inLake))!.detail, 'swissBATHY3D');
    });

    test('an unreadable kept copy counts as none', () async {
      final s = LakePackSource(
        locator: loading,
        keptLocator: () async => throw const FileSystemException('gone'),
        tiles: () async => _Repo(),
      );
      expect(await s.probe(inLake), isNull);
    });

    test('a loaded pack wins over the kept copy', () async {
      var keptReads = 0;
      final s = LakePackSource(
        locator: () async => _locator(),
        keptLocator: () async {
          keptReads++;
          return null;
        },
        tiles: () async => _Repo(),
      );
      expect(await s.probe(inLake), isNotNull);
      expect(keptReads, 0);
    });

    test('a pack that gives no locator is asked again only after a pause, '
        'not at every lookup', () async {
      var now = DateTime(2026, 12, 21);
      var asks = 0;
      final s = LakePackSource(
        locator: () async {
          asks++;
          return null;
        },
        tiles: () async => _Repo(),
        clock: () => now,
      );
      for (var i = 0; i < 5; i++) {
        expect(await s.probe(inLake), isNull);
      }
      expect(asks, 1);
      now = now.add(s.liveRecheck);
      await s.probe(inLake);
      expect(asks, 2);
    });

    test(
      'a load on its way is taken when it lands, without asking again',
      () async {
        final load = Completer<LakeLocator?>();
        var asks = 0;
        final s = LakePackSource(
          locator: () {
            asks++;
            return load.future;
          },
          tiles: () async => _Repo(),
        );
        expect(await s.probe(inLake), isNull);
        load.complete(_locator());
        await Future<void>.delayed(Duration.zero);
        expect(await s.probe(inLake), isNotNull);
        expect(asks, 1);
      },
    );

    test('while the pack reloads or fails, the locator it last gave wins '
        'over an older kept copy', () async {
      var now = DateTime(2026, 12, 21);
      final published = _locator();
      final older = _locator();
      Future<LakeLocator?> Function() next = () async => published;
      final decided = <LakeLocator>[];
      final s = LakePackSource(
        locator: () => next(),
        keptLocator: () async => older,
        tiles: () async => _Repo(),
        onLocator: (l) async => decided.add(l),
        clock: () => now,
      );
      expect(await s.probe(inLake), isNotNull);
      next = () => Completer<LakeLocator?>().future; // reloading
      now = now.add(s.liveRecheck);
      expect(await s.probe(inLake), isNotNull);
      next = () async => throw Exception('offline');
      now = now.add(s.liveRecheck);
      expect(await s.probe(inLake), isNotNull);
      expect(decided, [same(published)]);
    });
  });

  test('a grid from an older offline archive carries that revision and is '
      'provisional; from the current one it is final', () async {
    final older = _water(sha: 'b');
    final repo = _Repo();
    final stale = await source(
      repo: repo,
      offline: () async => _locator().manifest.copyWith(waters: [older]),
    ).fetch(inLake, spanMeters: 2000);
    expect(repo.readFrom, {'b' * 64}, reason: 'read from the downloaded copy');
    expect(stale.sourceId, 'lakepack:swissbathy3d:ch-test:${'b' * 12}');
    expect(stale.provisional, isTrue);

    final current = await source().fetch(inLake, spanMeters: 2000);
    expect(current.sourceId, 'lakepack:swissbathy3d:ch-test:${'a' * 12}');
    expect(current.provisional, isFalse);
  });

  test('a folder of offline lakes that cannot be read leaves the lake to the '
      'network', () async {
    final repo = _Repo();
    final grid = await source(
      repo: repo,
      offline: () async => throw const FileSystemException('denied'),
    ).fetch(inLake, spanMeters: 2000);
    expect(repo.readFrom, {'a' * 64});
    expect(grid.provisional, isFalse);
  });

  test('reports each manifest once and takes its captions', () async {
    var calls = 0;
    final locator = _locator();
    final s = LakePackSource(
      locator: () async => locator,
      tiles: () async => _Repo(),
      onLocator: (l) async => calls++,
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

  test('a missing archive is "no data", so the source behind it can be '
      'cached instead of every lookup retrying for good', () async {
    final s = source(
      repo: _Repo(
        fail: const RangeReadException(
          'HTTP 404',
          transient: false,
          status: 404,
        ),
      ),
    );
    await expectLater(
      s.fetch(inLake, spanMeters: 2000),
      throwsA(isA<BathymetryNoDataException>()),
    );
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
