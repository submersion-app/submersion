import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/domain/map/map_safety_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/incidents_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_safety_providers.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = IncidentsLayer();
  const elphinstone = LatLng(25.3, 34.86);
  const daedalus = LatLng(24.92, 35.87);

  MapIncident report(
    String id,
    String siteId,
    LatLng? at, {
    DateTime? on,
    IncidentCategory category = IncidentCategory.buoyancy,
    IncidentSeverity severity = IncidentSeverity.minor,
  }) => MapIncident(
    id: id,
    occurredAt: on ?? DateTime.utc(2025, 3, 10, 9),
    category: category,
    severity: severity,
    diveId: 'dive-$id',
    siteId: siteId,
    siteName: 'Site $siteId',
    position: at,
  );

  List<Object> data(List<MapIncident> reports, {String? diverId}) => [
    mapIncidentsProvider.overrideWith(
      (ref) async => groupIncidentSites(reports, diverId: diverId),
    ),
  ];

  final three = [
    report(
      'old',
      'a',
      elphinstone,
      on: DateTime.utc(2024, 1, 5),
      category: IncidentCategory.gasSupply,
    ),
    report(
      'new',
      'a',
      elphinstone,
      on: DateTime.utc(2025, 6, 1),
      severity: IncidentSeverity.serious,
    ),
    report('b1', 'b', daedalus, severity: IncidentSeverity.moderate),
  ];

  testWidgets('a hexagon is drawn per site in its worst tone, with a count '
      'above one', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data(three),
      center: const LatLng(25.1, 35.3),
      zoom: 8,
    );
    final a = tester.widget<MapMark>(
      find.byKey(const ValueKey('incident_mark_a')),
    );
    final b = tester.widget<MapMark>(
      find.byKey(const ValueKey('incident_mark_b')),
    );
    expect(a.shape, MapMarkShape.hexagon);
    expect(a.color, MapDataColors.incidentsSerious);
    expect(a.label, '2');
    expect(b.color, MapDataColors.incidentsModerate);
    expect(b.label, isNull);
  });

  testWidgets('the card lists each report newest first, by kind and '
      'severity', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data(three),
      center: elphinstone,
      zoom: 9,
    );
    await tester.tap(find.byKey(const ValueKey('incident_mark_a')));
    await settleMap(tester);

    expect(
      container.read(selectedMapItemProvider),
      const InsightsMapSelection(kIncidentsLayerId, 'a'),
    );
    expect(find.byType(MapRecordCard), findsOneWidget);
    expect(find.text('Site a'), findsOneWidget);
    expect(find.textContaining('2 near-misses'), findsWidgets);
    final newest = tester.getTopLeft(
      find.byKey(const ValueKey('incident_row_new')),
    );
    final oldest = tester.getTopLeft(
      find.byKey(const ValueKey('incident_row_old')),
    );
    expect(newest.dy, lessThan(oldest.dy));
    expect(find.text('Gas supply'), findsOneWidget);
    expect(find.textContaining('Serious'), findsWidgets);
    expect(find.text('Open site'), findsOneWidget);
  });

  testWidgets('a report row opens that report', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [...await getBaseOverrides(), ...data(three)],
        child: IncidentsCard(
          siteId: 'a',
          openIncident: (context, id) => opened.add(id),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('incident_row_old')));
    expect(opened, ['old']);
  });

  testWidgets('a report row\'s icon takes the theme\'s colour, not a map '
      'tone', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [...await getBaseOverrides(), ...data(three)],
        child: const IncidentsCard(siteId: 'a'),
      ),
    );
    await tester.pump();
    await tester.pump();
    // The serious report: its map tone is too dark to see on a dark card.
    final icon = tester.widget<Icon>(
      find
          .descendant(
            of: find.byKey(const ValueKey('incident_row_new')),
            matching: find.byType(Icon),
          )
          .first,
    );
    final scheme = Theme.of(
      tester.element(find.byType(IncidentsCard)),
    ).colorScheme;
    expect(icon.color, scheme.onSurfaceVariant);
    expect(icon.color, isNot(MapDataColors.incidentsSerious));
  });

  testWidgets('the legend has a row per severity present and counts what '
      'it could not place', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        ...three,
        report('nowhere', 'c', null),
        MapIncident(
          id: 'no-dive',
          occurredAt: DateTime.utc(2025),
          category: IncidentCategory.other,
          severity: IncidentSeverity.minor,
        ),
      ]),
      center: elphinstone,
      zoom: 8,
    );
    expect(find.text('Near-misses'), findsOneWidget);
    expect(find.text('Serious: 1'), findsOneWidget);
    expect(find.text('Moderate: 1'), findsOneWidget);
    expect(find.text('Minor: 1'), findsOneWidget);
    expect(
      find.text("2 near-misses can't be placed on the map"),
      findsOneWidget,
    );
  });

  testWidgets('with nothing to draw the legend says None in this view', (
    tester,
  ) async {
    await pumpMapLayer(tester, layer, overrides: data(const []));
    expect(find.text('None in this view'), findsOneWidget);
    expect(find.byType(MapMark), findsNothing);
  });

  testWidgets('a merged mark sums its sites and takes the worst tone', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data(three),
      center: const LatLng(25.1, 35.3),
      zoom: 3,
    );
    expect(find.byKey(const ValueKey('incident_mark_a')), findsNothing);
    // The legend draws marks too, as swatches: only the map's count here.
    final merged = tester.widget<MapMark>(
      find.descendant(
        of: find.byType(FlutterMap),
        matching: find.byType(MapMark),
      ),
    );
    expect(merged.label, '3');
    expect(merged.color, MapDataColors.incidentsSerious);
  });

  testWidgets('frame points are the sites\' positions', (tester) async {
    // With the app's own providers: the reports wait for the diver they
    // are read for.
    final points = await readFramePoints(
      tester,
      layer,
      overrides: [...await getBaseOverrides(), ...data(three)],
    );
    expect(points, [elphinstone, daedalus]);
  });

  testWidgets('reports held for another diver are not drawn, counted, '
      'listed or framed', (tester) async {
    // What a diver switch leaves behind while the new diver's load: the
    // previous diver's reports, which are private to them.
    final stale = data(three, diverId: 'the-previous-diver');
    await pumpMapLayer(
      tester,
      layer,
      overrides: stale,
      center: const LatLng(25.1, 35.3),
      zoom: 8,
    );
    expect(find.byType(MapMark), findsNothing);
    expect(find.textContaining('Serious'), findsNothing);
    expect(find.textContaining('Moderate'), findsNothing);

    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [...await getBaseOverrides(), ...stale],
        child: const IncidentsCard(siteId: 'a'),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Site a'), findsNothing);
    expect(find.byType(InkWell), findsNothing);

    expect(
      await readFramePoints(
        tester,
        layer,
        overrides: [...await getBaseOverrides(), ...stale],
      ),
      isNull,
    );
  });
}
