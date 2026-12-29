import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/domain/spatial/reckoned_path.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_feature_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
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
    expect(lake.markers, isEmpty);
  });

  test('markers of a recorded route keep their place on the line', () {
    final lake = lakePathOf(
      id: 'route-1',
      start: const GeoPoint(47.25, 8.66),
      path: const ReckonedPath(
        points: [
          ReckonedPoint(east: 0, north: 0, depth: 0, timeSeconds: 0),
          ReckonedPoint(east: 100, north: 0, depth: 12, timeSeconds: 300),
        ],
        provenance: PathProvenance.measured,
        minEast: 0,
        maxEast: 100,
        minNorth: 0,
        maxNorth: 0,
        maxDepth: 12,
        durationSeconds: 300,
        markers: [
          PathMarker(pointIndex: 1, label: '1'),
          // Past the path's samples: nowhere on the line.
          PathMarker(pointIndex: 2, label: '2'),
          PathMarker(pointIndex: -1, label: '3'),
        ],
      ),
    );
    expect(lake.markers, [(point: lake.points[1], label: '1')]);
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
      provenance: PathProvenance.measured,
      sourceLabel: 'Seacraft ENC',
      minEast: 0,
      maxEast: 20,
      minNorth: 0,
      maxNorth: 10,
      maxDepth: 15,
      durationSeconds: 600,
    );

    ProviderContainer container({
      LakeWaterLookup? lakeAt,
      ({ReckonedPath path, GeoPoint? anchorPoint, bool hasLinkedRoute})?
      activeSource,
    }) {
      final water = lakeWater();
      final c = ProviderContainer(
        overrides: [
          siteProvider.overrideWith(
            (ref, id) async => switch (id) {
              'site-in' => inLake,
              'site-none' => noPosition,
              _ => null,
            },
          ),
          lakeAtProvider.overrideWith(
            (ref, point) async => (lakeAt ?? (_) => water)(point),
          ),
          lakeSitesProvider.overrideWith((ref, id) async => [inLake]),
          sitesProvider.overrideWith((ref) async => [inLake, noPosition]),
          siteFeaturesProvider.overrideWith((ref, id) async => const []),
          siteActivePathSourceProvider.overrideWith(
            (ref, request) async => activeSource,
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('a site in a pack lake finds its water', () async {
      final c = container();
      expect((await c.read(siteLakeProvider('site-in').future))?.id, 'ch-test');
      expect(await c.read(siteLakeProvider('site-none').future), isNull);
      expect(await c.read(siteLakeProvider('gone').future), isNull);
    });

    test('a failing lookup keeps the seascape instead of failing', () async {
      final c = container(lakeAt: (_) => throw StateError('pack unreadable'));
      expect(await c.read(siteLakeProvider('site-in').future), isNull);
    });

    test('the overlay of a site in a lake: centre, sites, no paths when '
        'one is played back', () async {
      final c = container();
      final overlay = await c.read(
        lakeSiteOverlayProvider((siteId: 'site-in', isolatePaths: true)).future,
      );
      expect(overlay, isNotNull);
      expect(overlay!.water?.id, 'ch-test');
      expect(overlay.center, inLake.location);
      expect(overlay.sites.single.id, 'site-in');
      expect(overlay.paths, isEmpty);
      expect(overlay.features, isEmpty);
    });

    test('a site in no lake has the overlay of a place at sea', () async {
      final c = container(lakeAt: (_) => null);
      final overlay = await c.read(
        lakeSiteOverlayProvider((siteId: 'site-in', isolatePaths: true)).future,
      );
      expect(overlay!.water, isNull);
      expect(overlay.center, inLake.location);
      // The diver's sites nearby, in place of those in a lake.
      expect(overlay.sites, [inLake]);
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
      // For the caption that says where the shape came from.
      expect(anchored.provenance, PathProvenance.measured);
      expect(anchored.sourceLabel, 'Seacraft ENC');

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

typedef LakeWaterLookup = LakeWater? Function(GeoPoint point);
