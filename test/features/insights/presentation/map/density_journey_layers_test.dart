import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/theme/map_track_colors.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/density_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/journey_layer.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/heat_map_layer.dart';
import 'package:submersion/features/maps/presentation/widgets/map_track_style.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import 'site_totals_override.dart';

SiteMapAggregate _site(String id, double lat, double lon, int dives) =>
    SiteMapAggregate(
      siteId: id,
      name: id,
      latitude: lat,
      longitude: lon,
      values: SiteMapValues(diveCount: dives, runtimeSeconds: 0),
    );

SiteJourneyPair _pair(
  String a,
  String b,
  double lonA,
  double lonB,
  int trips,
) => SiteJourneyPair(
  siteAId: a,
  siteBId: b,
  latitudeA: 0,
  longitudeA: lonA,
  latitudeB: 0,
  longitudeB: lonB,
  trips: trips,
  lastTravelled: DateTime.utc(2025),
);

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  Future<void> pumpLayer(
    WidgetTester tester,
    InsightsMapLayer layer, {
    List<SiteMapAggregate> sites = const [],
    List<SiteJourneyPair> pairs = const [],
    bool legend = false,
  }) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          siteTotalsOverride((ref) async => sites),
          siteJourneyPairsProvider.overrideWith((ref) async => pairs),
        ],
        child: Builder(
          builder: (context) => legend
              ? layer.buildLegend(context)!
              : FlutterMap(
                  options: const MapOptions(
                    initialCenter: LatLng(0, 0),
                    initialZoom: 2,
                  ),
                  children: [layer.buildMapLayer(context)],
                ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  group('DensityLayer', () {
    testWidgets('weights one point per site by its dives', (tester) async {
      await pumpLayer(
        tester,
        const DensityLayer(),
        sites: [_site('a', 1, 2, 5), _site('b', 3, 4, 1)],
      );
      final heat = tester.widget<HeatMapLayer>(find.byType(HeatMapLayer));
      expect(heat.points, hasLength(2));
      expect(
        heat.points.map((p) => (p.location, p.weight)),
        unorderedEquals([(const LatLng(1, 2), 5.0), (const LatLng(3, 4), 1.0)]),
      );
    });

    testWidgets('draws nothing without sites', (tester) async {
      await pumpLayer(tester, const DensityLayer());
      expect(find.byType(HeatMapLayer), findsNothing);
    });

    testWidgets('its legend runs from fewer to more dives', (tester) async {
      await pumpLayer(tester, const DensityLayer(), legend: true);
      expect(find.text('Fewer dives'), findsOneWidget);
      expect(find.text('More dives'), findsOneWidget);
    });
  });

  group('JourneyLayer', () {
    /// The layer with the coloured lines, above the one with their edges.
    final lines = find.byWidgetPredicate(
      (w) => w is PolylineLayer && w.key != MapTrackStyle.underlayKey,
    );

    testWidgets('draws one line per pair, thicker for more trips', (
      tester,
    ) async {
      await pumpLayer(
        tester,
        const JourneyLayer(),
        pairs: [_pair('a', 'b', 0, 10, 1), _pair('b', 'c', 10, 20, 4)],
      );
      final layer = tester.widget<PolylineLayer>(lines);
      expect(layer.polylines, hasLength(2));
      expect(
        layer.polylines[1].strokeWidth,
        greaterThan(layer.polylines[0].strokeWidth),
      );
    });

    testWidgets('a pair across the date line goes the short way', (
      tester,
    ) async {
      await pumpLayer(
        tester,
        const JourneyLayer(),
        pairs: [_pair('a', 'b', 179, -179, 1)],
      );
      final layer = tester.widget<PolylineLayer>(lines);
      expect(layer.drawInSingleWorld, isFalse);
      expect(layer.polylines.single.points, [
        const LatLng(0, 179),
        const LatLng(0, -179),
      ]);
    });

    testWidgets('draws a dark and light edge under every line, so the lines '
        'read on any basemap', (tester) async {
      await pumpLayer(
        tester,
        const JourneyLayer(),
        pairs: [_pair('a', 'b', 0, 10, 1), _pair('b', 'c', 10, 20, 4)],
      );
      final edges = tester.widget<PolylineLayer>(
        find.byKey(MapTrackStyle.underlayKey),
      );
      final drawn = tester.widget<PolylineLayer>(lines).polylines;
      expect(edges.polylines, hasLength(drawn.length));
      for (final (i, edge) in edges.polylines.indexed) {
        expect(edge.points, drawn[i].points);
        expect(edge.strokeWidth, greaterThan(drawn[i].strokeWidth));
      }
      expect(edges.drawInSingleWorld, isFalse);
    });

    testWidgets('older lines are paler, and every line is opaque so the '
        'dark edge under it cannot darken it', (tester) async {
      await pumpLayer(
        tester,
        const JourneyLayer(),
        pairs: [_pair('a', 'b', 0, 10, 1), _pair('b', 'c', 10, 20, 1)],
      );
      final drawn = tester.widget<PolylineLayer>(lines).polylines;
      final oldest = drawn.first.color;
      final newest = drawn.last.color;
      expect(oldest.a, 1.0);
      expect(newest.a, 1.0);
      expect(newest, MapTrackColors.track);
      expect(oldest.computeLuminance(), greaterThan(newest.computeLuminance()));
    });

    testWidgets('its legend explains width and fading', (tester) async {
      await pumpLayer(tester, const JourneyLayer(), legend: true);
      expect(find.textContaining('Thicker lines'), findsOneWidget);
    });
  });
}
