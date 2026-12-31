import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/dive_3d_interactive_viewport.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/scene_player_bar.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/site_lake_scene.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_scape/presentation/site_lake_pane_body.dart';

import '../../lake_map/presentation/lake_map_fixtures.dart';
import 'site_terrain_pane_test_support.dart';

void main() {
  // No Flutter GPU, at once and in every run, bundled ones included.
  setUp(withoutFlutterGpu);

  Future<List<Override>> lakeOverrides({
    required bool inLake,
    LakePackManifest? Function()? copy,
    Stream<NetworkKind>? network,
    Override? coverage,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final water = lakeWater();
    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      lakeMapOfferedProvider.overrideWithValue(true),
      siteLakeProvider.overrideWith((ref, id) async {
        if (!inLake) return null;
        // As the real one: from the release the coverage now names.
        if (coverage == null) return water;
        final locator = await ref.watch(lakeLocatorProvider.future);
        return locator?.manifest.waterById(water.id);
      }),
      lakeSiteOverlayProvider.overrideWith(
        (ref, request) async => LakeSiteOverlay(
          water: water,
          center: const GeoPoint(47.05, 9.05),
          paths: const [],
          sites: const [],
          features: const [],
        ),
      ),
      lakePackManifestProvider.overrideWith((ref) async => lakeManifest()),
      coverage ?? lakeCoverage(lakeManifest()),
      lakeTileRepositoryProvider.overrideWith(
        (ref) async =>
            LakeTileRepository(cache: LakeTileCache(Directory.systemTemp)),
      ),
      lakeMeshPoolProvider.overrideWith((ref) async => null),
      offlineLakeCopyProvider.overrideWith((ref, id) async => copy?.call()),
      lakeNetworkProvider.overrideWith(
        (ref) => network ?? Stream.value(NetworkKind.unmetered),
      ),
    ];
  }

  testWidgets('a site in a pack lake opens in the lake renderer, and a '
      'device without Flutter GPU falls back to the seascape', (tester) async {
    await tester.pumpWidget(
      page(
        readyState(),
        ownLake: true,
        extraOverrides: await lakeOverrides(inLake: true),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(SiteLakeScene), findsOneWidget);
    expect(find.byType(Dive3dInteractiveViewport), findsNothing);
    expect(
      find.byKey(const ValueKey('seascapeHomeButton')),
      findsOneWidget,
      reason: 'the way back to the start view',
    );
    // The site's own view shows the lake: it carries no link to the lake
    // map, which the site catalogue lists (issue #6219).
    expect(find.byKey(const ValueKey('seascapeOpenLakeMap')), findsNothing);
    expect(find.byIcon(Icons.open_in_full), findsNothing);

    // The test device has no Flutter GPU: the lake view reports it and the
    // pane keeps the seascape from then on.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(SiteLakeScene), findsNothing);
    expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
  });

  for (final insidePage in [false, true]) {
    testWidgets('the home button sends the lake camera to its start view '
        '(${insidePage ? 'card on the site page' : 'full screen'})', (
      tester,
    ) async {
      withRendererLoading();
      await tester.pumpWidget(
        page(
          readyState(),
          ownLake: true,
          insideScrollingPage: insidePage,
          extraOverrides: await lakeOverrides(inLake: true),
        ),
      );
      await tester.pump();
      await tester.pump();
      var asked = 0;
      tester
          .widget<LakeTerrainView>(find.byType(LakeTerrainView))
          .homeRequests!
          .addListener(() => asked++);
      await tester.tap(find.byKey(const ValueKey('seascapeHomeButton')));
      expect(asked, 1);
    });
  }

  testWidgets('a lake whose terrain could not be loaded keeps the seascape, '
      'without a camera to send home', (tester) async {
    await tester.pumpWidget(
      page(
        readyState(),
        ownLake: true,
        extraOverrides: [
          ...await lakeOverrides(inLake: true),
          lakeTerrainUnavailableProvider.overrideWith((ref, id) => true),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(SiteLakeScene), findsNothing);
    expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
    expect(find.byKey(const ValueKey('seascapeHomeButton')), findsNothing);
  });

  group('after its terrain could not be loaded, an open pane', () {
    setUp(withRendererLoading);

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }
    }

    /// Opens the pane and has its lake view report [status].
    Future<ProviderContainer> fail(
      WidgetTester tester, {
      LakePackManifest? Function()? copy,
      required Stream<NetworkKind> network,
      LakeViewStatus status = LakeViewStatus.failed,
      Override? coverage,
    }) async {
      await tester.pumpWidget(
        page(
          readyState(),
          ownLake: true,
          extraOverrides: await lakeOverrides(
            inLake: true,
            copy: copy,
            network: network,
            coverage: coverage,
          ),
        ),
      );
      await settle(tester);
      final view = find.byType(LakeTerrainView);
      final container = ProviderScope.containerOf(tester.element(view));
      tester.widget<LakeTerrainView>(view).onStatus!(status);
      await settle(tester);
      expect(find.byType(SiteLakeScene), findsNothing);
      expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
      return container;
    }

    testWidgets('shows the seascape for a lake with nothing to draw too', (
      tester,
    ) async {
      // [fail] expects the seascape in place of the lake.
      await fail(
        tester,
        network: Stream.value(NetworkKind.unmetered),
        status: LakeViewStatus.empty,
      );
    });

    LakeWater withArchive(String digit) {
      final water = lakeWater();
      return water.copyWith(asset: water.asset.copyWith(sha256: digit * 64));
    }

    testWidgets('tries an empty lake again once its archive is replaced', (
      tester,
    ) async {
      var published = lakeWater();
      final container = await fail(
        tester,
        network: Stream.value(NetworkKind.unmetered),
        status: LakeViewStatus.empty,
        coverage: lakeLocatorProvider.overrideWith(
          () => _ChangingCoverage(() => published),
        ),
      );
      // A release that leaves the archive as it is changes nothing.
      published = lakeWater().copyWith(waterLevelM: 401);
      container.invalidate(lakeLocatorProvider);
      await settle(tester);
      expect(find.byType(SiteLakeScene), findsNothing);
      published = withArchive('c');
      container.invalidate(lakeLocatorProvider);
      await settle(tester);
      expect(find.byType(SiteLakeScene), findsOneWidget);
    });

    testWidgets('keeps the seascape of an empty lake when the network '
        'changes', (tester) async {
      final network = StreamController<NetworkKind>();
      addTearDown(network.close);
      network.add(NetworkKind.offline);
      await fail(tester, network: network.stream, status: LakeViewStatus.empty);
      for (final kind in [NetworkKind.cellular, NetworkKind.unmetered]) {
        network.add(kind);
        await settle(tester);
        expect(find.byType(SiteLakeScene), findsNothing, reason: '$kind');
      }
    });

    testWidgets('keeps the seascape of an empty lake when that archive is '
        'downloaded', (tester) async {
      LakePackManifest? copy;
      final container = await fail(
        tester,
        copy: () => copy,
        network: Stream.value(NetworkKind.unmetered),
        status: LakeViewStatus.empty,
      );
      copy = lakeCopy(lakeWater());
      container.invalidate(offlineLakeCopyProvider);
      await settle(tester);
      expect(find.byType(SiteLakeScene), findsNothing);
    });

    for (final status in [LakeViewStatus.failed, LakeViewStatus.empty]) {
      testWidgets('a late "${status.name}" from the replaced archive does not '
          'count against the new one', (tester) async {
        var published = lakeWater();
        await tester.pumpWidget(
          page(
            readyState(),
            ownLake: true,
            extraOverrides: await lakeOverrides(
              inLake: true,
              coverage: lakeLocatorProvider.overrideWith(
                () => _ChangingCoverage(() => published),
              ),
            ),
          ),
        );
        await settle(tester);
        final finder = find.byType(LakeTerrainView);
        final container = ProviderScope.containerOf(tester.element(finder));
        final old = tester.widget<LakeTerrainView>(finder);
        published = withArchive('c');
        container.invalidate(lakeLocatorProvider);
        // The new release is known, but no frame was built with it yet.
        await container.read(lakeLocatorProvider.future);
        old.onStatus!(status);
        await settle(tester);
        expect(finder, findsOneWidget);
        final now = tester.widget<LakeTerrainView>(finder);
        expect(now.terrain.revision, startsWith('c' * 12));
        // The new archive's own report does count, the same status included.
        now.onStatus!(status);
        await settle(tester);
        expect(find.byType(SiteLakeScene), findsNothing);
        expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
      });
    }

    testWidgets('tries the lake again once its empty old copy is removed', (
      tester,
    ) async {
      LakePackManifest? copy = lakeCopy(withArchive('b'));
      final container = await fail(
        tester,
        copy: () => copy,
        network: Stream.value(NetworkKind.unmetered),
        status: LakeViewStatus.empty,
      );
      copy = null;
      container.invalidate(offlineLakeCopyProvider);
      await settle(tester);
      expect(find.byType(SiteLakeScene), findsOneWidget);
    });

    testWidgets('tries the lake again once the network is back', (
      tester,
    ) async {
      final network = StreamController<NetworkKind>();
      addTearDown(network.close);
      await fail(tester, network: network.stream);
      network.add(NetworkKind.offline);
      await settle(tester);
      expect(
        find.byType(SiteLakeScene),
        findsNothing,
        reason: 'the first report is no change',
      );
      network.add(NetworkKind.unmetered);
      await settle(tester);
      expect(find.byType(SiteLakeScene), findsOneWidget);
    });

    testWidgets('keeps the seascape when the network goes away', (
      tester,
    ) async {
      final network = StreamController<NetworkKind>();
      addTearDown(network.close);
      network.add(NetworkKind.unmetered);
      await fail(tester, network: network.stream);
      network.add(NetworkKind.offline);
      await settle(tester);
      expect(find.byType(SiteLakeScene), findsNothing);
    });

    testWidgets('tries the lake again once it is downloaded', (tester) async {
      LakePackManifest? copy;
      final container = await fail(
        tester,
        copy: () => copy,
        network: Stream.value(NetworkKind.unmetered),
      );
      // Another lake's download looks the copies up again too.
      container.invalidate(offlineLakeCopyProvider);
      await settle(tester);
      expect(find.byType(SiteLakeScene), findsNothing);
      copy = lakeCopy(lakeWater());
      container.invalidate(offlineLakeCopyProvider);
      await settle(tester);
      expect(find.byType(SiteLakeScene), findsOneWidget);
    });
  });

  testWidgets('a site in no pack lake keeps the seascape', (tester) async {
    await tester.pumpWidget(
      page(
        readyState(),
        ownLake: true,
        extraOverrides: await lakeOverrides(inLake: false),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(SiteLakeScene), findsNothing);
    expect(find.byType(Dive3dInteractiveViewport), findsOneWidget);
    expect(find.byKey(const ValueKey('seascapeHomeButton')), findsNothing);
  });

  testWidgets('chart mode in a lake keeps the lake view, seen from above', (
    tester,
  ) async {
    // A renderer still preparing: the lake map is offered until it is
    // known not to draw.
    withRendererLoading();
    await tester.pumpWidget(
      page(
        readyState(),
        ownLake: true,
        extraOverrides: await lakeOverrides(inLake: true),
      ),
    );
    await tester.pump();
    await tester.pump();
    LakeTerrainView view() =>
        tester.widget<LakeTerrainView>(find.byType(LakeTerrainView));
    expect(view().chart, isFalse);
    expect(view().showWater, isTrue);
    final state = tester.state(find.byType(LakeTerrainView));
    await tester.tap(find.byKey(const ValueKey('seascapeChartButton')));
    await tester.pump();
    await tester.pump();
    expect(find.byType(Dive3dInteractiveViewport), findsNothing);
    expect(view().chart, isTrue);
    expect(view().showWater, isFalse);
    expect(
      tester.state(find.byType(LakeTerrainView)),
      same(state),
      reason: 'the loaded terrain is kept',
    );
    // The home button centres the chart again.
    expect(find.byKey(const ValueKey('seascapeHomeButton')), findsOneWidget);

    // The mountain is the way back to 3D, and selected while it is shown.
    IconButton button(String key) =>
        tester.widget<IconButton>(find.byKey(ValueKey(key)));
    expect(button('seascapeTerrainButton').isSelected, isFalse);
    expect(button('seascapeChartButton').isSelected, isTrue);
    await tester.tap(find.byKey(const ValueKey('seascapeTerrainButton')));
    await tester.pump();
    expect(view().chart, isFalse);
    expect(button('seascapeTerrainButton').isSelected, isTrue);
    expect(button('seascapeChartButton').isSelected, isFalse);
  });

  /// With the renderer still loading the pane keeps the lake view.
  group('a dive played back in the lake', () {
    setUp(withRendererLoading);

    LakeActivePath path(PathProvenance provenance, {String? sourceLabel}) => (
      path: const LakeOverlayPath(
        id: 'd1',
        active: true,
        points: [
          LakeOverlayPoint(longitude: 9.05, latitude: 47.05),
          LakeOverlayPoint(longitude: 9.06, latitude: 47.06, depthMeters: 30),
        ],
        timesSeconds: [0, 600],
      ),
      provenance: provenance,
      sourceLabel: sourceLabel,
      hasLinkedRoute: false,
    );

    Future<void> pumpDive(
      WidgetTester tester, {
      required Map<String, LakeActivePath?> paths,
      String diveId = 'd1',
      List<Widget> leadingActions = const [],
    }) async {
      await tester.pumpWidget(
        page(
          readyState(),
          playbackContext: DivePlaybackContext(diveId),
          leadingActions: leadingActions,
          ownLake: true,
          extraOverrides: [
            ...await lakeOverrides(inLake: true),
            lakeActivePathProvider.overrideWith((ref, request) async {
              // A dive that is not listed cannot be read.
              if (!paths.containsKey(request.pathId)) {
                throw Exception('unreadable');
              }
              return paths[request.pathId];
            }),
          ],
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      expect(find.byType(SiteLakeScene), findsOneWidget);
    }

    const noPath = 'Not enough data to reconstruct the dive path';

    testWidgets('says where the shape of its path came from', (tester) async {
      await pumpDive(tester, paths: {'d1': path(PathProvenance.deadReckoned)});
      expect(find.text('Estimated path (dead reckoning)'), findsOneWidget);
      expect(find.byType(ScenePlayerBar), findsOneWidget);
    });

    testWidgets('has no switch for its path, which is always drawn', (
      tester,
    ) async {
      await pumpDive(tester, paths: {'d1': path(PathProvenance.deadReckoned)});
      expect(find.widgetWithText(FilterChip, 'Markers'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Dive paths'), findsNothing);
    });

    testWidgets('the site on its own still has one for its dives', (
      tester,
    ) async {
      await tester.pumpWidget(
        page(
          readyState(),
          ownLake: true,
          extraOverrides: await lakeOverrides(inLake: true),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      expect(find.byType(SiteLakeScene), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Dive paths'), findsOneWidget);
    });

    testWidgets('names the device of a recorded one', (tester) async {
      await pumpDive(
        tester,
        paths: {
          'd1': path(PathProvenance.measured, sourceLabel: 'Seacraft ENC'),
        },
      );
      expect(find.text('Recorded track (Seacraft ENC)'), findsOneWidget);
    });

    for (final width in const [240.0, 320.0, 360.0]) {
      testWidgets('its caption clears the docked card, '
          '${width.round()}px wide', (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 520));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await pumpDive(
          tester,
          paths: {'d1': null},
          leadingActions: const [
            IconButton(onPressed: null, icon: Icon(Icons.map_outlined)),
            IconButton(onPressed: null, icon: Icon(Icons.terrain)),
          ],
        );
        expect(tester.takeException(), isNull);
        final caption = tester.getRect(find.text(noPath));
        final dock = tester.getRect(
          find
              .ancestor(
                of: find.byKey(const ValueKey('seascapeAppearanceButton')),
                matching: find.byType(Card),
              )
              .first,
        );
        expect(caption.overlaps(dock), isFalse, reason: '$caption on $dock');
        expect(caption.right, lessThanOrEqualTo(width));
        expect(find.byType(ScenePlayerBar), findsNothing);
      });
    }

    testWidgets('one that cannot be read says so and stops the playback', (
      tester,
    ) async {
      final paths = {'d1': path(PathProvenance.measured)};
      double position() => tester
          .widget<SiteLakePaneBody>(find.byType(SiteLakePaneBody))
          .scrub
          .value;
      await pumpDive(tester, paths: paths);
      await tester.tap(find.byIcon(Icons.play_arrow));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(position(), isPositive);

      // On to a dive whose path cannot be read, the timeline still running.
      await pumpDive(tester, paths: paths, diveId: 'd2');
      expect(find.text(noPath), findsOneWidget);
      expect(find.byType(ScenePlayerBar), findsNothing);
      final stopped = position();
      await tester.pump(const Duration(seconds: 1));
      expect(position(), stopped);
    });
  });
}

/// Coverage of the water [published] names each time it is read.
class _ChangingCoverage extends FixedLakeCoverage {
  _ChangingCoverage(this.published) : super(null);

  final LakeWater Function() published;

  @override
  Future<LakeLocator?> build() async =>
      lakeLocator(lakeManifest(waters: [published()]));
}
