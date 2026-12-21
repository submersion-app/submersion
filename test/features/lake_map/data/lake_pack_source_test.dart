import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/features/bathymetry/domain/bathymetry_source.dart';
import 'package:submersion/features/bathymetry/presentation/bathymetry_labels.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/data/lake_pack_source.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/data/tiles/range_source.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_captions.dart';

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

/// A per-test cache folder, so nothing the fake's cache does can reach the
/// system temp folder itself.
late Directory _cacheRoot;

class _Repo extends LakeTileRepository {
  _Repo({this.fail, this.damaged = false})
    : super(cache: LakeTileCache(_cacheRoot));

  final Exception? fail;

  /// Every other tile is damaged: bytes the decoder throws on.
  final bool damaged;
  int reads = 0;
  final Uint8List _bytes = _tile();

  /// The tiles dropped from the cache, as z/x/y.
  final forgotten = <String>[];

  @override
  Future<void> forget(LakeWater water, int z, int x, int y) async {
    forgotten.add('$z/$x/$y');
  }

  @override
  Future<Uint8List?> tile(LakeWater water, int z, int x, int y) async {
    reads++;
    if (fail != null) throw fail!;
    if (damaged && (x + y).isOdd) {
      return Uint8List.fromList(_bytes)..fillRange(60, 200, 0xff);
    }
    return _bytes;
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

  late Map<String, String> captionsBefore;

  setUp(() async {
    _cacheRoot = await Directory.systemTemp.createTemp('lake_pack_source_');
    // Probes register the pack's captions in a process-wide map; put it
    // back so later files in the same isolate see what they started with.
    captionsBefore = Map.of(lakePackSourceCaptions);
  });

  tearDown(() async {
    lakePackSourceCaptions
      ..clear()
      ..addAll(captionsBefore);
    if (await _cacheRoot.exists()) await _cacheRoot.delete(recursive: true);
  });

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

  test('a pack that cannot be reached now is a transient failure', () async {
    // Not "does not cover": the resolver must not cache another source's
    // grid as final for a lake the pack covers.
    await expectLater(
      source(locatorError: Exception('offline')).probe(inLake),
      throwsA(isA<BathymetryFetchException>()),
    );
  });

  test('a corrected water level makes a new grid id', () {
    // Every depth is the reference level minus the elevation: with the
    // same archive and a new level, grids of the old one stayed current.
    final before = _water();
    final after = before.copyWith(waterLevelM: before.waterLevelM + 0.4);
    expect(
      LakePackSource.gridSourceId(after),
      isNot(LakePackSource.gridSourceId(before)),
    );
  });

  test('names each water by its box and published revision', () {
    final manifest = _locator().manifest;
    final water = manifest.waters.single;
    expect(LakePackSource.waterAreas(manifest), [
      (
        south: water.bbox.south,
        west: water.bbox.west,
        north: water.bbox.north,
        east: water.bbox.east,
        sourceId: LakePackSource.gridSourceId(water),
      ),
    ]);
  });

  test('no pack published near its waters is a transient failure', () async {
    // A release being re-uploaded answers 404 for a moment: taken as "no
    // pack", another source's grid (or "empty") was cached as final for a
    // lake the pack covers, and kept once the pack was back.
    final s = LakePackSource(
      locator: () async => null,
      tiles: () async => _Repo(),
    );
    await expectLater(
      s.probe(inLake),
      throwsA(isA<BathymetryFetchException>()),
    );
    await expectLater(
      s.fetch(inLake, spanMeters: 2000),
      throwsA(isA<BathymetryFetchException>()),
    );
  });

  group('a lake downloaded for offline use', () {
    // A cold start offline has no published manifest or outlines; the
    // archive and its manifest entry are on disk.
    LakePackSource offlineSource({
      required Future<LakeLocator?> Function() locator,
      LakePackManifest? downloaded,
    }) => LakePackSource(
      locator: locator,
      tiles: () async => _Repo(),
      offline: () async => downloaded,
    );

    test('answers when the pack cannot be read', () async {
      final s = offlineSource(
        locator: () async => throw Exception('offline'),
        downloaded: _locator().manifest,
      );
      final cap = await s.probe(inLake);
      expect(cap!.detail, 'swissBATHY3D');
      final grid = await s.fetch(inLake, spanMeters: 2000);
      expect(grid.sourceId, LakePackSource.gridSourceId(_water()));
      expect(grid.depthsMeters.whereType<double>(), isNotEmpty);
    });

    test('answers when no pack is published', () async {
      final s = offlineSource(
        locator: () async => null,
        downloaded: _locator().manifest,
      );
      expect(await s.probe(inLake), isNotNull);
    });

    test('elsewhere the pack still fails for now', () async {
      final s = offlineSource(
        locator: () async => throw Exception('offline'),
        downloaded: _locator().manifest,
      );
      // Near the pack (inside the coverage hint), outside the downloaded
      // lake.
      await expectLater(
        s.probe(const GeoPoint(46.5, 7.0)),
        throwsA(isA<BathymetryFetchException>()),
      );
    });

    test('the published outlines decide when they can be read', () async {
      // A downloaded lake the published outlines do not have there (an
      // older release, say) is not taken over them.
      const elsewhere = GeoPoint(46.5, 7.0);
      final downloaded = _locator().manifest.copyWith(
        waters: [
          _water().copyWith(
            id: 'ch-other',
            bbox: const LakeBbox(
              west: 6.9,
              south: 46.4,
              east: 7.1,
              north: 46.6,
            ),
          ),
        ],
      );
      final s = offlineSource(
        locator: () async => _locator(),
        downloaded: downloaded,
      );
      expect(await s.probe(elsewhere), isNull);
    });
  });

  test('no pack published declines away from its waters', () async {
    final s = LakePackSource(
      locator: () async => null,
      tiles: () async => _Repo(),
    );
    expect(await s.probe(const GeoPoint(12.16, -68.29)), isNull);
  });

  test('an unreachable pack declines away from its waters', () async {
    // At sea: "could not ask" must not keep this site from caching its grid
    // for as long as the pack cannot be reached.
    expect(
      await source(
        locatorError: Exception('offline'),
      ).probe(const GeoPoint(12.16, -68.29)),
      isNull,
    );
  });

  test('an unusable pack is a transient failure at its lakes', () async {
    // Declining there would let the resolver cache another source's grid
    // as final, kept after the pack works again.
    await expectLater(
      source(
        locatorError: const LakePackException(
          LakePackFailure.unsupportedFormat,
        ),
      ).probe(inLake),
      throwsA(isA<BathymetryFetchException>()),
    );
  });

  test('a slow pack does not hold up a site at sea', () async {
    final s = LakePackSource(
      locator: () => Completer<LakeLocator?>().future,
      tiles: () async => _Repo(),
      farWait: const Duration(milliseconds: 10),
    );
    expect(await s.probe(const GeoPoint(12.16, -68.29)), isNull);
  });

  test('a slow pack holds a site at its lakes for a bounded time', () async {
    // Unbounded, a pack being retried held every new site near its lakes
    // until the last retry failed.
    final s = LakePackSource(
      locator: () => Completer<LakeLocator?>().future,
      tiles: () async => _Repo(),
      nearWait: const Duration(milliseconds: 10),
    );
    await expectLater(
      s.probe(inLake),
      throwsA(isA<BathymetryFetchException>()),
    );
  });

  test('once a manifest was read, its waters decide what is near', () async {
    var offline = false;
    final s = LakePackSource(
      locator: () async {
        if (offline) throw Exception('offline');
        return _locator();
      },
      tiles: () async => _Repo(),
    );
    await s.probe(inLake);
    offline = true;
    // Inside the coverage hint, but far from this manifest's one water.
    expect(await s.probe(outside), isNull);
    await expectLater(
      s.probe(inLake),
      throwsA(isA<BathymetryFetchException>()),
    );
  });

  test('a damaged tile fails the grid for now and is fetched again', () async {
    // Left as unknown cells, its holes passed for no data, and the grid
    // was cached as final with the bad bytes kept in the tile cache.
    final repo = _Repo(damaged: true);
    await expectLater(
      source(repo: repo).fetch(inLake, spanMeters: 2000),
      throwsA(isA<BathymetryFetchException>()),
    );
    expect(repo.forgotten, isNotEmpty);
    expect(
      repo.forgotten.every((t) {
        final [_, x, y] = t.split('/').map(int.parse).toList();
        return (x + y).isOdd; // only the damaged ones
      }),
      isTrue,
    );
  });

  test('a cached grid of every published source names its survey', () {
    // Before any manifest is read (after a restart, offline).
    expect(
      bathymetrySourceDisplayName('lakepack:viadonau-sga:at-donau-wachau:1'),
      'viadonau, data.gv.at (CC BY 4.0)',
    );
  });

  group('isCurrentGrid', () {
    final manifest = _locator().manifest;

    test('a published revision and every other source are current', () async {
      expect(
        await LakePackSource.isCurrentGrid(
          LakePackSource.gridSourceId(_water()),
          () async => manifest,
        ),
        isTrue,
      );
      expect(
        await LakePackSource.isCurrentGrid(
          'gmrt',
          () async => throw StateError('not asked'),
        ),
        isTrue,
      );
    });

    test('a revision no longer published is not', () async {
      expect(
        await LakePackSource.isCurrentGrid(
          'lakepack:swissbathy3d:ch-test:000000000000',
          () async => manifest,
        ),
        isFalse,
      );
    });

    test('without an answer the cached grid stands', () async {
      const id = 'lakepack:swissbathy3d:ch-test:000000000000';
      expect(
        await LakePackSource.isCurrentGrid(
          id,
          () async => throw Exception('offline'),
        ),
        isTrue,
      );
      expect(
        await LakePackSource.isCurrentGrid(
          id,
          () => Completer<LakePackManifest?>().future,
          wait: const Duration(milliseconds: 10),
        ),
        isTrue,
      );
      expect(await LakePackSource.isCurrentGrid(id, () async => null), isTrue);
    });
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
