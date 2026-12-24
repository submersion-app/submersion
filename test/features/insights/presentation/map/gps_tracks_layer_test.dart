import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/gps_log/domain/entities/gps_track.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_track_map_providers.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/gps_tracks_layer.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_route_providers.dart';

import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = GpsTracksLayer();
  final start = DateTime.utc(2025, 3, 10, 8);
  final end = DateTime.utc(2025, 3, 10, 11, 12);

  MapTrackRef track(String id, {String? name}) =>
      MapTrackRef(id: id, name: name, start: start, end: end);

  List<GpsTrackPoint> points(List<(double, double)> at) => [
    for (final (i, p) in at.indexed)
      GpsTrackPoint(timestamp: i, latitude: p.$1, longitude: p.$2),
  ];

  /// The geometry each track id draws; an id that is missing has none.
  List<Object> data(
    List<MapTrackRef> tracks,
    Map<String, List<GpsTrackPoint>> geometry, {
    int? total,
  }) => [
    mapTracksProvider.overrideWith(
      (ref) async => MapTracks(tracks, total ?? tracks.length),
    ),
    gpsTrackGeometryProvider.overrideWith(
      (ref, key) async => geometry[key.$1] ?? const [],
    ),
  ];

  final lineA = points([(12.10, -68.30), (12.12, -68.28), (12.15, -68.29)]);
  final lineB = points([(12.30, -68.40), (12.32, -68.41)]);

  testWidgets('a track draws a line and a glyph at its start', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([track('a')], {'a': lineA}),
      center: const LatLng(12.12, -68.29),
      zoom: 11,
    );
    final lines = tester.widget<PolylineLayer>(
      find.byKey(const ValueKey('gps_track_lines')),
    );
    expect(lines.polylines, hasLength(1));
    expect(lines.polylines.single.points, [
      const LatLng(12.10, -68.30),
      const LatLng(12.12, -68.28),
      const LatLng(12.15, -68.29),
    ]);
    expect(find.byKey(const ValueKey('gps_track_glyph_a')), findsOneWidget);
    expect(find.byIcon(Icons.directions_boat_outlined), findsWidgets);
  });

  testWidgets('a track with no geometry is skipped and the rest are '
      'drawn', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([track('a'), track('gone')], {'a': lineA}),
      center: const LatLng(12.12, -68.29),
      zoom: 11,
    );
    final lines = tester.widget<PolylineLayer>(
      find.byKey(const ValueKey('gps_track_lines')),
    );
    expect(lines.polylines, hasLength(1));
    expect(find.byKey(const ValueKey('gps_track_glyph_a')), findsOneWidget);
    expect(find.byKey(const ValueKey('gps_track_glyph_gone')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a track with a single point has no line and no glyph', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data(
        [track('a')],
        {
          'a': points([(12.1, -68.3)]),
        },
      ),
    );
    expect(find.byKey(const ValueKey('gps_track_lines')), findsNothing);
    expect(find.byKey(const ValueKey('gps_track_glyph_a')), findsNothing);
  });

  testWidgets('tapping the glyph opens the track\'s card', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([track('a', name: 'Klein Bonaire')], {'a': lineA}),
      center: const LatLng(12.12, -68.29),
      zoom: 11,
    );
    await tester.tap(find.byKey(const ValueKey('gps_track_glyph_a')));
    await settleMap(tester);

    expect(
      container.read(selectedMapItemProvider),
      const InsightsMapSelection(kGpsTracksLayerId, 'a'),
    );
    expect(find.byType(MapRecordCard), findsOneWidget);
    expect(find.text('Klein Bonaire'), findsOneWidget);
    // 08:00 to 11:12.
    expect(find.textContaining('3h 12m'), findsOneWidget);
    expect(find.text('Open track'), findsOneWidget);
  });

  testWidgets('a track with no name is titled by when it started', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([track('a')], {'a': lineA}),
    );
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection(kGpsTracksLayerId, 'a');
    await settleMap(tester);
    final title = tester.widget<Text>(
      find.byKey(const ValueKey('map_record_card_title')),
    );
    expect(title.data, contains('2025'));
  });

  testWidgets('the legend says when the cap dropped tracks, and only '
      'then', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([track('a')], {'a': lineA}),
    );
    expect(find.text('GPS tracks'), findsOneWidget);
    expect(find.text('Start of a track'), findsOneWidget);
    expect(find.textContaining('Showing the newest'), findsNothing);
    expect(find.textContaining('no recorded positions'), findsNothing);

    await pumpMapLayer(
      tester,
      layer,
      overrides: data(
        [track('a'), track('b')],
        {'a': lineA, 'b': lineB},
        total: 640,
      ),
    );
    expect(find.text('Showing the newest 2 of 640'), findsOneWidget);
  });

  testWidgets('with no tracks the legend says none', (tester) async {
    await pumpMapLayer(tester, layer, overrides: data(const [], const {}));
    expect(find.text('None in this view'), findsOneWidget);
  });

  testWidgets('frame points are not known until every line has loaded or '
      'failed', (tester) async {
    final gate = Completer<List<GpsTrackPoint>>();
    final overrides = [
      mapTracksProvider.overrideWith(
        (ref) async => MapTracks([track('a'), track('b')], 2),
      ),
      gpsTrackGeometryProvider.overrideWith(
        (ref, key) => key.$1 == 'a' ? Future.value(lineA) : gate.future,
      ),
    ];
    // One line in, one still loading: not an empty layer, a loading one.
    expect(await readFramePoints(tester, layer, overrides: overrides), isNull);
    gate.completeError(StateError('unreadable'));
    await tester.pump();
    await tester.pump();
    // A line that cannot load does not hold the others back.
    expect(
      await readFramePoints(
        tester,
        layer,
        overrides: [
          mapTracksProvider.overrideWith(
            (ref) async => MapTracks([track('a'), track('b')], 2),
          ),
          gpsTrackGeometryProvider.overrideWith(
            (ref, key) => key.$1 == 'a'
                ? Future.value(lineA)
                : Future<List<GpsTrackPoint>>.error(StateError('unreadable')),
          ),
        ],
      ),
      [const LatLng(12.10, -68.30)],
    );
  });

  testWidgets('the legend counts the tracks that have no line to draw', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data(
        [track('a'), track('gone'), track('dot')],
        {
          'a': lineA,
          'dot': points([(12.2, -68.3)]),
        },
      ),
    );
    expect(find.text('2 tracks have no recorded positions'), findsOneWidget);
    expect(find.text('Start of a track'), findsOneWidget);
  });

  testWidgets('with no track to draw the legend drops the start symbol', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data(
        [track('dot')],
        {
          'dot': points([(12.2, -68.3)]),
        },
      ),
    );
    expect(find.text('GPS tracks'), findsOneWidget);
    expect(find.text('1 track has no recorded positions'), findsOneWidget);
    expect(find.text('Start of a track'), findsNothing);
  });

  testWidgets('a start that sits on a site in scope moves clear of the '
      'site\'s bubble', (tester) async {
    // A site whose coordinates were taken from the track's first fix: at
    // every zoom the two would share one point, and the bubble, drawn on
    // top, would take every tap meant for the track.
    Offset glyph() =>
        tester.getCenter(find.byKey(const ValueKey('gps_track_glyph_a')));
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([track('a')], {'a': lineA}),
      center: const LatLng(12.10, -68.30),
      zoom: 16,
    );
    final onStart = glyph();

    await pumpMapLayer(
      tester,
      layer,
      overrides: [
        ...data([track('a')], {'a': lineA}),
        siteMapAggregatesProvider.overrideWith(
          (ref) async => const [
            SiteMapAggregate(
              siteId: 's',
              name: 'Salt Pier',
              latitude: 12.10,
              longitude: -68.30,
              values: SiteMapValues(diveCount: 64, runtimeSeconds: 600),
            ),
          ],
        ),
      ],
      center: const LatLng(12.10, -68.30),
      zoom: 16,
    );
    final besideSite = glyph();
    expect(besideSite.dx, closeTo(onStart.dx, 0.5));
    // Above the largest bubble (28) and the underwater track's place.
    expect(onStart.dy - besideSite.dy, greaterThan(44));
  });

  testWidgets('with the Sites layer off, a start on a site stays on its '
      'position', (tester) async {
    Offset glyph() =>
        tester.getCenter(find.byKey(const ValueKey('gps_track_glyph_a')));
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([track('a')], {'a': lineA}),
      center: const LatLng(12.10, -68.30),
      zoom: 16,
    );
    final onStart = glyph();

    await pumpMapLayer(
      tester,
      layer,
      overrides: [
        ...data([track('a')], {'a': lineA}),
        enabledInsightsMapLayersProvider.overrideWith(
          (ref) => const {'gpsTracks'},
        ),
        siteMapAggregatesProvider.overrideWith(
          (ref) async => const [
            SiteMapAggregate(
              siteId: 's',
              name: 'Salt Pier',
              latitude: 12.10,
              longitude: -68.30,
              values: SiteMapValues(diveCount: 64, runtimeSeconds: 600),
            ),
          ],
        ),
      ],
      center: const LatLng(12.10, -68.30),
      zoom: 16,
    );
    expect(glyph().dy, closeTo(onStart.dy, 0.5));
  });
}
