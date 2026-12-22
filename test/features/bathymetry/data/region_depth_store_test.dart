import 'package:drift/native.dart';
import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_region_pins.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_resolver.dart';
import 'package:submersion/features/bathymetry/data/region_depth_store.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_source.dart';
import 'package:submersion/features/bathymetry/domain/depth_lattice.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';

/// Answers every fetch with a wet grid around the asked-for point.
class _WetEverywhere implements BathymetrySource {
  int calls = 0;

  @override
  String get id => 'gmrt';
  @override
  bool get global => true;
  @override
  double get minKnownFraction => 0.60;
  @override
  Future<SourceCapability?> probe(GeoPoint center) async =>
      const SourceCapability(cellSizeMeters: 100, detail: 'fake');
  @override
  Future<BathymetryGrid> fetch(GeoPoint c, {required double spanMeters}) async {
    calls++;
    return BathymetryGrid(
      originLat: c.latitude - 0.04,
      originLon: c.longitude - 0.04,
      cellSizeLatDeg: 0.01,
      cellSizeLonDeg: 0.01,
      rows: 9,
      cols: 9,
      depthsMeters: List.filled(81, 12.0),
      sourceId: 'gmrt',
      resolutionMeters: 100,
      fetchedAt: DateTime.utc(2026, 12, 4),
    );
  }
}

/// A pack lake over the test region, so its squares key by it once the
/// coverage is known.
LakeLocator _lakeOverRegion() {
  const box = LakeBbox(west: -80.38, south: 25.03, east: -80.3, north: 25.09);
  return LakeLocator(
    manifest: LakePackManifest(
      schemaVersion: 0,
      release: 'v0',
      prototype: true,
      sources: [
        LakeSource(
          id: 'src',
          name: 'Survey',
          attribution: '(c) Survey',
          license: 'CC BY',
          url: Uri.parse('https://example.org'),
        ),
      ],
      waters: [
        LakeWater(
          id: 'us-test',
          name: 'Testlake',
          country: 'US',
          sourceId: 'src',
          bbox: box,
          waterLevelM: 1,
          minZoom: 10,
          maxZoom: 17,
          asset: LakePackAsset(
            url: Uri.parse('https://example.org/us-test.pmtiles'),
            size: 1,
            sha256: 'a' * 64,
          ),
        ),
      ],
    ),
    outlines: [
      LakeOutline(
        waterId: 'us-test',
        name: 'Testlake',
        polygons: [
          LakePolygon(
            outer: [
              GeoPoint(box.south, box.west),
              GeoPoint(box.south, box.east),
              GeoPoint(box.north, box.east),
              GeoPoint(box.north, box.west),
              GeoPoint(box.south, box.west),
            ],
          ),
        ],
      ),
    ],
  );
}

/// Lets the lake pack's coverage arrive while the first pins are written.
class _CoverageArrivesWhilePinning extends BathymetryRegionPinStore {
  _CoverageArrivesWhilePinning(super.db, this.arriving);

  final LakeLocator arriving;

  @override
  Future<void> pin(String regionId, Iterable<String> keys) async {
    await super.pin(regionId, keys);
    LakePackCoverage.locator = arriving;
  }
}

void main() {
  late LocalCacheDatabase db;
  late _WetEverywhere source;
  late RegionDepthStore store;
  setUp(() {
    db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    source = _WetEverywhere();
    store = RegionDepthStore(
      repository: BathymetryRepository(
        db: db,
        resolver: BathymetryResolver(sources: [source]),
      ),
      pins: BathymetryRegionPinStore(db),
    );
  });
  tearDown(() => db.close());

  final region = LatLngBounds(
    const LatLng(25.0, -80.4),
    const LatLng(25.12, -80.28),
  );

  test('pins every square of the region to it', () async {
    final pinned = await store.downloadRegion('region-a', region);
    final squares = depthSquaresForRegion(region);
    expect(pinned, squares.length);
    expect(await BathymetryRegionPinStore(db).pinnedKeys(), {
      for (final s in squares)
        BathymetryRepository.keyFor(BathymetryRepository.cellPoint(s.cell)),
    });
  });

  test('the squares are fetched under the keys they were pinned by, '
      'whatever coverage arrives meanwhile', () async {
    final previous = LakePackCoverage.locator;
    addTearDown(() => LakePackCoverage.locator = previous);
    LakePackCoverage.locator = null;
    // A budget of one byte: a grid under any key not pinned is evicted.
    final racing = RegionDepthStore(
      repository: BathymetryRepository(
        db: db,
        resolver: BathymetryResolver(sources: [source]),
        byteBudget: 1,
      ),
      pins: _CoverageArrivesWhilePinning(db, _lakeOverRegion()),
    );
    final pinned = await racing.downloadRegion('region-a', region);
    final pinnedKeys = await BathymetryRegionPinStore(db).pinnedKeys();
    final rows = await db.select(db.bathymetryCache).get();
    expect(rows, hasLength(pinned));
    expect(rows.map((r) => r.cacheKey).toSet().difference(pinnedKeys), isEmpty);
  });

  test('reports how many squares are done after each batch', () async {
    final reports = <(int, int)>[];
    await store.downloadRegion(
      'region-a',
      region,
      onProgress: (done, total) => reports.add((done, total)),
    );
    final total = depthSquaresForRegion(region).length;
    expect(reports.first, (0, total));
    expect(reports.last, (total, total));
    expect(
      reports.map((r) => r.$1),
      orderedEquals([...reports.map((r) => r.$1)]..sort()),
    );
    expect(reports, hasLength(1 + (total / kDepthMaxInFlight).ceil()));
  });

  test('stops between batches once cancelled', () async {
    var batches = 0;
    final pinned = await store.downloadRegion(
      'region-a',
      region,
      isCancelled: () => batches++ >= 1,
    );
    expect(pinned, kDepthMaxInFlight);
  });

  test('releasing the region lets go of its squares', () async {
    await store.downloadRegion('region-a', region);
    await store.releaseRegion('region-a');
    expect(await BathymetryRegionPinStore(db).pinnedKeys(), isEmpty);
  });

  test(
    'a full cache cannot evict squares the download already fetched',
    () async {
      // A budget of one byte: every write evicts whatever is not kept.
      final tight = RegionDepthStore(
        repository: BathymetryRepository(
          db: db,
          resolver: BathymetryResolver(sources: [source]),
          byteBudget: 1,
        ),
        pins: BathymetryRegionPinStore(db),
      );
      final pinned = await tight.downloadRegion('region-a', region);
      final rows = await db.select(db.bathymetryCache).get();
      expect(rows, hasLength(pinned));
    },
  );
}
