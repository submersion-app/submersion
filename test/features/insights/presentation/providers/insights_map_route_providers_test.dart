import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/gps_log/data/repositories/track_geometry_cache_repository.dart';
import 'package:submersion/features/gps_log/domain/entities/gps_track.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_track_map_providers.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_route_providers.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';

void main() {
  final start = DateTime.utc(2025, 3, 10, 9);

  test(
    'the line providers are released when no layer watches them, so '
    'the decoded tracks they hold are not kept for the app\'s life',
    () async {
      var hydrations = 0;
      final container = ProviderContainer(
        overrides: [
          mapRoutesProvider.overrideWith(
            (ref) async => MapRoutes(
              [
                MapRouteRef(
                  id: 'n1',
                  start: start,
                  anchor: const LatLng(12, -68),
                ),
              ],
              1,
              0,
            ),
          ),
          navTrackByIdProvider.overrideWith((ref, id) async {
            hydrations++;
            return null as NavTrack?;
          }),
          mapTracksProvider.overrideWith((ref) async => MapTracks.empty),
        ],
      );
      addTearDown(container.dispose);

      final routes = container.listen(mapRouteLinesProvider, (_, _) {});
      final tracks = container.listen(mapTrackLinesProvider, (_, _) {});
      await container.read(mapRoutesProvider.future);
      await Future<void>.delayed(Duration.zero);
      expect(hydrations, 1);
      expect(container.exists(mapRouteLinesProvider), isTrue);

      routes.close();
      tracks.close();
      await Future<void>.delayed(Duration.zero);
      expect(container.exists(mapRouteLinesProvider), isFalse);
      expect(container.exists(mapTrackLinesProvider), isFalse);
    },
  );

  test('a track\'s drawn line is worked out once, not again each time '
      'another track arrives', () async {
    NavTrack track(String id) => NavTrack(
      id: id,
      source: NavTrackSource.seacraftEnc,
      startTime: start.millisecondsSinceEpoch,
      endTime: start.add(const Duration(minutes: 40)).millisecondsSinceEpoch,
      pointCount: 0,
      createdAt: start,
      updatedAt: start,
    );
    final late = Completer<NavTrack?>();
    final container = ProviderContainer(
      overrides: [
        mapRoutesProvider.overrideWith(
          (ref) async => MapRoutes(
            [
              for (final id in ['a', 'b'])
                MapRouteRef(
                  id: id,
                  start: start,
                  anchor: const LatLng(12, -68),
                ),
            ],
            2,
            0,
          ),
        ),
        navTrackByIdProvider.overrideWith(
          (ref, id) => id == 'a' ? Future.value(track('a')) : late.future,
        ),
      ],
    );
    addTearDown(container.dispose);

    final lines = container.listen(mapRouteLinesProvider, (_, _) {});
    await container.read(mapRoutesProvider.future);
    await Future<void>.delayed(Duration.zero);
    final first = lines.read();
    expect(first.keys, ['a']);

    late.complete(track('b'));
    await Future<void>.delayed(Duration.zero);
    final second = lines.read();
    expect(second.keys, ['a', 'b']);
    // The same list object: the first track was not corrected again.
    expect(identical(second['a'], first['a']), isTrue);
  });

  test('a track that cannot be read, or is gone, settles as an empty line '
      'and one still loading has none', () async {
    final loading = Completer<NavTrack?>();
    final container = ProviderContainer(
      overrides: [
        mapRoutesProvider.overrideWith(
          (ref) async => MapRoutes(
            [
              for (final id in ['unreadable', 'gone', 'loading'])
                MapRouteRef(
                  id: id,
                  start: start,
                  anchor: const LatLng(12, -68),
                ),
            ],
            3,
            0,
          ),
        ),
        navTrackByIdProvider.overrideWith(
          (ref, id) => switch (id) {
            'unreadable' => Future<NavTrack?>.error(StateError('unreadable')),
            'gone' => Future<NavTrack?>.value(),
            _ => loading.future,
          },
        ),
      ],
    );
    addTearDown(container.dispose);

    final lines = container.listen(mapRouteLinesProvider, (_, _) {});
    await container.read(mapRoutesProvider.future);
    await Future<void>.delayed(Duration.zero);
    expect(lines.read(), {'unreadable': isEmpty, 'gone': isEmpty});
  });

  /// The track, route and trip providers read the real repository (issue
  /// #6086). Every widget test overrides them with fixtures, so this is
  /// where their own wiring runs.
  group('from the database', () {
    late MapTestSeed seed;

    setUp(() async {
      seed = MapTestSeed(await setUpTestDatabase());
    });

    tearDown(tearDownTestDatabase);

    DateTime day(int d, [int hour = 9]) => DateTime.utc(2025, 3, d, hour);

    Future<ProviderContainer> containerWith([
      List<Object> overrides = const [],
    ]) async {
      final container = ProviderContainer(
        overrides: [...await getBaseOverrides(), ...overrides].cast(),
      );
      addTearDown(container.dispose);
      return container;
    }

    test('the tracks, underwater tracks and trips in scope are '
        'read', () async {
      final site = await seed.site(lat: 12.08, lon: -68.28);
      final trip = await seed.trip(name: 'Bonaire');
      final dive = await seed.dive(siteId: site, at: day(10), tripId: trip);
      final gps = await seed.gpsTrack(start: day(10, 8), end: day(10, 12));
      final nav = await seed.navTrack(diveId: dive, anchor: (12.09, -68.29));
      final container = await containerWith();

      final tracks = await container.read(mapTracksProvider.future);
      expect(tracks.tracks.single.id, gps);
      expect(tracks.total, 1);

      final routes = await container.read(mapRoutesProvider.future);
      expect(routes.routes.single.id, nav);
      expect(routes.routes.single.anchor, const LatLng(12.09, -68.29));

      final trips = await container.read(mapTripsProvider.future);
      expect(trips.trips.single.id, trip);
      expect(trips.trips.single.name, 'Bonaire');
      expect(trips.trips.single.sitePoints, [const LatLng(12.08, -68.28)]);
    });

    test('a track is drawn once its line has two points, and the lines '
        'are pending until each has loaded or failed', () async {
      final drawn = await seed.gpsTrack(start: day(1), end: day(1, 12));
      final onePoint = await seed.gpsTrack(start: day(2), end: day(2, 12));
      final broken = await seed.gpsTrack(start: day(3), end: day(3, 12));
      final slow = await seed.gpsTrack(start: day(4), end: day(4, 12));
      GpsTrackPoint point(int i) =>
          GpsTrackPoint(timestamp: i, latitude: 12.0 + i, longitude: -68);
      final late = Completer<List<GpsTrackPoint>>();
      final asked = <(String, TrackLod)>[];
      final container = await containerWith([
        gpsTrackGeometryProvider.overrideWith((ref, key) {
          asked.add(key);
          final (id, _) = key;
          if (id == drawn) return Future.value([point(0), point(1)]);
          if (id == onePoint) return Future.value([point(0)]);
          if (id == broken) return Future.error(StateError('unreadable'));
          return late.future;
        }),
      ]);
      final lines = container.listen(mapTrackLinesProvider, (_, _) {});
      final pending = container.listen(mapTrackLinesPendingProvider, (_, _) {});
      addTearDown(lines.close);
      addTearDown(pending.close);

      await container.read(mapTracksProvider.future);
      await Future<void>.delayed(Duration.zero);
      expect(lines.read(), {
        drawn: [const LatLng(12, -68), const LatLng(13, -68)],
      });
      expect(pending.read(), isTrue);
      // The overview's level of detail, not the track page's full line.
      expect({for (final (_, lod) in asked) lod}, {TrackLod.thumbnail});

      late.complete([point(5), point(6)]);
      await Future<void>.delayed(Duration.zero);
      expect(lines.read().keys, unorderedEquals([drawn, slow]));
      // The failed line and the one-point line are settled, so nothing
      // is pending although neither is drawn.
      expect(pending.read(), isFalse);
    });
  });
}
