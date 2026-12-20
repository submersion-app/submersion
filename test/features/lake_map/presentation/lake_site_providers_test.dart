import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_feature_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';

import 'lake_map_fixtures.dart';

void main() {
  test('a reckoned path becomes WGS84 points from its start, with times', () {
    const start = GeoPoint(47.25, 8.66);
    final lake = lakePathOf(
      id: 'dive-1',
      start: start,
      active: true,
      path: const ReckonedPath(
        points: [
          ReckonedPoint(east: 0, north: 0, depth: 0, timeSeconds: 0),
          ReckonedPoint(east: 100, north: 0, depth: 12, timeSeconds: 300),
          ReckonedPoint(east: 100, north: -50, depth: 20, timeSeconds: 900),
        ],
        provenance: PathProvenance.deadReckoned,
        minEast: 0,
        maxEast: 100,
        minNorth: -50,
        maxNorth: 0,
        maxDepth: 20,
        durationSeconds: 900,
      ),
    );
    expect(lake.id, 'dive-1');
    expect(lake.active, isTrue);
    expect(lake.timesSeconds, [0, 300, 900]);
    expect(lake.points.first.latitude, start.latitude);
    expect(lake.points.first.longitude, start.longitude);
    expect(lake.points[1].depthMeters, 12);
    // Back to metres: the same offsets the path was reckoned in.
    final second = enuOffsetMeters(
      start,
      GeoPoint(lake.points[1].latitude, lake.points[1].longitude),
    );
    expect(second.east, closeTo(100, 0.01));
    expect(second.north, closeTo(0, 0.01));
    final third = enuOffsetMeters(
      start,
      GeoPoint(lake.points[2].latitude, lake.points[2].longitude),
    );
    expect(third.north, closeTo(-50, 0.01));
  });

  group('site providers', () {
    const inLake = DiveSite(
      id: 'site-in',
      name: 'In the lake',
      location: GeoPoint(47.05, 9.05),
    );
    const noPosition = DiveSite(id: 'site-none', name: 'No position');
    const path = ReckonedPath(
      points: [
        ReckonedPoint(east: 0, north: 0, depth: 0, timeSeconds: 0),
        ReckonedPoint(east: 20, north: 10, depth: 15, timeSeconds: 600),
      ],
      provenance: PathProvenance.deadReckoned,
      minEast: 0,
      maxEast: 20,
      minNorth: 0,
      maxNorth: 10,
      maxDepth: 15,
      durationSeconds: 600,
    );

    ProviderContainer container({
      Future<LakeLocator?> Function()? live,
      Future<LakeLocator?> Function()? kept,
      ({ReckonedPath path, GeoPoint? anchorPoint, bool hasLinkedRoute})?
      activeSource,
    }) {
      final c = ProviderContainer(
        overrides: [
          siteProvider.overrideWith(
            (ref, id) async => switch (id) {
              'site-in' => inLake,
              'site-none' => noPosition,
              _ => null,
            },
          ),
          lakeLocatorProvider.overrideWith(
            (ref) => (live ?? () async => lakeLocator(lakeManifest()))(),
          ),
          lakeKeptLocatorProvider.overrideWith(
            (ref) => (kept ?? () async => null)(),
          ),
          lakeSitesProvider.overrideWith((ref, id) async => [inLake]),
          siteFeaturesProvider.overrideWith((ref, id) async => const []),
          siteActivePathSourceProvider.overrideWith(
            (ref, request) async => activeSource,
          ),
        ],
      );
      addTearDown(c.dispose);
      // Kept alive as the pane keeps them: the site's lake is answered
      // again once the pack loads, which disposes an unwatched provider.
      for (final id in ['site-in', 'site-none', 'gone']) {
        c.listen(siteLakeProvider(id), (_, _) {});
      }
      for (final isolate in [true, false]) {
        c.listen(
          lakeSiteOverlayProvider((siteId: 'site-in', isolatePaths: isolate)),
          (_, _) {},
        );
      }
      return c;
    }

    test('a site in a pack lake finds its water', () async {
      final c = container();
      expect((await c.read(siteLakeProvider('site-in').future))?.id, 'ch-test');
      expect(await c.read(siteLakeProvider('site-none').future), isNull);
      expect(await c.read(siteLakeProvider('gone').future), isNull);
    });

    test('a failing lookup keeps the seascape instead of failing', () async {
      final c = container(
        live: () async => throw StateError('pack unreadable'),
        kept: () async => throw StateError('kept copy unreadable'),
      );
      expect(await c.read(siteLakeProvider('site-in').future), isNull);
    });

    test('a pack still loading answers from the kept copy at once', () async {
      final c = container(
        live: () => Completer<LakeLocator?>().future,
        kept: () async => lakeLocator(lakeManifest()),
      );
      expect(
        (await c
                .read(siteLakeProvider('site-in').future)
                .timeout(const Duration(seconds: 5)))
            ?.id,
        'ch-test',
      );
    });

    test('with nothing kept a pack still loading keeps the seascape, and the '
        'answer follows once it has loaded', () async {
      final loading = Completer<LakeLocator?>();
      final c = container(live: () => loading.future);
      final sub = c.listen(siteLakeProvider('site-in'), (_, _) {});
      addTearDown(sub.close);
      expect(
        await c
            .read(siteLakeProvider('site-in').future)
            .timeout(const Duration(seconds: 5)),
        isNull,
      );
      loading.complete(lakeLocator(lakeManifest()));
      await Future<void>.delayed(Duration.zero);
      expect((await c.read(siteLakeProvider('site-in').future))?.id, 'ch-test');
    });

    test('the overlay of a site in a lake: centre, sites, no paths when '
        'one is played back', () async {
      final c = container();
      final overlay = await c.read(
        lakeSiteOverlayProvider((siteId: 'site-in', isolatePaths: true)).future,
      );
      expect(overlay, isNotNull);
      expect(overlay!.water.id, 'ch-test');
      expect(overlay.center, inLake.location);
      expect(overlay.sites.single.id, 'site-in');
      expect(overlay.paths, isEmpty);
      expect(overlay.features, isEmpty);
    });

    test('a site in no lake has no overlay', () async {
      final c = container(live: () async => null);
      expect(
        await c.read(
          lakeSiteOverlayProvider((
            siteId: 'site-in',
            isolatePaths: true,
          )).future,
        ),
        isNull,
      );
    });

    test('the played-back path starts at its anchor, or at the site', () async {
      const request = (
        siteId: 'site-in',
        pathId: 'dive-1',
        source: PathOverlaySource.dive,
        isolatePaths: true,
      );
      final anchored = await container(
        activeSource: (
          path: path,
          anchorPoint: const GeoPoint(47.06, 9.06),
          hasLinkedRoute: true,
        ),
      ).read(lakeActivePathProvider(request).future);
      expect(anchored!.path.active, isTrue);
      expect(anchored.path.points.first.latitude, 47.06);
      expect(anchored.hasLinkedRoute, isTrue);

      final atSite = await container(
        activeSource: (path: path, anchorPoint: null, hasLinkedRoute: false),
      ).read(lakeActivePathProvider(request).future);
      expect(atSite!.path.points.first.latitude, inLake.location!.latitude);

      expect(
        await container().read(lakeActivePathProvider(request).future),
        isNull,
        reason: 'no usable path',
      );
    });
  });
}
