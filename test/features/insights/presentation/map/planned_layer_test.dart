import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/planned_layer.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_record_providers.dart';

import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = PlannedLayer();
  final next = DateTime.utc(2027, 2, 14, 9);

  MapPlannedSite site(String id, LatLng at, {int count = 1, String? name}) =>
      MapPlannedSite(
        siteId: id,
        name: name ?? 'Site $id',
        position: at,
        count: count,
        next: next,
      );

  List<Object> data(List<MapPlannedSite> sites, {int unplaced = 0}) => [
    mapPlannedSitesProvider.overrideWith(
      (ref) async => MapPlannedSites(sites, unplaced),
    ),
  ];

  const elphinstone = LatLng(25.3, 34.86);
  const daedalus = LatLng(24.92, 35.87);

  testWidgets('a ring is drawn per site, with a count above one', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([site('a', elphinstone, count: 2), site('b', daedalus)]),
      center: const LatLng(25.1, 35.3),
      zoom: 8,
    );
    final a = tester.widget<MapMark>(
      find.byKey(const ValueKey('planned_mark_a')),
    );
    final b = tester.widget<MapMark>(
      find.byKey(const ValueKey('planned_mark_b')),
    );
    expect(a.shape, MapMarkShape.ring);
    expect(a.label, '2');
    expect(b.label, isNull);
  });

  testWidgets('the card says how many are planned and when, and offers '
      'View dives and Open site', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([site('a', elphinstone, count: 2, name: 'Elphinstone')]),
      center: elphinstone,
      zoom: 9,
    );
    await tester.tap(find.byKey(const ValueKey('planned_mark_a')));
    await settleMap(tester);

    expect(
      container.read(selectedMapItemProvider),
      const InsightsMapSelection(kPlannedLayerId, 'a'),
    );
    expect(find.byType(MapRecordCard), findsOneWidget);
    expect(find.text('Elphinstone'), findsOneWidget);
    expect(find.textContaining('2 planned dives'), findsWidgets);
    expect(find.textContaining('Next: '), findsOneWidget);
    expect(find.text('View dives'), findsOneWidget);
    expect(find.text('Open site'), findsOneWidget);
  });

  testWidgets('the legend counts placed plans, and unplaced ones only '
      'above zero', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([site('a', elphinstone, count: 2)]),
      center: elphinstone,
    );
    expect(find.text('Planned dives'), findsOneWidget);
    expect(find.text('2 planned dives'), findsOneWidget);
    expect(find.textContaining("on the map"), findsNothing);

    await pumpMapLayer(
      tester,
      layer,
      overrides: data([site('a', elphinstone)], unplaced: 1),
      center: elphinstone,
    );
    expect(find.text("1 planned dive isn't on the map"), findsOneWidget);
  });

  testWidgets('with only unplaced plans the legend still says so', (
    tester,
  ) async {
    await pumpMapLayer(tester, layer, overrides: data(const [], unplaced: 3));
    expect(find.text("3 planned dives aren't on the map"), findsOneWidget);
    expect(find.text('None in this view'), findsNothing);
  });

  testWidgets('with no plans the legend says none', (tester) async {
    await pumpMapLayer(tester, layer, overrides: data(const []));
    expect(find.text('None in this view'), findsOneWidget);
  });
}
