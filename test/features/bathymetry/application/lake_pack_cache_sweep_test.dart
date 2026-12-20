import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/bathymetry/application/lake_pack_cache_sweep.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_resolver.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_source.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/lake_pack_source.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

import '../../lake_map/presentation/lake_map_fixtures.dart';

/// Another source answering every cell with water, as GMRT would.
class _Other implements BathymetrySource {
  int fetches = 0;

  @override
  String get id => 'gmrt';
  @override
  bool get global => true;
  @override
  double get minKnownFraction => 0;
  @override
  Future<SourceCapability?> probe(GeoPoint center) async =>
      const SourceCapability(cellSizeMeters: 100, detail: 'gmrt');
  @override
  Future<BathymetryGrid> fetch(GeoPoint c, {required double spanMeters}) async {
    fetches++;
    return BathymetryGrid(
      originLat: c.latitude,
      originLon: c.longitude,
      cellSizeLatDeg: 0.004,
      cellSizeLonDeg: 0.004,
      rows: 2,
      cols: 2,
      depthsMeters: const [10, 20, 30, 40],
      sourceId: 'gmrt',
      resolutionMeters: 100,
      fetchedAt: DateTime.utc(2026, 12, 20),
    );
  }
}

void main() {
  // In the fixture lake, outside every swissBATHY3D lake box.
  const inLake = GeoPoint(47.05, 9.05);

  late LocalCacheDatabase db;
  late _Other other;
  late BathymetryRepository repository;
  late SharedPreferences preferences;

  setUp(() async {
    db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    other = _Other();
    repository = BathymetryRepository(
      db: db,
      resolver: BathymetryResolver(sources: [other]),
    );
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
  });
  tearDown(() => db.close());

  test('cells another source answered in the lakes go in two runs per '
      'manifest, once in each, not at every start', () async {
    // Each set stands for one run of the app.
    Future<void> sweep(Set<String> run) => clearRowsOutdatedByLakePack(
      repository,
      lakeLocator(lakeManifest()),
      preferences: preferences,
      sweptThisRun: run,
    );

    final first = <String>{};
    await repository.getGrid(inLake);
    await sweep(first);
    expect(await repository.hasCachedAnswer(inLake), isFalse);

    // Written after the first sweep looked (a resolve already under way),
    // and the published pack is the kept copy's manifest: no second sweep
    // in the same run.
    await repository.getGrid(inLake);
    await sweep(first);
    expect(await repository.hasCachedAnswer(inLake), isTrue);

    // The next run sweeps once more, which takes that row too.
    await sweep(<String>{});
    expect(await repository.hasCachedAnswer(inLake), isFalse);

    // From then on a cell the pack declines stays with the other source.
    await repository.getGrid(inLake);
    await sweep(<String>{});
    expect(await repository.hasCachedAnswer(inLake), isTrue);
    expect(other.fetches, 3);
  });

  test('a manifest with a new revision sweeps again', () async {
    await clearRowsOutdatedByLakePack(
      repository,
      lakeLocator(lakeManifest()),
      preferences: preferences,
    );
    await repository.getGrid(inLake);

    final base = lakeWater(shoreSourceId: 'shore');
    final revised = lakeManifest(
      waters: [
        base.copyWith(asset: base.asset.copyWith(sha256: 'b' * 64)),
        lakeWater(id: 'ch-alpha', name: 'Alphasee'),
      ],
    );
    await clearRowsOutdatedByLakePack(
      repository,
      lakeLocator(revised),
      preferences: preferences,
    );
    expect(await repository.hasCachedAnswer(inLake), isFalse);
  });

  test('without preferences the sweep runs in every run', () async {
    final locator = lakeLocator(lakeManifest());
    await repository.getGrid(inLake);
    await clearRowsOutdatedByLakePack(repository, locator);
    await repository.getGrid(inLake);
    await clearRowsOutdatedByLakePack(repository, locator);
    expect(await repository.hasCachedAnswer(inLake), isFalse);
  });

  test('the sweep key follows the outlines and the revisions', () {
    final key = LakePackSource.claimSweepKey(lakeManifest());
    expect(LakePackSource.claimSweepKey(lakeManifest()), key);
    final outlined = lakeManifest().copyWith(
      outlines: LakePackAsset(
        url: Uri.parse('https://example.org/outlines.geojson'),
        size: 1,
        sha256: 'c' * 64,
      ),
    );
    expect(LakePackSource.claimSweepKey(outlined), isNot(key));
  });
}
