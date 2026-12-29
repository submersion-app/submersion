import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/trips_layer.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_route_providers.dart';

import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = TripsLayer();
  const brothers = LatLng(26.3, 34.85);
  const daedalus = LatLng(24.92, 35.87);
  const hurghada = LatLng(27.25, 33.83);

  MapTrip trip(
    String id, {
    String name = 'Red Sea north',
    List<LatLng> sites = const [brothers, daedalus],
    List<LatLng> stops = const [],
    int? dives,
    TripType type = TripType.liveaboard,
    String? vessel,
  }) => MapTrip(
    id: id,
    name: name,
    start: DateTime.utc(2024, 5, 3),
    end: DateTime.utc(2024, 5, 10),
    type: type,
    vesselName: vessel,
    divesInScope: dives ?? sites.length,
    sitePoints: sites,
    routeStops: stops,
  );

  List<Object> data(List<MapTrip> trips, {int unplaced = 0}) => [
    mapTripsProvider.overrideWith((ref) async => MapTrips(trips, unplaced)),
  ];

  testWidgets('a trip\'s name is drawn below its position', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([trip('t')]),
      center: const LatLng(25.6, 35.4),
      zoom: 7,
    );
    final label = tester.widget<MapLabelMark>(
      find.byKey(const ValueKey('trip_label_t')),
    );
    expect(label.text, 'Red Sea north');
    expect(find.text('Red Sea north'), findsOneWidget);
  });

  testWidgets('a trip with two stops draws a dashed line and one with a '
      'single stop does not', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        trip('a', stops: const [hurghada, brothers, daedalus]),
        trip('b', name: 'Day boat', stops: const [hurghada]),
      ]),
      center: const LatLng(25.6, 35.4),
      zoom: 7,
    );
    final lines = tester.widget<PolylineLayer>(
      find.byKey(const ValueKey('trip_route_lines')),
    );
    expect(lines.polylines, hasLength(1));
    expect(lines.polylines.single.points, const [hurghada, brothers, daedalus]);
    expect(lines.polylines.single.pattern, isNot(const StrokePattern.solid()));
  });

  testWidgets('no route line when no trip has a route', (tester) async {
    await pumpMapLayer(tester, layer, overrides: data([trip('t')]));
    expect(find.byKey(const ValueKey('trip_route_lines')), findsNothing);
  });

  testWidgets('the card shows dates, type and vessel, and offers the trip '
      'and its dives', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([trip('t', vessel: 'Blue Horizon', dives: 12)]),
      center: const LatLng(25.6, 35.4),
      zoom: 7,
    );
    // The name itself: its marker box is larger than the label in it.
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('trip_label_t')),
        matching: find.byType(Text),
      ),
    );
    await settleMap(tester);

    expect(
      container.read(selectedMapItemProvider),
      const InsightsMapSelection(kTripsLayerId, 't'),
    );
    final card = find.byType(MapRecordCard);
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('Red Sea north')),
      findsOneWidget,
    );
    expect(find.textContaining('Liveaboard, Blue Horizon'), findsOneWidget);
    expect(find.textContaining('12 dives'), findsOneWidget);
    expect(find.textContaining('2024'), findsOneWidget);
    expect(find.text('Open trip'), findsOneWidget);
    expect(find.text('View dives'), findsOneWidget);
  });

  testWidgets('View dives is hidden for a trip with no dives in scope', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        trip('t', sites: const [], stops: const [hurghada], dives: 0),
      ]),
      center: hurghada,
      zoom: 7,
    );
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection(kTripsLayerId, 't');
    await settleMap(tester);
    expect(find.text('Open trip'), findsOneWidget);
    expect(find.text('View dives'), findsNothing);
  });

  testWidgets('a long trip name does not overflow its label', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([trip('t', name: 'A very long liveaboard trip ' * 5)]),
      center: const LatLng(25.6, 35.4),
      zoom: 7,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the legend shows the name and route marks, and counts trips '
      'it cannot place only above zero', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        trip('t', stops: const [hurghada, brothers]),
      ]),
    );
    expect(find.text('Trips'), findsOneWidget);
    expect(find.text('Trip'), findsOneWidget);
    expect(find.text('Liveaboard route'), findsOneWidget);
    expect(find.textContaining('on the map'), findsNothing);

    await pumpMapLayer(
      tester,
      layer,
      overrides: data([trip('t')], unplaced: 2),
    );
    expect(find.text("2 trips aren't on the map"), findsOneWidget);
  });

  testWidgets('with no trips the legend says none', (tester) async {
    await pumpMapLayer(tester, layer, overrides: data(const []));
    expect(find.text('None in this view'), findsOneWidget);
  });

  testWidgets('the legend leaves the route mark out when no trip has a '
      'route to draw', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        trip('a'),
        // One stop is a point, not a route.
        trip('b', stops: const [hurghada]),
      ]),
    );
    expect(find.text('Trip'), findsOneWidget);
    expect(find.text('Liveaboard route'), findsNothing);
  });
}
