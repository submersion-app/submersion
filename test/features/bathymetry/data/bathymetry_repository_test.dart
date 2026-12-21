import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_region_pins.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_resolver.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_source.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';

/// A narrow lake pack lake, 46.615 to 46.625 N and 14.0 to 14.2 E, like the
/// Wörthersee: about 1.1 km across, so the centre of a 0.02 degree cell can
/// lie half a kilometre off its shore.
LakeLocator _narrowLake({
  double level = 439.0,
  LakeBbox box = const LakeBbox(
    west: 14.0,
    south: 46.615,
    east: 14.2,
    north: 46.625,
  ),
}) => LakeLocator(
  manifest: LakePackManifest(
    schemaVersion: 0,
    release: 'v0',
    prototype: true,
    sources: [
      LakeSource(
        id: 'ktn-test',
        name: 'Test survey',
        attribution: '© Test',
        license: 'CC BY',
        url: Uri.parse('https://example.org'),
      ),
    ],
    waters: [
      LakeWater(
        id: 'at-test',
        name: 'Testsee',
        country: 'AT',
        sourceId: 'ktn-test',
        bbox: box,
        waterLevelM: level,
        minZoom: 10,
        maxZoom: 17,
        asset: LakePackAsset(
          url: Uri.parse('https://example.org/at-test.pmtiles'),
          size: 1,
          sha256: 'a' * 64,
        ),
      ),
    ],
  ),
  outlines: [
    LakeOutline(
      waterId: 'at-test',
      name: 'Testsee',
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

BathymetryGrid wetGrid() => BathymetryGrid(
  originLat: 12.14,
  originLon: -68.31,
  cellSizeLatDeg: 0.004,
  cellSizeLonDeg: 0.004,
  rows: 2,
  cols: 2,
  depthsMeters: const [10, 20, 30, 40],
  sourceId: 'gmrt',
  resolutionMeters: 61,
  fetchedAt: DateTime.utc(2026, 7, 28),
);

/// A resolver double: scripted resolutions, counts calls.
class ScriptedSource implements BathymetrySource {
  final BathymetryResolution Function() script;
  int calls = 0;
  ScriptedSource(this.script);

  @override
  String get id => 'scripted';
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
    final r = script();
    final g = r.grid;
    if (g != null) return g;
    if (r.definitive) {
      // Definitive dry: return an all-land grid.
      return BathymetryGrid(
        originLat: 0,
        originLon: 0,
        cellSizeLatDeg: 0.004,
        cellSizeLonDeg: 0.004,
        rows: 1,
        cols: 4,
        depthsMeters: const [-1, -2, -3, -4],
        sourceId: 'scripted',
        resolutionMeters: 61,
        fetchedAt: DateTime.utc(2026, 7, 28),
      );
    }
    throw const BathymetryFetchException('down');
  }
}

/// Records every center it was asked to fetch, tagging each returned grid
/// with the call's index -- so a test can tell which fetch call produced
/// which cached grid.
class CenterRecordingSource implements BathymetrySource {
  final List<GeoPoint> centers = [];
  double? lastSpanMeters;

  @override
  String get id => 'recorder';
  @override
  bool get global => true;
  @override
  double get minKnownFraction => 0.60;
  @override
  Future<SourceCapability?> probe(GeoPoint center) async =>
      const SourceCapability(cellSizeMeters: 100, detail: 'recorder');
  @override
  Future<BathymetryGrid> fetch(GeoPoint c, {required double spanMeters}) async {
    centers.add(c);
    lastSpanMeters = spanMeters;
    return BathymetryGrid(
      originLat: 0,
      originLon: 0,
      cellSizeLatDeg: 0.004,
      cellSizeLonDeg: 0.004,
      rows: 2,
      cols: 2,
      depthsMeters: const [10, 20, 30, 40],
      sourceId: 'recorder',
      resolutionMeters: centers.length.toDouble(),
      fetchedAt: DateTime.utc(2026, 7, 28),
    );
  }
}

/// A source that ignores [spanMeters] entirely and always returns a wide
/// (101x101, ~11 km) grid centered exactly on the requested coordinate --
/// standing in for etopo_erddap_source.dart's 10 km fetch-box floor, which
/// applies regardless of how narrow an LOD patch actually asked for.
class OversizedGridSource implements BathymetrySource {
  static const double cellSizeDeg = 0.001; // ~111 m/cell at these latitudes
  static const int dim = 101; // spans ~11.1 km, centered on row/col 50

  @override
  String get id => 'oversized';
  @override
  bool get global => true;
  @override
  double get minKnownFraction => 0.60;
  @override
  Future<SourceCapability?> probe(GeoPoint center) async =>
      const SourceCapability(cellSizeMeters: 450, detail: 'oversized');
  @override
  Future<BathymetryGrid> fetch(GeoPoint c, {required double spanMeters}) async {
    return BathymetryGrid(
      originLat: c.latitude - cellSizeDeg * (dim - 1) / 2,
      originLon: c.longitude - cellSizeDeg * (dim - 1) / 2,
      cellSizeLatDeg: cellSizeDeg,
      cellSizeLonDeg: cellSizeDeg,
      rows: dim,
      cols: dim,
      depthsMeters: List<double?>.filled(dim * dim, 10),
      sourceId: 'oversized',
      resolutionMeters: 450,
      fetchedAt: DateTime.utc(2026, 7, 28),
    );
  }
}

void main() {
  const bonaire = GeoPoint(12.16, -68.29);
  // Both inside Walensee's bounding box (see swiss_lake_levels.dart), both
  // floor onto the SAME 0.02 degree cell (47.12, 9.14) despite being real,
  // distinct dive sites in different 1 km swissBATHY3D tiles -- exactly the
  // Bug 10 scenario (Betlis vs. Murg West rendering the same mesh).
  const betlis = GeoPoint(47.135503, 9.144546);
  const murgWest = GeoPoint(47.138, 9.148);

  late LocalCacheDatabase db;
  setUp(
    () => db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    ),
  );
  tearDown(() => db.close());

  BathymetryRepository repo(BathymetrySource source) => BathymetryRepository(
    db: db,
    resolver: BathymetryResolver(sources: [source]),
  );

  test('quantize floors onto 0.02 degree cells (negative coords too)', () {
    final q = BathymetryRepository.quantize(bonaire);
    expect(q.lat, closeTo(12.16, 1e-9));
    expect(q.lon, closeTo(-68.30, 1e-9)); // -68.29 floors DOWN to -68.30
    // The key carries the request span and the selection generation, so a
    // change to either refetches instead of serving the old cached answer
    // forever.
    expect(BathymetryRepository.keyFor(bonaire), '12.16,-68.30@8000v6');
    // Nearby coordinates share the key.
    expect(
      BathymetryRepository.keyFor(const GeoPoint(12.171, -68.281)),
      '12.16,-68.30@8000v6',
    );
  });

  test('ok result is cached: second call does not re-resolve', () async {
    final source = ScriptedSource(() => BathymetryResolution.ok(wetGrid()));
    final r = repo(source);
    final first = await r.getGrid(bonaire);
    expect(first!.sourceId, 'gmrt');
    final second = await r.getGrid(bonaire);
    expect(second!.depthsMeters, first.depthsMeters);
    expect(source.calls, 1);
  });

  group('swissBATHY3D lakes bypass the 0.02 degree cell (Bug 10)', () {
    test('quantumDegFor/quantize/keyFor use the raw coordinate inside a lake, '
        'not a floored cell', () {
      expect(BathymetryRepository.quantumDegFor(betlis), 0);
      final q = BathymetryRepository.quantize(betlis);
      expect(q.lat, betlis.latitude);
      expect(q.lon, betlis.longitude);

      // Two distinct real sites this close together now get distinct
      // keys...
      expect(
        BathymetryRepository.keyFor(betlis),
        isNot(BathymetryRepository.keyFor(murgWest)),
      );

      // ...even though the OLD, pauschal 0.02 rule would have floored
      // both onto the exact same cell (confirming this is a genuine
      // same-cell collision, not a fabricated test scenario).
      double floor002(double v) => (v / 0.02).floorToDouble() * 0.02;
      expect(
        floor002(betlis.latitude),
        closeTo(floor002(murgWest.latitude), 1e-9),
      );

      // The resolved lake's OWN mean level rides along in the key (Copilot
      // review): a FUTURE correction to Walensee's documented level in
      // swiss_lake_levels.dart automatically changes this key too, without
      // needing a manual selectionGeneration bump for that correction.
      expect(BathymetryRepository.keyFor(betlis), endsWith('@419.07'));
      expect(
        floor002(betlis.longitude),
        closeTo(floor002(murgWest.longitude), 1e-9),
      );
    });

    test(
      'two real sites in the same 0.02 cell but different swissBATHY3D '
      'tiles fetch and cache independently, each at its own coordinate',
      () async {
        final source = CenterRecordingSource();
        final r = repo(source);

        final gridA = await r.getGrid(betlis);
        final gridB = await r.getGrid(murgWest);

        expect(source.centers, [betlis, murgWest]);
        expect(gridA!.resolutionMeters, isNot(gridB!.resolutionMeters));
        final rows = await db.select(db.bathymetryCache).get();
        expect(rows, hasLength(2)); // two rows, not one shared row
      },
    );

    test(
      'non-swiss coordinates in the same 0.02 cell still share one cached '
      'fetch (regression guard: the other three sources are unaffected)',
      () async {
        final source = CenterRecordingSource();
        final r = repo(source);

        final first = await r.getGrid(bonaire);
        final second = await r.getGrid(const GeoPoint(12.171, -68.281));

        expect(first, isNotNull);
        expect(second, isNotNull);
        expect(source.centers, hasLength(1)); // still coalesced, as before
        final rows = await db.select(db.bathymetryCache).get();
        expect(rows, hasLength(1));
      },
    );
  });

  test('definitive empty is cached as a negative answer', () async {
    final source = ScriptedSource(() => const BathymetryResolution.empty());
    final r = repo(source);
    expect(await r.getGrid(bonaire), isNull);
    expect(await r.getGrid(bonaire), isNull);
    expect(source.calls, 1); // negative answer cached
    final row = await db.select(db.bathymetryCache).getSingle();
    expect(row.status, 'empty');
    expect(row.gridJson, isNull);
  });

  test('transient failure writes NO row and retries next call', () async {
    final source = ScriptedSource(
      () => const BathymetryResolution.transientFailure(),
    );
    final r = repo(source);
    expect(await r.getGrid(bonaire), isNull);
    expect(await db.select(db.bathymetryCache).get(), isEmpty);
    expect(await r.getGrid(bonaire), isNull);
    expect(source.calls, 2); // retried
  });

  group('fallback answers reached through a transient failure (issue '
      '#1770)', () {
    BathymetryGrid regionalGrid() => BathymetryGrid(
      originLat: 12.14,
      originLon: -68.31,
      cellSizeLatDeg: 0.004,
      cellSizeLonDeg: 0.004,
      rows: 2,
      cols: 2,
      depthsMeters: const [10, 20, 30, 40],
      sourceId: 'regional',
      resolutionMeters: 2,
      fetchedAt: DateTime.utc(2026, 7, 28),
    );

    BathymetryRepository tiered(BathymetrySource a, BathymetrySource b) =>
        BathymetryRepository(
          db: db,
          resolver: BathymetryResolver(sources: [a, b]),
        );

    test('a fallback grid is shown but not cached, so the next call '
        'retries the preferred tier and caches its grid', () async {
      var regionalUp = false;
      final regional = ScriptedSource(
        () => regionalUp
            ? BathymetryResolution.ok(regionalGrid())
            : const BathymetryResolution.transientFailure(),
      );
      final fallback = ScriptedSource(() => BathymetryResolution.ok(wetGrid()));
      final r = tiered(regional, fallback);

      final first = await r.getGrid(bonaire);
      expect(first!.sourceId, 'gmrt'); // still displayed right away
      expect(await db.select(db.bathymetryCache).get(), isEmpty);
      expect(await r.hasCachedAnswer(bonaire), isFalse);

      regionalUp = true; // the hiccup is over
      final second = await r.getGrid(bonaire);
      expect(second!.sourceId, 'regional');
      expect(regional.calls, 2);
      final row = await db.select(db.bathymetryCache).getSingle();
      expect(row.status, 'ok');
      expect(row.sourceId, 'regional');
    });

    test('a dry fallback answer is not cached as empty', () async {
      final regional = ScriptedSource(
        () => const BathymetryResolution.transientFailure(),
      );
      final dryFallback = ScriptedSource(
        () => const BathymetryResolution.empty(),
      );
      final r = tiered(regional, dryFallback);

      expect(await r.getGrid(bonaire), isNull);
      expect(await db.select(db.bathymetryCache).get(), isEmpty);
      expect(await r.hasCachedAnswer(bonaire), isFalse);
      expect(await r.getGrid(bonaire), isNull);
      expect(regional.calls, 2); // retried, not pinned
    });
  });

  test('concurrent calls for one key share a single resolve', () async {
    final source = ScriptedSource(() => BathymetryResolution.ok(wetGrid()));
    final r = repo(source);
    final results = await Future.wait([
      r.getGrid(bonaire),
      r.getGrid(const GeoPoint(12.171, -68.281)), // same quantized cell
    ]);
    expect(results[0], isNotNull);
    expect(results[1], isNotNull);
    expect(source.calls, 1);
  });

  test('a corrupt ok row is dropped and refetched, not wedged', () async {
    final source = ScriptedSource(() => BathymetryResolution.ok(wetGrid()));
    final r = repo(source);
    await db
        .into(db.bathymetryCache)
        .insert(
          BathymetryCacheCompanion.insert(
            cacheKey: BathymetryRepository.keyFor(bonaire),
            centerLat: 12.17,
            centerLon: -68.29,
            status: 'ok',
            gridJson: const Value('{not json'),
            fetchedAt: 1753600000000,
          ),
        );
    final grid = await r.getGrid(bonaire);
    expect(grid, isNotNull); // fell through to a fresh resolve
    expect(source.calls, 1);
    final row = await db.select(db.bathymetryCache).getSingle();
    expect(row.gridJson, isNot('{not json')); // corrupt row replaced
  });

  test('an ok row with NULL gridJson is dropped and refetched too', () async {
    // Same corruption class as unparseable JSON: an 'ok' row without a
    // usable grid must not read as a definitive answer (which would also
    // suppress the provider's transient retry).
    final source = ScriptedSource(() => BathymetryResolution.ok(wetGrid()));
    final r = repo(source);
    await db
        .into(db.bathymetryCache)
        .insert(
          BathymetryCacheCompanion.insert(
            cacheKey: BathymetryRepository.keyFor(bonaire),
            centerLat: 12.17,
            centerLon: -68.29,
            status: 'ok',
            fetchedAt: 1753600000000,
          ),
        );
    final grid = await r.getGrid(bonaire);
    expect(grid, isNotNull);
    expect(source.calls, 1);
    final row = await db.select(db.bathymetryCache).getSingle();
    expect(row.gridBlob, isNotNull);
  });

  test('a broken cache table degrades to null, never a throw', () async {
    final source = ScriptedSource(() => BathymetryResolution.ok(wetGrid()));
    final r = repo(source);
    // Force the DB open (beforeOpen self-heal runs), then break the table
    // out from under the repository.
    await db.select(db.bathymetryCache).get();
    await db.customStatement('DROP TABLE bathymetry_cache');
    final grid = await r.getGrid(bonaire);
    expect(grid, isNull); // degraded, not thrown
  });

  test('oversized grids are downsampled before caching', () async {
    final big = BathymetryGrid(
      originLat: 12.14,
      originLon: -68.31,
      cellSizeLatDeg: 0.0001,
      cellSizeLonDeg: 0.0001,
      rows: 200,
      cols: 200,
      depthsMeters: List<double?>.filled(200 * 200, 10),
      sourceId: 'gmrt',
      resolutionMeters: 10,
      fetchedAt: DateTime.utc(2026, 7, 28),
    );
    final source = ScriptedSource(() => BathymetryResolution.ok(big));
    final grid = await repo(source).getGrid(bonaire);
    expect(grid!.rows, lessThanOrEqualTo(120));
    expect(grid.cols, lessThanOrEqualTo(120));
  });

  group('getGridForSpan (additional LOD patch)', () {
    test('keyFor with an explicit span differs from the base-square key', () {
      final baseKey = BathymetryRepository.keyFor(bonaire);
      final patchKey = BathymetryRepository.keyFor(bonaire, spanMeters: 500);
      expect(patchKey, isNot(baseKey));
      expect(patchKey, endsWith('@500v6'));
      // Omitting spanMeters must reproduce the exact base-square key, so
      // every already-cached base row keeps matching untouched.
      expect(
        BathymetryRepository.keyFor(
          bonaire,
          spanMeters: BathymetryResolver.defaultSpanMeters,
        ),
        baseKey,
      );
    });

    test('fetches and caches independently of the base-square grid', () async {
      final source = CenterRecordingSource();
      final r = repo(source);

      final base = await r.getGrid(bonaire);
      final patch = await r.getGridForSpan(bonaire, 500);

      expect(base, isNotNull);
      expect(patch, isNotNull);
      // Two distinct fetches (recorder tags resolutionMeters by call index).
      expect(base!.resolutionMeters, isNot(patch!.resolutionMeters));
      final rows = await db.select(db.bathymetryCache).get();
      expect(rows, hasLength(2));
    });

    test('a second call for the same span reuses the cached row', () async {
      final source = ScriptedSource(() => BathymetryResolution.ok(wetGrid()));
      final r = repo(source);
      final first = await r.getGridForSpan(bonaire, 2000);
      final second = await r.getGridForSpan(bonaire, 2000);
      expect(first, isNotNull);
      expect(second!.depthsMeters, first!.depthsMeters);
      expect(source.calls, 1);
    });

    test('passes the requested span through to the resolver/source', () async {
      final source = CenterRecordingSource();
      final r = repo(source);
      await r.getGridForSpan(bonaire, 500);
      expect(source.lastSpanMeters, 500);
    });

    test('fetches at the EXACT requested coordinate, not a quantized cell '
        'center -- a patch span is often narrower than the quantum cell '
        'offset, so snapping to the cell center could point the patch '
        'nowhere near the actual site', () async {
      final source = CenterRecordingSource();
      final r = repo(source);
      // Deliberately not aligned to any 0.02 degree cell corner.
      const exact = GeoPoint(12.171, -68.281);
      await r.getGridForSpan(exact, 500);
      expect(source.centers, [exact]);
    });

    test('the base-square fetch (defaultSpanMeters, via getGrid) still snaps '
        'to the quantized cell center, unchanged', () async {
      final source = CenterRecordingSource();
      final r = repo(source);
      const c = GeoPoint(12.171, -68.281);
      await r.getGrid(c);
      final q = BathymetryRepository.quantize(c);
      expect(source.centers, [
        GeoPoint(
          q.lat + BathymetryRepository.quantumDeg / 2,
          q.lon + BathymetryRepository.quantumDeg / 2,
        ),
      ]);
    });

    test('two nearby but distinct coordinates in the same 0.02 cell get '
        'distinct patch cache keys and fetch independently, each at its own '
        'exact coordinate', () async {
      final source = CenterRecordingSource();
      final r = repo(source);
      const a = GeoPoint(12.16, -68.29);
      const b = GeoPoint(12.171, -68.281); // same 0.02 cell as a
      expect(
        BathymetryRepository.keyFor(a, spanMeters: 500),
        isNot(BathymetryRepository.keyFor(b, spanMeters: 500)),
      );

      await r.getGridForSpan(a, 500);
      await r.getGridForSpan(b, 500);

      expect(source.centers, [a, b]);
      final rows = await db.select(db.bathymetryCache).get();
      expect(rows, hasLength(2)); // two rows, not one shared row
    });
  });

  group('a source that overshoots the requested span gets cropped back', () {
    test(
      'a fine patch (500 m) fetched from a source that always returns an '
      '~11 km grid (ETOPO\'s 10 km floor) is cropped down to roughly the '
      'requested footprint, not left at the source\'s oversized extent',
      () async {
        final r = repo(OversizedGridSource());
        final grid = await r.getGridForSpan(bonaire, 500);
        expect(grid, isNotNull);
        // The source always hands back a 101x101 (~11 km) grid; cropped to a
        // 500 m span it should be a small fraction of that, not the full
        // extent verbatim.
        expect(grid!.rows, lessThan(20));
        expect(grid.cols, lessThan(20));
        // Still centered close to the requested coordinate -- cropping must
        // not have picked an arbitrary corner of the oversized source grid.
        final midLat =
            grid.originLat + grid.cellSizeLatDeg * (grid.rows - 1) / 2;
        final midLon =
            grid.originLon + grid.cellSizeLonDeg * (grid.cols - 1) / 2;
        expect(midLat, closeTo(bonaire.latitude, 0.002));
        expect(midLon, closeTo(bonaire.longitude, 0.002));
      },
    );

    test('the base-square fetch (8 km) from the same oversized (~11 km) source '
        'is cropped too, since 11 km is still a material overshoot of the '
        'requested 8 km', () async {
      final r = repo(OversizedGridSource());
      final grid = await r.getGrid(bonaire);
      expect(grid, isNotNull);
      expect(grid!.rows, lessThan(OversizedGridSource.dim));
      expect(grid.cols, lessThan(OversizedGridSource.dim));
    });

    test(
      'a source whose grid already matches the requested span is left '
      'untouched (regression guard for every other, well-behaved source)',
      () async {
        final source = ScriptedSource(() => BathymetryResolution.ok(wetGrid()));
        final r = repo(source);
        final grid = await r.getGridForSpan(bonaire, 500);
        expect(grid!.rows, wetGrid().rows);
        expect(grid.cols, wetGrid().cols);
      },
    );
  });

  test('the cache key carries the selection generation', () {
    final key = BathymetryRepository.keyFor(const GeoPoint(12.16, -68.29));
    expect(key, endsWith('@8000v6'));
  });

  test('a row written under the previous generation is not reused', () {
    // An install upgrading from the pre-selection-change build must MISS
    // its old rows, or every already-visited site keeps serving the grid
    // the old resolver chose. Cached rows never expire.
    const p = GeoPoint(12.16, -68.29);
    final q = BathymetryRepository.quantize(p);
    final legacyKey =
        '${q.lat.toStringAsFixed(2)},${q.lon.toStringAsFixed(2)}@8000';
    expect(BathymetryRepository.keyFor(p), isNot(legacyKey));
  });

  group('BathymetryRepository.averageCachedGridBytes', () {
    test('returns null when there are no ok rows to average from', () async {
      final r = repo(ScriptedSource(() => const BathymetryResolution.empty()));
      await r.getGrid(bonaire); // caches an 'empty' row, not 'ok'
      expect(await r.averageCachedGridBytes(), isNull);
    });

    test('averages the stored byte size of every ok row', () async {
      final r = repo(ScriptedSource(() => BathymetryResolution.ok(wetGrid())));
      await r.getGrid(bonaire);
      final avg = await r.averageCachedGridBytes();
      expect(avg, isNotNull);
      expect(avg, greaterThan(0));
    });
  });

  group('BathymetryRepository.clearBySource', () {
    test('deletes only rows attributed to the given source', () async {
      final swissSite = repo(
        ScriptedSource(() {
          final g = wetGrid();
          return BathymetryResolution.ok(
            BathymetryGrid(
              originLat: g.originLat,
              originLon: g.originLon,
              cellSizeLatDeg: g.cellSizeLatDeg,
              cellSizeLonDeg: g.cellSizeLonDeg,
              rows: g.rows,
              cols: g.cols,
              depthsMeters: g.depthsMeters,
              sourceId: 'swissbathy3d',
              resolutionMeters: g.resolutionMeters,
              fetchedAt: g.fetchedAt,
            ),
          );
        }),
      );
      final otherSite = repo(
        ScriptedSource(() => BathymetryResolution.ok(wetGrid())),
      );

      await swissSite.getGrid(betlis);
      await otherSite.getGrid(bonaire);

      await swissSite.clearBySource('swissbathy3d');

      expect(await swissSite.hasCachedAnswer(betlis), isFalse);
      expect(await otherSite.hasCachedAnswer(bonaire), isTrue);
    });
  });

  group('BathymetryRepository lake pack rows (#1511)', () {
    BathymetryRepository withSource(String sourceId) => repo(
      ScriptedSource(() {
        final g = wetGrid();
        return BathymetryResolution.ok(
          BathymetryGrid(
            originLat: g.originLat,
            originLon: g.originLon,
            cellSizeLatDeg: g.cellSizeLatDeg,
            cellSizeLonDeg: g.cellSizeLonDeg,
            rows: g.rows,
            cols: g.cols,
            depthsMeters: g.depthsMeters,
            sourceId: sourceId,
            resolutionMeters: g.resolutionMeters,
            fetchedAt: g.fetchedAt,
          ),
        );
      }),
    );

    test(
      'stale revisions go, the published one and other sources stay',
      () async {
        final old = withSource(
          'lakepack:swissbathy3d:ch-walensee:aaaaaaaaaaaa',
        );
        final current = withSource(
          'lakepack:swissbathy3d:ch-walensee:bbbbbbbbbbbb',
        );
        final other = repo(
          ScriptedSource(() => BathymetryResolution.ok(wetGrid())),
        );
        await old.getGrid(betlis);
        await other.getGrid(bonaire);
        await old.clearStaleLakePackRows({
          'lakepack:swissbathy3d:ch-walensee:bbbbbbbbbbbb',
        });
        expect(await current.hasCachedAnswer(betlis), isFalse);
        expect(await other.hasCachedAnswer(bonaire), isTrue);
      },
    );

    test('a withdrawn pack (no current revision) frees its unpinned rows, '
        'not other sources', () async {
      final pack = withSource('lakepack:swissbathy3d:ch-walensee:aaaaaaaaaaaa');
      final other = repo(
        ScriptedSource(() => BathymetryResolution.ok(wetGrid())),
      );
      await pack.getGrid(betlis);
      await other.getGrid(bonaire);
      await pack.clearStaleLakePackRows(const {});
      expect(await pack.hasCachedAnswer(betlis), isFalse);
      expect(await other.hasCachedAnswer(bonaire), isTrue);
    });

    test('the Swiss reset clears every lake pack row', () async {
      final pack = withSource('lakepack:swissbathy3d:ch-walensee:aaaaaaaaaaaa');
      await pack.getGrid(betlis);
      await pack.clearLakePackRows();
      expect(await pack.hasCachedAnswer(betlis), isFalse);
    });

    test('a stale revision a downloaded region holds stays', () async {
      final old = withSource('lakepack:swissbathy3d:ch-walensee:aaaaaaaaaaaa');
      await old.getGrid(betlis);
      await BathymetryRegionPinStore(
        db,
      ).pin('region', [BathymetryRepository.keyFor(betlis)]);
      await old.clearStaleLakePackRows({
        'lakepack:swissbathy3d:ch-walensee:bbbbbbbbbbbb',
      });
      expect(await old.hasCachedAnswer(betlis), isTrue);
    });

    test('the other-providers reset keeps lake pack rows', () async {
      final pack = withSource('lakepack:swissbathy3d:ch-walensee:aaaaaaaaaaaa');
      final other = repo(
        ScriptedSource(() => BathymetryResolution.ok(wetGrid())),
      );
      await pack.getGrid(betlis);
      await other.getGrid(bonaire);
      await other.clearAllExceptSource(
        'swissbathy3d',
        keepSourcePrefix: 'lakepack:',
      );
      expect(await pack.hasCachedAnswer(betlis), isTrue);
      expect(await other.hasCachedAnswer(bonaire), isFalse);
    });
  });

  test('a Swiss lake key names a pack water that reaches its square', () {
    // On the Walensee, 1.6 km south of a pack water: past its shore
    // tolerance, inside the 8 km square.
    const site = GeoPoint(47.135503, 9.144546);
    final previous = LakePackCoverage.locator;
    addTearDown(() => LakePackCoverage.locator = previous);
    const box = LakeBbox(west: 9.10, south: 47.15, east: 9.20, north: 47.155);
    LakePackCoverage.locator = _narrowLake(box: box);
    expect(LakePackCoverage.waterAt(site), isNull);
    final key = BathymetryRepository.keyFor(site);
    expect(key, contains('@near:at-test:'));
    expect(key.split('@'), hasLength(4));
    expect(BathymetryRepository.isCurrentKey(key), isTrue);
    // The key cached before the pack could serve the square is stale.
    final plain = key.substring(0, key.lastIndexOf('@near:'));
    expect(BathymetryRepository.isCurrentKey(plain), isFalse);
    // Without coverage nothing is judged; under another revision it is
    // stale.
    LakePackCoverage.locator = null;
    expect(BathymetryRepository.isCurrentKey(key), isTrue);
    expect(BathymetryRepository.keyFor(site), plain);
    LakePackCoverage.locator = _narrowLake(box: box, level: 439.3);
    expect(BathymetryRepository.isCurrentKey(key), isFalse);
  });

  group('BathymetryRepository keys in lake pack lakes (#1511)', () {
    // In the lake near its south shore; its cell (46.60, 14.06) has its
    // centre at 46.61 N, over 500 m south of the shore.
    const shoreSite = GeoPoint(46.6155, 14.071);
    // Inland in the same cell.
    const inland = GeoPoint(46.605, 14.065);

    setUp(() {
      final previous = LakePackCoverage.locator;
      addTearDown(() => LakePackCoverage.locator = previous);
      LakePackCoverage.locator = _narrowLake();
    });

    test('a pack lake site is resolved at its own coordinate', () async {
      final source = CenterRecordingSource();
      await repo(source).getGrid(shoreSite);
      // Not the cell centre, where the pack's 150 m shore tolerance would
      // decline and a fallback would be cached for the site.
      expect(source.centers.single, shoreSite);
      final cell = BathymetryRepository.quantize(shoreSite);
      expect((cell.lat, cell.lon), (shoreSite.latitude, shoreSite.longitude));
    });

    test('a lake site and an inland site in one cell keep apart', () async {
      final lakeKey = BathymetryRepository.keyFor(shoreSite);
      final inlandKey = BathymetryRepository.keyFor(inland);
      expect(lakeKey, contains('@lake:at-test:'));
      // The inland cell's square reaches the lake, so it names it too.
      expect(inlandKey, startsWith('46.60,14.06@8000v6@near:at-test:'));
      expect(lakeKey, isNot(inlandKey));
      // A cell row cached before the coverage was known answers for
      // neither: both now key by the lake.
      LakePackCoverage.locator = null;
      final before = repo(
        ScriptedSource(() => const BathymetryResolution.empty()),
      );
      await before.getGrid(shoreSite);
      LakePackCoverage.locator = _narrowLake();
      expect(await before.hasCachedAnswer(shoreSite), isFalse);
      expect(await before.hasCachedAnswer(inland), isFalse);
    });

    test('a map square the lake crosses off its centre keys by the lake, '
        'and the sweep follows', () {
      // Cell 46.64/14.10, centre 46.65/14.11: 2.5 km north of the shore,
      // its 8 km square reaches over the lake.
      const north = GeoPoint(46.645, 14.105);
      final key = BathymetryRepository.keyFor(north);
      expect(key, startsWith('46.64,14.10@8000v6@near:at-test:'));
      expect(BathymetryRepository.isCurrentKey(key), isTrue);
      // The plain cell row cached before the pack could serve it is stale.
      expect(BathymetryRepository.isCurrentKey('46.64,14.10@8000v6'), isFalse);
      // So is the square under an older revision.
      LakePackCoverage.locator = _narrowLake(level: 439.3);
      expect(BathymetryRepository.isCurrentKey(key), isFalse);
      // Without coverage nothing can be judged, and nothing is lost.
      LakePackCoverage.locator = null;
      expect(BathymetryRepository.isCurrentKey(key), isTrue);
      expect(BathymetryRepository.keyFor(north), '46.64,14.10@8000v6');
      // A cell far from every lake keeps its plain key.
      LakePackCoverage.locator = _narrowLake();
      expect(
        BathymetryRepository.keyFor(const GeoPoint(47.5, 14.1)),
        '47.50,14.10@8000v6',
      );
    });

    test('a corrected reference level misses the old rows', () async {
      final source = CenterRecordingSource();
      final r = repo(source);
      await r.getGrid(shoreSite);
      LakePackCoverage.locator = _narrowLake(level: 439.3);
      expect(await r.hasCachedAnswer(shoreSite), isFalse);
      await r.getGrid(shoreSite);
      expect(source.centers, hasLength(2));
    });

    test('offline, a lake square takes the cell a region pinned before the '
        'coverage was known', () async {
      // Downloaded before the coverage arrived: the region pinned the cell.
      LakePackCoverage.locator = null;
      final early = repo(
        ScriptedSource(() => BathymetryResolution.ok(wetGrid())),
      );
      await early.getGrid(shoreSite);
      final cellKey = BathymetryRepository.keyFor(shoreSite);
      expect(cellKey, '46.60,14.06@8000v6');
      await BathymetryRegionPinStore(db).pin('region', [cellKey]);
      // Now the coverage is known and the network is gone.
      LakePackCoverage.locator = _narrowLake();
      final offline = repo(
        ScriptedSource(() => const BathymetryResolution.transientFailure()),
      );
      final grid = await offline.getGrid(shoreSite);
      expect(grid, isNotNull);
      expect(grid!.sourceId, 'gmrt');
    });

    test('offline, a lake site takes a square of the same lake a region '
        'pinned nearby', () async {
      // The region's square of cell 46.62/14.08: its corner lies on the
      // lake, so the square is keyed at that corner by the lake.
      final square = BathymetryRepository.cellPoint((lat: 46.62, lon: 14.08));
      expect(square, const GeoPoint(46.62, 14.08));
      final online = repo(
        ScriptedSource(() => BathymetryResolution.ok(wetGrid())),
      );
      await online.getGrid(square);
      await BathymetryRegionPinStore(
        db,
      ).pin('region', [BathymetryRepository.keyFor(square)]);
      final offline = repo(
        ScriptedSource(() => const BathymetryResolution.transientFailure()),
      );
      // A site of the same lake in the next cell south, never viewed.
      const site = GeoPoint(46.618, 14.085);
      expect(BathymetryRepository.keyFor(site), contains('@lake:at-test:'));
      expect(await offline.getGrid(site), isNotNull);
      // A site of the lake 5 km along the shore: the square does not
      // cover it.
      expect(await offline.getGrid(const GeoPoint(46.618, 14.15)), isNull);
      // Nor does a pinned square of another revision.
      LakePackCoverage.locator = _narrowLake(level: 439.3);
      expect(await offline.getGrid(site), isNull);
    });

    test('offline, a lake site takes a square the lake crosses off its '
        'centre, pinned in the next cell', () async {
      // Cell 46.60/14.06: its centre lies 500 m south of the shore, so the
      // region keyed the square by the lake crossing it.
      final square = BathymetryRepository.cellPoint((lat: 46.60, lon: 14.06));
      final squareKey = BathymetryRepository.keyFor(square);
      expect(squareKey, startsWith('46.60,14.06@8000v6@near:at-test:'));
      await repo(
        ScriptedSource(() => BathymetryResolution.ok(wetGrid())),
      ).getGrid(square);
      await BathymetryRegionPinStore(db).pin('region', [squareKey]);
      // A lake site in the cell north, never viewed, its corner prefix
      // pinned by nothing.
      const site = GeoPoint(46.621, 14.075);
      expect(BathymetryRepository.keyFor(site), contains('@lake:at-test:'));
      final offline = repo(
        ScriptedSource(() => const BathymetryResolution.transientFailure()),
      );
      expect(await offline.getGrid(site), isNotNull);
    });

    test('every grid request runs onRead, cache hits included', () async {
      var reads = 0;
      final r = BathymetryRepository(
        db: db,
        resolver: BathymetryResolver(sources: [CenterRecordingSource()]),
        onRead: () => reads++,
      );
      await r.getGrid(shoreSite);
      await r.getGrid(shoreSite); // served from the cache
      await r.getGridForSpan(shoreSite, 500);
      expect(reads, 3);
    });

    test('the sweep judges a lake key only against known coverage', () {
      final key = BathymetryRepository.keyFor(shoreSite);
      expect(BathymetryRepository.isCurrentKey(key), isTrue);
      LakePackCoverage.locator = null;
      expect(BathymetryRepository.isCurrentKey(key), isTrue);
      LakePackCoverage.locator = _narrowLake(level: 439.3);
      expect(BathymetryRepository.isCurrentKey(key), isFalse);
    });
  });

  group('BathymetryRepository.clearAllExceptSource', () {
    test('deletes rows from other sources and rows with no sourceId at all, '
        'leaving only rows attributed to the given source', () async {
      final swissRepo = repo(
        ScriptedSource(() {
          final g = wetGrid();
          return BathymetryResolution.ok(
            BathymetryGrid(
              originLat: g.originLat,
              originLon: g.originLon,
              cellSizeLatDeg: g.cellSizeLatDeg,
              cellSizeLonDeg: g.cellSizeLonDeg,
              rows: g.rows,
              cols: g.cols,
              depthsMeters: g.depthsMeters,
              sourceId: 'swissbathy3d',
              resolutionMeters: g.resolutionMeters,
              fetchedAt: g.fetchedAt,
            ),
          );
        }),
      );
      final otherRepo = repo(
        ScriptedSource(() => BathymetryResolution.ok(wetGrid())),
      );
      // A definitive "no water here" negative: a global source found dry
      // land, so the row is cached with no sourceId at all (see _load()'s
      // 'empty' branch).
      final dryRepo = repo(
        ScriptedSource(() => const BathymetryResolution.empty()),
      );

      await swissRepo.getGrid(betlis);
      await otherRepo.getGrid(bonaire);
      await dryRepo.getGrid(murgWest);

      await swissRepo.clearAllExceptSource('swissbathy3d');

      expect(await swissRepo.hasCachedAnswer(betlis), isTrue);
      expect(await otherRepo.hasCachedAnswer(bonaire), isFalse);
      expect(await dryRepo.hasCachedAnswer(murgWest), isFalse);
    });
  });
}
