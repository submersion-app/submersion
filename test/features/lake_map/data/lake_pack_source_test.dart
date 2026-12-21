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
  _Repo({this.fail, this.olderAt})
    : super(cache: LakeTileCache(Directory.systemTemp));

  final Exception? fail;

  /// Tiles an outdated offline copy serves; the rest are current.
  final bool Function(int x, int y)? olderAt;
  int reads = 0;
  final Uint8List _bytes = _tile();

  static final older = 'b' * 12;

  @override
  Future<LakeTileRead> tileWithRevision(
    LakeWater water,
    int z,
    int x,
    int y,
  ) async {
    reads++;
    if (fail != null) throw fail!;
    final old = olderAt?.call(x, y) ?? false;
    return (bytes: _bytes, revision: old ? older : water.asset.revision);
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

  group('far from every pack lake', () {
    // A reef site: the pack has nothing to say there.
    const reef = GeoPoint(-16.9, 145.8);

    test(
      'the pack is never asked, so an unreachable one costs nothing',
      () async {
        var asked = 0;
        final s = LakePackSource(
          locator: () async {
            asked++;
            throw Exception('offline');
          },
          tiles: () async => _Repo(),
        );
        // Declines at once, without a failure that would keep the other
        // sources' grid from being cached.
        expect(await s.probe(reef), isNull);
        expect(asked, 0);
      },
    );

    test('the kept manifest decides where that is', () async {
      var asked = 0;
      final s = LakePackSource(
        locator: () async {
          asked++;
          throw Exception('offline');
        },
        tiles: () async => _Repo(),
        // A kept manifest whose only lake lies elsewhere.
        knownWaters: () async => const [
          LakeBbox(west: 10.6, south: 45.6, east: 10.9, north: 45.9),
        ],
      );
      expect(await s.probe(inLake), isNull);
      expect(asked, 0);
      // Next to that lake the pack is asked, and its failure counts.
      await expectLater(
        s.probe(const GeoPoint(45.7, 10.7)),
        throwsA(isA<BathymetryFetchException>()),
      );
      expect(asked, 1);
    });

    test('a lake a new release adds is reached at once', () async {
      // The known waters are read afresh on each probe: a lake outside the
      // ones known when the source was first used is not skipped for the
      // rest of the session.
      var known = const [
        LakeBbox(west: 10.6, south: 45.6, east: 10.9, north: 45.9),
      ];
      final s = LakePackSource(
        locator: () async => _locator(),
        tiles: () async => _Repo(),
        knownWaters: () async => known,
      );
      expect(await s.probe(inLake), isNull);
      known = [...known, _locator().manifest.waters.single.bbox];
      expect(await s.probe(inLake), isNotNull);
    });
  });

  group('a lake outside the unquantized Swiss lakes', () {
    // Shaped like Woerthersee: the repository resolves the base square of
    // a site there at the centre of its 0.02 degree cache cell, which can
    // lie on the shore, up to about 1.35 km from the site.
    final water = LakeWater(
      id: 'at-woerthersee',
      name: 'Wörthersee',
      country: 'AT',
      sourceId: 'swissbathy3d',
      bbox: const LakeBbox(west: 14.0, south: 46.60, east: 14.1, north: 46.62),
      waterLevelM: _level,
      minZoom: 10,
      maxZoom: 17,
      asset: LakePackAsset(
        url: Uri.parse('https://example.org/at.pmtiles'),
        size: 1,
        sha256: 'e' * 64,
      ),
    );
    final locator = LakeLocator(
      manifest: LakePackManifest(
        schemaVersion: 0,
        release: 'v0',
        prototype: true,
        sources: _locator().manifest.sources,
        waters: [water],
      ),
      outlines: [
        LakeOutline(
          waterId: water.id,
          name: water.name,
          polygons: [
            LakePolygon(
              outer: const [
                GeoPoint(46.60, 14.0),
                GeoPoint(46.60, 14.1),
                GeoPoint(46.62, 14.1),
                GeoPoint(46.62, 14.0),
                GeoPoint(46.60, 14.0),
              ],
            ),
          ],
        ),
      ],
    );
    LakePackSource at() => LakePackSource(
      locator: () async => locator,
      tiles: () async => _Repo(),
    );

    test('a cell centre on the shore still reads the lake', () async {
      // About 1.1 km north of the shore: a site in the lake can have its
      // cell centre here.
      const cellCentre = GeoPoint(46.63, 14.05);
      expect((await at().probe(cellCentre))?.detail, 'swissBATHY3D');
      final grid = await at().fetch(cellCentre, spanMeters: 8000);
      expect(
        grid.sourceId,
        startsWith('lakepack:swissbathy3d:at-woerthersee:'),
      );
    });

    test('farther than any site of the cell could be, it declines', () async {
      expect(await at().probe(const GeoPoint(46.66, 14.05)), isNull);
    });

    test('a site beside the lake keeps its own sources', () async {
      // Its detail patches are resolved at the site itself, not at a cell
      // centre: there the shore tolerance stays the locator's, so a site
      // 1 km from the lake does not get the lake's grid.
      const beside = GeoPoint(46.629, 14.051);
      expect(await at().probe(beside), isNull);
      await expectLater(
        at().fetch(beside, spanMeters: 500),
        throwsA(isA<BathymetryNoDataException>()),
      );
      // The same spot as its cell's centre, where the base square of a
      // site in the lake can be fetched, still reads the lake.
      final centre = BathymetryRepository.cellPoint(
        BathymetryRepository.quantize(beside),
      );
      expect(await at().probe(centre), isNotNull);
    });
  });

  test('a pack that cannot be reached now is a transient failure', () async {
    // Not "does not cover": the resolver must not cache another source's
    // grid as final for a lake the pack covers.
    await expectLater(
      source(locatorError: Exception('offline')).probe(inLake),
      throwsA(isA<BathymetryFetchException>()),
    );
  });

  test('takes the captions of the manifest it reads', () async {
    final locator = _locator();
    final s = LakePackSource(
      locator: () async => locator,
      tiles: () async => _Repo(),
    );
    await s.probe(inLake);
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

  test('a grid read from an outdated offline copy, even in part, carries '
      'that copy\'s revision', () async {
    final current = LakePackSource.gridSourceIds(_locator().manifest);
    // Every tile from the older copy.
    final old = await source(
      repo: _Repo(olderAt: (_, _) => true),
    ).fetch(inLake, spanMeters: 2000);
    expect(old.sourceId, endsWith(':${_Repo.older}'));
    // So the stale sweep drops it once the manifest's revision is read.
    expect(current, isNot(contains(old.sourceId)));
    // Some tiles cached from the current archive, some from the older copy.
    final mixed = await source(
      repo: _Repo(olderAt: (x, _) => x.isOdd),
    ).fetch(inLake, spanMeters: 2000);
    expect(mixed.sourceId, old.sourceId);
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
