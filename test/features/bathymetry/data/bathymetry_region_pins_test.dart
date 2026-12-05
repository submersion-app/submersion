import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_cache_budget.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_grid_codec.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_region_pins.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_resolver.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_source.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

BathymetryGrid _grid() => BathymetryGrid(
  originLat: 25.04,
  originLon: -80.36,
  cellSizeLatDeg: 0.004,
  cellSizeLonDeg: 0.004,
  rows: 2,
  cols: 2,
  depthsMeters: const [10, 20, 30, 40],
  sourceId: 'gmrt',
  resolutionMeters: 61,
  fetchedAt: DateTime.utc(2026, 7, 28),
);

/// A source that is always offline.
class _Offline implements BathymetrySource {
  @override
  String get id => 'offline';
  @override
  bool get global => true;
  @override
  double get minKnownFraction => 0.60;
  @override
  Future<SourceCapability?> probe(GeoPoint center) async =>
      throw Exception('no network');
  @override
  Future<BathymetryGrid> fetch(GeoPoint c, {required double spanMeters}) =>
      throw Exception('no network');
}

void main() {
  late LocalCacheDatabase db;
  late BathymetryRegionPinStore pins;
  setUp(() {
    db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    pins = BathymetryRegionPinStore(db);
  });
  tearDown(() => db.close());

  Future<void> putRow(String key, {int bytes = 50, int usedAt = 1}) => db
      .into(db.bathymetryCache)
      .insert(
        BathymetryCacheCompanion.insert(
          cacheKey: key,
          centerLat: 0,
          centerLon: 0,
          status: 'ok',
          gridBlob: Value(BathymetryGridCodec.encode(_grid())),
          gridBytes: Value(bytes),
          fetchedAt: usedAt,
          lastUsedAt: Value(usedAt),
        ),
      );

  Future<Set<String>> keys() async => {
    for (final row in await db.select(db.bathymetryCache).get()) row.cacheKey,
  };

  group('BathymetryRegionPinStore', () {
    test('a key two regions hold stays until both release it', () async {
      const old = '25.04,-80.36@8000v5'; // an earlier generation
      await putRow(old);
      await pins.pin('region-a', [old]);
      await pins.pin('region-b', [old]);

      await pins.releaseRegion('region-a');
      expect(await keys(), {old});
      expect(await pins.pinnedKeys(), {old});

      await pins.releaseRegion('region-b');
      expect(await keys(), isEmpty);
      expect(await pins.pinnedKeys(), isEmpty);
    });

    test('regions outside the keep set are released', () async {
      const old = '25.04,-80.36@8000v5';
      await putRow(old);
      await pins.pin('gone', [old]);
      await pins.pin('kept', ['25.06,-80.36@8000v5']);

      await pins.releaseRegionsExcept({'kept'});

      expect(await pins.pinnedRegionIds(), {'kept'});
      expect(await keys(), isEmpty, reason: 'the gone region held the row');
    });

    test('releasing leaves a current row to the ordinary cache', () async {
      final current = BathymetryRepository.keyFor(
        const GeoPoint(25.05, -80.35),
      );
      await putRow(current);
      await pins.pin('region-a', [current]);
      await pins.releaseRegion('region-a');
      expect(await keys(), {current});
    });
  });

  group('the byte budget', () {
    test('never evicts a pinned grid, and does not count it', () async {
      await putRow('pinned', bytes: 500, usedAt: 1);
      await putRow('loose-old', bytes: 50, usedAt: 2);
      await putRow('loose-new', bytes: 50, usedAt: 3);
      await pins.pin('region-a', ['pinned']);

      // 100 bytes of loose grids fit a 100-byte budget once the pinned 500
      // stop counting toward it.
      expect(await evictBathymetryCacheOverBudget(db, budgetBytes: 100), 0);
      expect(await keys(), {'pinned', 'loose-old', 'loose-new'});

      expect(await evictBathymetryCacheOverBudget(db, budgetBytes: 0), 2);
      expect(await keys(), {'pinned'});
    });
  });

  group('offline after a generation bump', () {
    test('an older pinned grid of the same cell is served', () async {
      const site = GeoPoint(25.05, -80.35);
      final current = BathymetryRepository.keyFor(site);
      final older = current.replaceFirst(
        BathymetryRepository.selectionGeneration,
        'v1',
      );
      await putRow(older);
      await pins.pin('region-a', [older]);

      final repo = BathymetryRepository(
        db: db,
        resolver: BathymetryResolver(sources: [_Offline()]),
      );
      final grid = await repo.getGrid(site);
      expect(grid, isNotNull);
      expect(grid!.sourceId, 'gmrt');
    });

    test('an older pinned grid of a Swiss lake is served', () async {
      // A lake key carries the lake's level after the generation
      // (`...@8000v6@419.07`), so the generation is not its last part.
      const walensee = GeoPoint(47.135503, 9.144546);
      final current = BathymetryRepository.keyFor(walensee);
      expect(current.split('@'), hasLength(3));
      final older = current.replaceFirst(
        BathymetryRepository.selectionGeneration,
        'v1',
      );
      await putRow(older);
      await pins.pin('region-a', [older]);

      final repo = BathymetryRepository(
        db: db,
        resolver: BathymetryResolver(sources: [_Offline()]),
      );
      expect(await repo.getGrid(walensee), isNotNull);
    });

    test('an unpinned older grid is not served', () async {
      const site = GeoPoint(25.05, -80.35);
      final older = BathymetryRepository.keyFor(
        site,
      ).replaceFirst(BathymetryRepository.selectionGeneration, 'v1');
      await putRow(older);

      final repo = BathymetryRepository(
        db: db,
        resolver: BathymetryResolver(sources: [_Offline()]),
      );
      expect(await repo.getGrid(site), isNull);
    });
  });

  test('a cell handed back to the repository keys the same cell', () {
    for (var i = -4500; i < 4500; i++) {
      final cell = BathymetryRepository.quantize(
        GeoPoint(i * 0.02 + 0.01, -i * 0.02 + 0.01),
      );
      final again = BathymetryRepository.quantize(
        BathymetryRepository.cellPoint(cell),
      );
      expect(again, cell, reason: '$cell');
    }
  });
}
