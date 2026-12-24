import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/entry_exit_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_record_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/core/constants/units.dart';

import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = EntryExitLayer();
  final date = DateTime.utc(2025, 3, 1, 9);

  // A dive that drifted about 1.1 km east, and one with an entry only.
  final drifted = MapDiveFix(
    diveId: 'd1',
    diveNumber: 12,
    date: date,
    siteName: 'Salt Pier',
    entry: const LatLng(12.0, -68.0),
    exit: const LatLng(12.0, -67.99),
  );
  final entryOnly = MapDiveFix(
    diveId: 'd2',
    date: date,
    entry: const LatLng(12.3, -68.4),
  );

  List<Object> data(List<MapDiveFix> fixes, {int inScope = 10}) => [
    mapDiveFixesProvider.overrideWith(
      (ref) async => MapDiveFixes(fixes, inScope),
    ),
  ];

  Finder mark(MapMarkShape shape, String diveId) =>
      find.byKey(ValueKey('fix_mark_${shape.name}_$diveId'));

  testWidgets('the layer draws a down triangle per entry', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([drifted, entryOnly]),
      center: const LatLng(12.15, -68.2),
      zoom: 9,
    );
    expect(mark(MapMarkShape.triangleDown, 'd1'), findsOneWidget);
    expect(mark(MapMarkShape.triangleDown, 'd2'), findsOneWidget);
  });

  testWidgets('exits and drift lines appear only from the drift zoom', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([drifted]),
      center: const LatLng(12.0, -67.995),
      zoom: kDriftMinZoom - 1,
    );
    expect(mark(MapMarkShape.triangleUp, 'd1'), findsNothing);
    expect(find.byKey(const ValueKey('entry_exit_drift_lines')), findsNothing);

    await moveMap(tester, zoom: kDriftMinZoom);
    expect(mark(MapMarkShape.triangleUp, 'd1'), findsOneWidget);
    final lines = tester.widget<PolylineLayer>(
      find.byKey(const ValueKey('entry_exit_drift_lines')),
    );
    expect(lines.polylines, hasLength(1));
    expect(lines.polylines.single.points, [drifted.entry, drifted.exit]);
  });

  testWidgets('a dive with only an exit is drawn as an up triangle', (
    tester,
  ) async {
    final exitOnly = MapDiveFix(
      diveId: 'd3',
      date: date,
      exit: const LatLng(12.0, -68.0),
    );
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([exitOnly]),
      center: const LatLng(12.0, -68.0),
      zoom: 9,
    );
    expect(mark(MapMarkShape.triangleUp, 'd3'), findsOneWidget);
  });

  testWidgets('tapping a triangle opens the dive\'s card with its drift', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([drifted]),
      center: const LatLng(12.0, -68.0),
      zoom: 9,
    );
    await tester.tap(mark(MapMarkShape.triangleDown, 'd1'));
    await settleMap(tester);

    expect(
      container.read(selectedMapItemProvider),
      const InsightsMapSelection(kEntryExitLayerId, 'd1'),
    );
    expect(find.byType(MapRecordCard), findsOneWidget);
    expect(find.textContaining('Dive #12'), findsOneWidget);
    expect(find.textContaining('Salt Pier'), findsOneWidget);
    // About 1089 m at bearing 90, in metres.
    expect(find.textContaining('at 90\u00B0'), findsOneWidget);
    expect(find.textContaining('m at 90'), findsOneWidget);
    expect(find.text('Open dive'), findsOneWidget);
  });

  testWidgets('the drift is shown in feet for an imperial diver', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([drifted]),
      center: const LatLng(12.0, -68.0),
      zoom: 9,
      settings: const AppSettings(depthUnit: DepthUnit.feet),
    );
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection(kEntryExitLayerId, 'd1');
    await settleMap(tester);
    expect(find.textContaining('ft at 90'), findsOneWidget);
  });

  testWidgets('a card whose dive left the data closes', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([drifted]),
    );
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection(kEntryExitLayerId, 'gone');
    await settleMap(tester);
    expect(container.read(selectedMapItemProvider), isNull);
    expect(find.byType(MapRecordCard), findsNothing);
  });

  testWidgets('the legend says how many dives have a fix', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([drifted, entryOnly], inScope: 40),
    );
    expect(find.text('Entry and exit points'), findsOneWidget);
    expect(find.text('Dives with a GPS fix: 2 of 40'), findsOneWidget);
    expect(find.text('Drift from entry to exit'), findsOneWidget);
  });

  testWidgets('with dives and no fix, the legend still counts them', (
    tester,
  ) async {
    await pumpMapLayer(tester, layer, overrides: data(const [], inScope: 5));
    expect(find.text('Dives with a GPS fix: 0 of 5'), findsOneWidget);
  });

  testWidgets('with no dives in scope, the legend says none', (tester) async {
    await pumpMapLayer(tester, layer, overrides: data(const [], inScope: 0));
    expect(find.text('None in this view'), findsOneWidget);
  });

  testWidgets('frame points are the anchors', (tester) async {
    expect(
      await readFramePoints(
        tester,
        layer,
        overrides: data([drifted, entryOnly]),
      ),
      [drifted.entry, entryOnly.entry],
    );
  });

  testWidgets('moving the map does not rebuild the marks', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([drifted, entryOnly]),
      center: const LatLng(12.15, -68.2),
      zoom: 9,
    );
    final before = tester.widget(find.byType(ClusteredMarksLayer));
    await moveMap(tester, zoom: 9.5, center: const LatLng(12.2, -68.25));
    await moveMap(tester, zoom: kDriftMinZoom + 1);
    // The same widget object: its parent did not build again, so no mark
    // was allocated for the move.
    expect(
      identical(tester.widget(find.byType(ClusteredMarksLayer)), before),
      isTrue,
    );
    // The drift overlay still follows the zoom.
    expect(
      find.byKey(const ValueKey('entry_exit_drift_lines')),
      findsOneWidget,
    );
  });

  testWidgets('a screen reader can tell a dive\'s entry from its exit', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([drifted]),
      center: const LatLng(12.0, -67.995),
      zoom: kDriftMinZoom,
    );
    String label(MapMarkShape shape) =>
        tester.widget<MapMark>(mark(shape, 'd1')).semanticsLabel;
    final entry = label(MapMarkShape.triangleDown);
    final exit = label(MapMarkShape.triangleUp);
    expect(entry, isNot(exit));
    expect(entry, contains(', Entry, Dive #12'));
    expect(exit, contains(', Exit, Dive #12'));
  });
}
