import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_reset_providers.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/data/bathymetry_resolver.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_source.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/data/sea_terrain.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';

import '../../domain/terrain/sea/sea_fixtures.dart';
import '../lake_map_fixtures.dart';

const place = GeoPoint(10.013, 20.017);

void main() {
  /// A container with [overrides], whose sea ground for [place] stays
  /// watched for the test.
  ProviderContainer container(List<Override> overrides) {
    final c = ProviderContainer(overrides: overrides);
    addTearDown(c.dispose);
    return c;
  }

  final gridReads = <({double lat, double lon})>[];
  Override gridOf(BathymetryGrid? Function() answer) =>
      bathymetryGridProvider.overrideWith((ref, cell) async {
        gridReads.add(cell);
        return answer();
      });
  final someGrid = grid(south: 10, west: 20, depth: (_, _) => 5);

  setUp(gridReads.clear);

  test('with the flag off no place is a sea ground, and its grid is never '
      'read', () async {
    final c = container([
      seaTerrainOfferedProvider.overrideWithValue(false),
      gridOf(() => someGrid),
    ]);
    c.listen(seaGroundAtProvider(place), (_, _) {});
    expect(await c.read(seaGroundAtProvider(place).future), isNull);
    expect(gridReads, isEmpty);
  });

  test('the flag is on unless the build turns it off, and needs the lake '
      'map and a device that can draw it', () {
    expect(seaTerrainFlag, isTrue);
    bool offered({bool lakeMap = true, bool canDraw = true}) => container([
      lakeMapOfferedProvider.overrideWithValue(lakeMap),
      lakeRendererAvailableProvider.overrideWithValue(canDraw),
    ]).read(seaTerrainOfferedProvider);
    expect(offered(), isTrue);
    expect(offered(lakeMap: false), isFalse);
    // Known before any view was tried: no view starts only to fail.
    expect(offered(canDraw: false), isFalse);
  });

  test('a place whose own square has data is a sea ground', () async {
    final c = container([
      seaTerrainOfferedProvider.overrideWithValue(true),
      gridOf(() => someGrid),
      lakeNetworkProvider.overrideWith((ref) => const Stream.empty()),
    ]);
    c.listen(seaGroundAtProvider(place), (_, _) {});
    expect(
      await c.read(seaGroundAtProvider(place).future),
      const SeaGround(place),
    );
    expect(gridReads, [BathymetryRepository.quantize(place)]);
  });

  test('a place the lake renderer cannot draw around is none, and its grid '
      'is never read', () async {
    final c = container([
      seaTerrainOfferedProvider.overrideWithValue(true),
      gridOf(() => someGrid),
      lakeNetworkProvider.overrideWith((ref) => const Stream.empty()),
    ]);
    // Beside the antimeridian, and at the pole.
    for (final far in const [GeoPoint(-16.8, 179.97), GeoPoint(90, 0)]) {
      c.listen(seaGroundAtProvider(far), (_, _) {});
      expect(
        await c.read(seaGroundAtProvider(far).future),
        isNull,
        reason: '$far',
      );
    }
    expect(gridReads, isEmpty);
  });

  test('a place without a grid is none', () async {
    final c = container([
      seaTerrainOfferedProvider.overrideWithValue(true),
      gridOf(() => null),
      lakeNetworkProvider.overrideWith((ref) => const Stream.empty()),
    ]);
    c.listen(seaGroundAtProvider(place), (_, _) {});
    expect(await c.read(seaGroundAtProvider(place).future), isNull);
  });

  test('a sea terrain that failed is none until the network returns', () async {
    final network = StreamController<NetworkKind>();
    addTearDown(network.close);
    final c = container([
      seaTerrainOfferedProvider.overrideWithValue(true),
      gridOf(() => someGrid),
      lakeNetworkProvider.overrideWith((ref) => network.stream),
    ]);
    const ground = SeaGround(place);
    c.listen(seaGroundAtProvider(place), (_, _) {});
    Future<SeaGround?> now() async {
      await pumpEventQueue();
      return c.read(seaGroundAtProvider(place).future);
    }

    network.add(NetworkKind.offline);
    expect(await now(), ground);
    final miss = c.read(seaTerrainMissNotifierProvider(ground.id).notifier);

    miss.report(blank: false);
    expect(c.read(seaTerrainUnavailableProvider(ground.id)), isTrue);
    expect(await now(), isNull);
    network.add(NetworkKind.unmetered);
    expect(await now(), ground, reason: 'in reach again');

    // A terrain that answered, with nothing to draw, would answer the same.
    miss.report(blank: true);
    expect(await now(), isNull);
    network
      ..add(NetworkKind.offline)
      ..add(NetworkKind.cellular);
    expect(await now(), isNull);
  });

  test('a site is a sea ground through its location, and none without '
      'one', () async {
    final c = container([
      seaTerrainOfferedProvider.overrideWithValue(true),
      gridOf(() => someGrid),
      lakeNetworkProvider.overrideWith((ref) => const Stream.empty()),
      siteProvider.overrideWith(
        (ref, id) async => switch (id) {
          'here' => const DiveSite(id: 'here', name: 'Wall', location: place),
          'nowhere' => const DiveSite(id: 'nowhere', name: 'No position'),
          _ => null,
        },
      ),
    ]);
    for (final id in ['here', 'nowhere', 'gone']) {
      c.listen(siteSeaGroundProvider(id), (_, _) {});
    }
    expect(
      await c.read(siteSeaGroundProvider('here').future),
      const SeaGround(place),
    );
    expect(await c.read(siteSeaGroundProvider('nowhere').future), isNull);
    expect(await c.read(siteSeaGroundProvider('gone').future), isNull);
  });

  test('the sites near a place are the diver\'s within 30 km', () async {
    DiveSite at(String id, double kmNorth) => DiveSite(
      id: id,
      name: id,
      location: GeoPoint(place.latitude + kmNorth / 111.32, place.longitude),
    );
    final c = container([
      sitesProvider.overrideWith(
        (ref) async => [
          at('near', 1),
          at('edge', 29),
          at('far', 31),
          const DiveSite(id: 'nowhere', name: 'No position'),
        ],
      ),
    ]);
    c.listen(sitesNearProvider(place), (_, _) {});
    final near = await c.read(sitesNearProvider(place).future);
    expect(near.map((s) => s.id), ['near', 'edge']);
  });

  test('the sites near a place count across the antimeridian', () async {
    // Taveuni straddles it.
    const east = GeoPoint(-16.8, 179.95), west = GeoPoint(-16.8, -179.95);
    final c = container([
      sitesProvider.overrideWith(
        (ref) async => const [
          DiveSite(id: 'east', name: 'east', location: east),
          DiveSite(id: 'west', name: 'west', location: west),
        ],
      ),
    ]);
    for (final place in [east, west]) {
      c.listen(sitesNearProvider(place), (_, _) {});
      final near = await c.read(sitesNearProvider(place).future);
      expect(near.map((s) => s.id), ['east', 'west'], reason: '$place');
    }
  });

  test('a ground names its terrain', () {
    Future<SeaSquareAnswer> noWater(SeaCell _) async => dry;
    expect(
      const SeaGround(place).id,
      seaTerrainOf(place, load: noWater, loadPatch: (_, _) async => dry).id,
    );
    expect(const SeaGround(place), const SeaGround(GeoPoint(10.013, 20.017)));
    // One terrain is one ground: a place a few centimetres off, as a sync
    // may bring it, is the same scene on the same terrain.
    expect(
      const SeaGround(place),
      const SeaGround(GeoPoint(10.0130001, 20.017)),
    );
    expect(
      const SeaGround(place),
      isNot(const SeaGround(GeoPoint(10.014, 20.017))),
    );
    final water = lakeWater();
    expect(LakeGround(water).id, water.id);
    expect(LakeGround(water), LakeGround(water));
  });

  test('with a repository the loaders read through it, and a square the '
      'grid provider holds is used as it is', () async {
    final db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    final spans = <double>[];
    final held = grid(south: 10, west: 20, depth: (_, _) => 5);
    final c = container([
      bathymetryRepositoryProvider.overrideWith(
        (ref) => BathymetryRepository(
          db: db,
          resolver: BathymetryResolver(
            sources: [
              _Source((span) {
                spans.add(span);
                return grid(south: 10, west: 20, depth: (_, _) => 9);
              }),
            ],
          ),
        ),
      ),
      gridOf(() => held),
    ]);
    final cell = BathymetryRepository.quantize(place);
    final load = c.read(seaSquareLoaderProvider)!;
    // Nobody has read the square yet: the repository is asked for it.
    final fetched = await load(cell);
    expect(fetched.grid, isNotNull);
    expect(fetched.settled, isTrue);
    expect(spans, [BathymetryResolver.defaultSpanMeters]);

    // Whoever chose the sea terrain has read it since: no second request.
    await c.read(bathymetryGridProvider(cell).future);
    expect((await load(cell)).grid, same(held));
    expect(spans, hasLength(1));

    // A patch is asked for at the place, for its stage's span.
    final stage = seaPatchStages().last;
    final patch = await c.read(seaPatchLoaderProvider)!(place, stage);
    expect(patch.grid, isNotNull);
    expect(spans.last, stage.spanMeters);
  });

  test('clearing the map data lets go of a fallback the loader '
      'remembered', () async {
    final db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    var bestIsUp = false;
    final asked = <String>[];
    final c = container([
      bathymetryRepositoryProvider.overrideWith(
        (ref) => BathymetryRepository(
          db: db,
          resolver: BathymetryResolver(
            sources: [
              _Source((span) {
                asked.add('best');
                if (!bestIsUp) throw const BathymetryFetchException('down');
                return grid(south: 10, west: 20, depth: (_, _) => 7);
              }, id: 'best'),
              _Source((span) {
                asked.add('lesser');
                return grid(south: 10, west: 20, depth: (_, _) => 3);
              }, id: 'lesser'),
            ],
          ),
        ),
      ),
    ]);
    final cell = BathymetryRepository.quantize(place);
    final load = c.read(seaSquareLoaderProvider)!;
    expect((await load(cell)).settled, isFalse, reason: 'a fallback');
    await load(cell);
    expect(asked, ['best', 'lesser'], reason: 'remembered, not asked again');

    bestIsUp = true;
    c.read(bathymetryCacheGenerationProvider.notifier).state++;
    expect((await load(cell)).settled, isTrue);
    expect(asked.last, 'best');
  });

  test('a grid that is being read again is not taken as held', () async {
    final db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    final held = grid(south: 10, west: 20, depth: (_, _) => 5);
    Completer<BathymetryGrid?>? reading;
    final c = container([
      bathymetryRepositoryProvider.overrideWith(
        (ref) => BathymetryRepository(
          db: db,
          resolver: BathymetryResolver(
            sources: [
              _Source((_) => grid(south: 10, west: 20, depth: (_, _) => 9)),
            ],
          ),
        ),
      ),
      bathymetryGridProvider.overrideWith(
        (ref, cell) => reading?.future ?? Future.value(held),
      ),
    ]);
    final cell = BathymetryRepository.quantize(place);
    final load = c.read(seaSquareLoaderProvider)!;
    c.listen(bathymetryGridProvider(cell), (_, _) {});
    await c.read(bathymetryGridProvider(cell).future);
    expect((await load(cell)).grid, same(held));

    // The map data was cleared and the square is being read again, as the
    // clear providers leave it: what the provider still shows meanwhile is
    // what was cleared.
    reading = Completer();
    c.read(bathymetryCacheGenerationProvider.notifier).state++;
    c.invalidate(bathymetryGridProvider(cell));
    expect(c.read(bathymetryGridProvider(cell)).isLoading, isTrue);
    final meanwhile = await load(cell);
    expect(meanwhile.grid, isNotNull);
    expect(meanwhile.grid, isNot(same(held)));
    reading.complete(held);
  });

  test('the loaders are null without a repository', () {
    final c = container([bathymetryRepositoryProvider.overrideWithValue(null)]);
    expect(c.read(seaSquareLoaderProvider), isNull);
    expect(c.read(seaPatchLoaderProvider), isNull);
  });
}

/// A bathymetry source that answers every request from [answer], given the
/// span asked for.
class _Source implements BathymetrySource {
  _Source(this.answer, {this.id = 'test'});

  final BathymetryGrid Function(double spanMeters) answer;

  @override
  final String id;
  @override
  bool get global => true;
  @override
  double get minKnownFraction => 0.60;
  @override
  Future<SourceCapability?> probe(GeoPoint center) async =>
      const SourceCapability(cellSizeMeters: 100, detail: 'fake');
  @override
  Future<BathymetryGrid> fetch(
    GeoPoint c, {
    required double spanMeters,
  }) async => answer(spanMeters);
}
