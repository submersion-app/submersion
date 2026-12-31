import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_reset_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_tile_source.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/ground_terrain.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';

import '../../domain/terrain/sea/sea_fixtures.dart';
import '../lake_map_fixtures.dart';

const place = GeoPoint(10.013, 20.017);

void main() {
  ProviderContainer container(List<Override> overrides) {
    final c = ProviderContainer(overrides: overrides);
    addTearDown(c.dispose);
    return c;
  }

  List<Override> lake({
    LakePackManifest? copy,
    bool copyFails = false,
    bool repositoryFails = false,
    bool noRepository = false,
  }) => [
    lakeTileRepositoryProvider.overrideWith((ref) async {
      if (repositoryFails) throw StateError('no cache');
      return noRepository
          ? null
          : LakeTileRepository(cache: LakeTileCache(Directory.systemTemp));
    }),
    offlineLakeCopyProvider.overrideWith((ref, id) async {
      if (copyFails) throw StateError('no store');
      return copy;
    }),
    lakePackManifestProvider.overrideWith((ref) async => lakeManifest()),
    lakeNetworkProvider.overrideWith(
      (ref) => Stream.value(NetworkKind.unmetered),
    ),
  ];

  /// What [ground] resolves to once everything it waits for has answered.
  Future<AsyncValue<GroundTerrain>> settled(
    ProviderContainer c,
    SceneGround ground,
  ) async {
    c.listen(groundTerrainProvider(ground), (_, _) {});
    await pumpEventQueue();
    return c.read(groundTerrainProvider(ground));
  }

  Future<GroundTerrain?> resolve(
    ProviderContainer c,
    SceneGround ground,
  ) async => (await settled(c, ground)).value;

  group('a lake ground', () {
    final water = lakeWater(shoreSourceId: 'shore');

    test('resolves to the lake\'s terrain and credit', () async {
      final c = container(lake());
      await c.read(lakePackManifestProvider.future);
      final terrain = (await resolve(c, LakeGround(water)))!;
      expect(terrain.world.id, water.id);
      expect(terrain.world.revision, LakePackCoverage.revisionOf(water));
      expect(terrain.world.bounds, water.bbox);
      expect(terrain.water, water);
      expect(
        terrain.credit.value,
        lakeCreditOf(water, published: lakeManifest(), copy: null),
      );
      expect(terrain.credit.value.map((s) => s.attribution), [
        'Survey A',
        'Survey B',
      ]);
    });

    test('draws an offline copy of another revision in place of the '
        'published archive', () async {
      final kept = water.copyWith(
        asset: water.asset.copyWith(sha256: 'b' * 64),
        minZoom: 11,
      );
      final c = container(lake(copy: lakeCopy(kept, attribution: 'Old')));
      await c.read(lakePackManifestProvider.future);
      final terrain = (await resolve(c, LakeGround(water)))!;
      expect(terrain.water, kept);
      expect(terrain.world.revision, LakePackCoverage.revisionOf(kept));
      expect(terrain.world.rootZoom, 11);
      expect(terrain.credit.value.single.attribution, 'Old');
    });

    test('whose parts are already known is resolved at once', () async {
      final c = container(lake());
      await settled(c, LakeGround(water));
      // Another water of the same pack: the store is there, its copy known.
      final other = lakeWater(id: 'ch-alpha', name: 'Alphasee');
      c.listen(offlineLakeCopyProvider(other.id), (_, _) {});
      await pumpEventQueue();
      c.listen(groundTerrainProvider(LakeGround(other)), (_, _) {});
      expect(c.read(groundTerrainProvider(LakeGround(other))).hasValue, isTrue);
    });

    test('whose copy cannot be read draws the published archive', () async {
      final c = container(lake(copyFails: true));
      final terrain = (await resolve(c, LakeGround(water)))!;
      expect(terrain.water, water);
    });

    test('without a tile repository yet is not ready, and with a failed '
        'one an error', () async {
      final waiting = await settled(
        container(lake(noRepository: true)),
        LakeGround(water),
      );
      expect(waiting.isLoading, isTrue);
      expect(waiting.hasValue, isFalse);
      final failed = await settled(
        container(lake(repositoryFails: true)),
        LakeGround(water),
      );
      expect(failed.hasError, isTrue);
      expect(failed.hasValue, isFalse);
    });
  });

  group('a sea ground', () {
    const ground = SeaGround(place);
    Future<SeaSquareAnswer> fromGmrt(SeaCell cell) async => SeaSquareAnswer(
      grid(
        south: cell.lat,
        west: cell.lon,
        depth: (_, _) => 12,
        sourceId: 'gmrt',
      ),
      settled: true,
    );
    List<Override> sea() => [
      seaSquareLoaderProvider.overrideWithValue(fromGmrt),
      seaPatchLoaderProvider.overrideWithValue((_, _) async => dry),
    ];

    test('resolves to the sea terrain, with a credit that follows its '
        'views', () async {
      final c = container(sea());
      final terrain = (await resolve(c, ground))!;
      expect(terrain.world.id, ground.id);
      expect(terrain.world.waterLevelM, 0);
      expect(terrain.water, isNull);
      expect(terrain.credit.value, isEmpty);

      final a = terrain.world.openTiles(), b = terrain.world.openTiles();
      await pumpEventQueue();
      expect(terrain.credit.value.map((s) => s.id), ['gmrt']);
      a.close();
      await pumpEventQueue();
      expect(terrain.credit.value.map((s) => s.id), ['gmrt']);
      b.close();
      // Not from inside the close: a view closes its tiles while the widget
      // tree is being taken down.
      expect(terrain.credit.value.map((s) => s.id), ['gmrt']);
      await pumpEventQueue();
      expect(terrain.credit.value, isEmpty);
    });

    SeaSquareLoader from(String sourceId) =>
        (cell) async => SeaSquareAnswer(
          grid(
            south: cell.lat,
            west: cell.lon,
            depth: (_, _) => 12,
            sourceId: sourceId,
          ),
          settled: true,
        );

    test('a lake pack grid is credited anew once the coverage is '
        'known', () async {
      final previous = LakePackCoverage.locator;
      addTearDown(() => LakePackCoverage.locator = previous);
      LakePackCoverage.locator = null;
      final coverage = _LateCoverage();
      final c = container([
        seaSquareLoaderProvider.overrideWithValue(
          from('lakepack:bathy:ch-test:1'),
        ),
        seaPatchLoaderProvider.overrideWithValue((_, _) async => dry),
        lakeLocatorProvider.overrideWith(() => coverage),
      ]);
      await c.read(lakeLocatorProvider.future);
      final terrain = (await resolve(c, ground))!;
      final tiles = terrain.world.openTiles();
      addTearDown(tiles.close);
      await pumpEventQueue();
      // A cached grid can be drawn before the coverage is read: named,
      // and nothing more is known of it.
      expect(terrain.credit.value.single.url.hasScheme, isFalse);

      final locator = lakeLocator(lakeManifest());
      LakePackCoverage.locator = locator;
      coverage.arrive(locator);
      await pumpEventQueue();
      expect(terrain.credit.value.map((s) => s.attribution), [
        'Survey A',
        'Survey B',
      ]);
    });

    test('a grid read from an offline copy is credited from the copy once '
        'its entry is read', () async {
      final previous = LakePackCoverage.locator;
      addTearDown(() => LakePackCoverage.locator = previous);
      LakePackCoverage.locator = lakeLocator(lakeManifest());
      final current = lakeWater();
      final copy = lakeCopy(
        current.copyWith(asset: current.asset.copyWith(sha256: 'b' * 64)),
        attribution: 'Old survey',
      );
      final entry = Completer<LakePackManifest?>();
      final c = container([
        seaSquareLoaderProvider.overrideWithValue(
          from('lakepack:bathy:ch-test:${'b' * 12}-399.0'),
        ),
        seaPatchLoaderProvider.overrideWithValue((_, _) async => dry),
        lakeCoverage(lakeManifest()),
        offlineLakeCopyProvider.overrideWith((ref, id) => entry.future),
      ]);
      final terrain = (await resolve(c, ground))!;
      final tiles = terrain.world.openTiles();
      addTearDown(tiles.close);
      await pumpEventQueue();
      // Until the copy's entry is read, what is published stands in.
      expect(terrain.credit.value.map((s) => s.attribution), [
        'Survey A',
        'Survey B',
      ]);
      entry.complete(copy);
      await pumpEventQueue();
      expect(terrain.credit.value.map((s) => s.attribution), ['Old survey']);
    });

    test('a place a few centimetres off is the same ground, so a running '
        'view keeps its terrain and its credit', () async {
      final c = container(sea());
      final terrain = (await resolve(c, ground))!;
      final tiles = terrain.world.openTiles();
      addTearDown(tiles.close);
      await pumpEventQueue();
      expect(terrain.credit.value.map((s) => s.id), ['gmrt']);

      const moved = SeaGround(GeoPoint(10.0130001, 20.017));
      expect(moved.id, ground.id);
      final after = (await resolve(c, moved))!;
      expect(after, same(terrain));
      expect(after.credit.value.map((s) => s.id), ['gmrt']);
    });

    test('after the map data is cleared it resolves to another revision '
        'of the terrain, so a mounted scene starts a view anew', () async {
      final c = container(sea());
      final sub = c.listen(groundTerrainProvider(ground), (_, _) {});
      addTearDown(sub.close);
      final before = sub.read().value!;
      c.read(bathymetryCacheGenerationProvider.notifier).state++;
      final after = sub.read().value!;
      expect(after.world.id, before.world.id);
      expect(after.world.revision, isNot(before.world.revision));
    });

    test('without loaders is an error', () async {
      final c = container([
        seaSquareLoaderProvider.overrideWithValue(null),
        seaPatchLoaderProvider.overrideWithValue(null),
      ]);
      final failed = await settled(c, ground);
      expect(failed.hasError, isTrue);
      expect(failed.error, isStateError);
    });
  });

  testWidgets('a view that closes while another scene shows the credit '
      'leaves that scene in order', (tester) async {
    // The card on the site page shows the credit; the full screen view of
    // the same place holds a square from another source, and is closed.
    const ground = SeaGround(place);
    var asks = 0;
    final showSecond = ValueNotifier(true);
    addTearDown(showSecond.dispose);
    TerrainTileSource? first, second;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          seaSquareLoaderProvider.overrideWithValue(
            (cell) async => SeaSquareAnswer(
              grid(
                south: cell.lat,
                west: cell.lon,
                depth: (_, _) => 12,
                sourceId: asks++ == 0 ? 'gmrt' : 'emodnet',
              ),
              settled: true,
            ),
          ),
          seaPatchLoaderProvider.overrideWithValue((_, _) async => dry),
        ],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Consumer(
            builder: (context, ref, _) {
              final terrain = ref.watch(groundTerrainProvider(ground)).value!;
              first ??= terrain.world.openTiles();
              second ??= terrain.world.openTiles();
              return Column(
                children: [
                  ValueListenableBuilder(
                    valueListenable: terrain.credit,
                    builder: (context, sources, _) =>
                        Text(sources.map((s) => s.id).join(',')),
                  ),
                  ValueListenableBuilder(
                    valueListenable: showSecond,
                    builder: (context, show, _) =>
                        show ? _ClosesItsTiles(second!) : const SizedBox(),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('gmrt,emodnet'), findsOneWidget);

    showSecond.value = false;
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump();
    expect(find.text('gmrt'), findsOneWidget);
    first!.close();
    await tester.pump();
  });

  group('reportGroundStatus', () {
    testWidgets('a failed sea view is the sea terrain\'s miss, a failed '
        'lake view the lake\'s', (tester) async {
      late WidgetRef ref;
      const ground = SeaGround(place);
      final water = lakeWater();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...lake(),
            seaSquareLoaderProvider.overrideWithValue((_) async => dry),
            seaPatchLoaderProvider.overrideWithValue((_, _) async => dry),
          ],
          child: Consumer(
            builder: (context, r, _) {
              ref = r;
              // Watched, as a chooser watches them.
              r.watch(seaTerrainMissNotifierProvider(ground.id));
              r.watch(lakeTerrainMissNotifierProvider(water.id));
              r.watch(lakeRendererUnsupportedProvider);
              r.watch(groundTerrainProvider(ground));
              r.watch(groundTerrainProvider(LakeGround(water)));
              return const SizedBox();
            },
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Consumer)),
      );
      await tester.pump();
      final sea = container.read(groundTerrainProvider(ground)).value!;
      final drawn = container
          .read(groundTerrainProvider(LakeGround(water)))
          .value!;

      for (final quiet in [LakeViewStatus.starting, LakeViewStatus.ready]) {
        reportGroundStatus(ref, ground, sea, quiet);
        reportGroundStatus(ref, LakeGround(water), drawn, quiet);
      }
      expect(container.read(seaTerrainMissNotifierProvider(ground.id)), isNull);
      expect(container.read(lakeTerrainMissNotifierProvider(water.id)), isNull);

      reportGroundStatus(ref, ground, sea, LakeViewStatus.failed);
      expect(container.read(seaTerrainMissNotifierProvider(ground.id)), false);
      reportGroundStatus(ref, ground, sea, LakeViewStatus.empty);
      expect(container.read(seaTerrainMissNotifierProvider(ground.id)), true);

      reportGroundStatus(ref, LakeGround(water), drawn, LakeViewStatus.failed);
      expect(container.read(lakeTerrainMissNotifierProvider(water.id)), (
        archive: water.asset.sha256,
        blank: false,
      ));
      // A device without Flutter GPU (a test run is one) is remembered for
      // every view of the session.
      expect(container.read(lakeRendererUnsupportedProvider), isFalse);
      reportGroundStatus(ref, ground, sea, LakeViewStatus.unsupported);
      expect(container.read(lakeRendererUnsupportedProvider), isTrue);
    });

    testWidgets('on a device that can draw, a view that could not start is '
        'that ground\'s miss, not the end of the lake renderer for the '
        'session', (tester) async {
      late WidgetRef ref;
      const ground = SeaGround(place);
      final water = lakeWater();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...lake(),
            lakeRendererAvailableProvider.overrideWithValue(true),
            seaSquareLoaderProvider.overrideWithValue((_) async => dry),
            seaPatchLoaderProvider.overrideWithValue((_, _) async => dry),
          ],
          child: Consumer(
            builder: (context, r, _) {
              ref = r;
              r.watch(seaTerrainMissNotifierProvider(ground.id));
              r.watch(lakeTerrainMissNotifierProvider(water.id));
              r.watch(lakeRendererUnsupportedProvider);
              r.watch(groundTerrainProvider(ground));
              r.watch(groundTerrainProvider(LakeGround(water)));
              return const SizedBox();
            },
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Consumer)),
      );
      await tester.pump();
      final sea = container.read(groundTerrainProvider(ground)).value!;
      final drawn = container
          .read(groundTerrainProvider(LakeGround(water)))
          .value!;

      // Any other failed start may work the next time: the flag would hide
      // every lake and every sea site until the app is started again.
      reportGroundStatus(ref, ground, sea, LakeViewStatus.unsupported);
      expect(container.read(lakeRendererUnsupportedProvider), isFalse);
      expect(container.read(seaTerrainMissNotifierProvider(ground.id)), false);
      reportGroundStatus(
        ref,
        LakeGround(water),
        drawn,
        LakeViewStatus.unsupported,
      );
      expect(container.read(lakeRendererUnsupportedProvider), isFalse);
      expect(container.read(lakeTerrainMissNotifierProvider(water.id)), (
        archive: water.asset.sha256,
        blank: false,
      ));
    });
  });
}

/// Plays a lake view: it closes its tiles when it is disposed, as the
/// streamer does from the view's own dispose.
class _ClosesItsTiles extends StatefulWidget {
  const _ClosesItsTiles(this.tiles);

  final TerrainTileSource tiles;

  @override
  State<_ClosesItsTiles> createState() => _ClosesItsTilesState();
}

class _ClosesItsTilesState extends State<_ClosesItsTiles> {
  @override
  void dispose() {
    widget.tiles.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

/// A coverage that is not known at first and arrives later.
class _LateCoverage extends FixedLakeCoverage {
  _LateCoverage() : super(null);

  void arrive(LakeLocator locator) => state = AsyncData(locator);
}
