import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame.dart';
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

  group('dives from one spot, which no zoom separates', () {
    const spot = LatLng(12.0, -68.0);

    // Newest first, as the provider gives them: one dive a day back from
    // 20 March 2025.
    List<MapDiveFix> home(int count, {String? Function(int i)? site}) => [
      for (var i = 0; i < count; i++)
        MapDiveFix(
          diveId: 'h$i',
          diveNumber: 100 - i,
          date: DateTime.utc(2025, 3, 20 - i, 9),
          siteName: site == null ? 'Salt Pier' : site(i),
          entry: spot,
        ),
    ];

    // The merged mark is the one that carries a count.
    final merged = find.byWidgetPredicate(
      (w) => w is MapMark && w.label != null,
    );
    String facts(WidgetTester tester) => tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(MapRecordCard),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data ?? '')
        .join('\n');

    testWidgets('more than the limit open one card for them all', (
      tester,
    ) async {
      final fixes = home(kMapFanOutLimit + 1);
      final ids = [for (final f in fixes) f.diveId];
      String? openedRow;
      List<String>? openedIds;
      final container = await pumpMapLayer(
        tester,
        EntryExitLayer(
          openDives: (context, ref, row, diveIds) {
            openedRow = row;
            openedIds = diveIds;
          },
        ),
        overrides: data(fixes),
        center: spot,
        zoom: kInsightsClusterMaxZoom,
      );
      await tester.tap(merged);
      await settleMap(tester);

      expect(
        container.read(selectedMapItemProvider),
        InsightsMapSelection.group(kEntryExitLayerId, ids),
      );
      // Nothing is spread: the card is how these dives are reached.
      expect(mark(MapMarkShape.triangleDown, 'h0'), findsNothing);
      expect(tester.widget<MapMark>(merged).selected, isTrue);

      final card = find.byType(MapRecordCard);
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('9 dives')),
        findsOneWidget,
      );
      // Every dive is from one site, so the card names it, with the days
      // the dives span.
      expect(facts(tester), contains('Salt Pier'));
      expect(facts(tester), contains(' - '));

      await tester.tap(find.text('View dives'));
      expect(openedRow, '9 dives');
      expect(openedIds, ids);

      // A second tap on the mark closes its card.
      await tester.tap(merged);
      await settleMap(tester);
      expect(container.read(selectedMapItemProvider), isNull);
      expect(find.byType(MapRecordCard), findsNothing);
      expect(tester.widget<MapMark>(merged).selected, isFalse);
    });

    testWidgets('up to the limit they spread, each with its own card', (
      tester,
    ) async {
      final container = await pumpMapLayer(
        tester,
        layer,
        overrides: data(home(kMapFanOutLimit)),
        center: spot,
        zoom: kInsightsClusterMaxZoom,
      );
      await tester.tap(merged);
      await settleMap(tester);

      expect(container.read(selectedMapItemProvider), isNull);
      expect(mark(MapMarkShape.triangleDown, 'h0'), findsOneWidget);
      expect(mark(MapMarkShape.triangleDown, 'h7'), findsOneWidget);
    });

    testWidgets('dives from several sites name no site, and dives of one '
        'day show that day', (tester) async {
      final mixed = [
        for (final f in home(3, site: (i) => i.isEven ? 'Salt Pier' : null))
          MapDiveFix(
            diveId: f.diveId,
            date: DateTime.utc(2025, 3, 20, 9 + f.diveNumber! % 3),
            siteName: f.siteName,
            entry: f.entry,
          ),
      ];
      final container = await pumpMapLayer(
        tester,
        layer,
        overrides: data(mixed),
        center: spot,
        zoom: kInsightsClusterMaxZoom,
      );
      container
          .read(selectedMapItemProvider.notifier)
          .state = InsightsMapSelection.group(kEntryExitLayerId, [
        for (final f in mixed) f.diveId,
      ]);
      await settleMap(tester);

      expect(find.text('3 dives'), findsOneWidget);
      expect(facts(tester), isNot(contains('Salt Pier')));
      expect(facts(tester), isNot(contains(' - ')));
    });

    testWidgets('a group counts the dives still in the data, and closes '
        'once none is left', (tester) async {
      final container = await pumpMapLayer(
        tester,
        layer,
        overrides: data(home(2)),
        center: spot,
        zoom: kInsightsClusterMaxZoom,
      );
      final selection = container.read(selectedMapItemProvider.notifier);
      selection.state = InsightsMapSelection.group(kEntryExitLayerId, const [
        'h0',
        'h1',
        'gone',
      ]);
      await settleMap(tester);
      expect(find.text('2 dives'), findsOneWidget);

      selection.state = InsightsMapSelection.group(kEntryExitLayerId, const [
        'gone',
        'also gone',
      ]);
      await settleMap(tester);
      expect(selection.state, isNull);
      expect(find.byType(MapRecordCard), findsNothing);
    });
  });
}
