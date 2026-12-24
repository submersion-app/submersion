import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/records_layer.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_record_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = RecordsLayer();
  final date = DateTime.utc(2025, 3, 1, 9);
  const blueHole = LatLng(28.57, 34.53);
  const silfra = LatLng(64.25, -21.12);

  MapRecordEntry entry(
    MapRecordKind kind, {
    LatLng? at = blueHole,
    double? value,
    String? site = 'Blue Hole',
    int? number,
  }) => MapRecordEntry(
    kind: kind,
    diveId: 'd-${kind.name}',
    diveNumber: number,
    date: date,
    siteName: site,
    position: at,
    value: value,
  );

  List<Object> data(List<MapRecordEntry> entries) => [
    mapRecordEntriesProvider.overrideWith((ref) async => entries),
  ];

  testWidgets('a flag is labelled with the record and its value in the '
      'diver\'s units', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([entry(MapRecordKind.deepest, value: 62)]),
      center: blueHole,
      zoom: 9,
    );
    expect(find.text('Deepest 62.0m'), findsOneWidget);
  });

  testWidgets('an imperial diver reads the flag in feet', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([entry(MapRecordKind.deepest, value: 62)]),
      center: blueHole,
      zoom: 9,
      settings: const AppSettings(depthUnit: DepthUnit.feet),
    );
    expect(find.textContaining('Deepest 203'), findsOneWidget);
    expect(find.textContaining('ft'), findsOneWidget);
  });

  testWidgets('two records at one site read as one flag with +1', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        entry(MapRecordKind.first),
        entry(MapRecordKind.deepest, value: 62),
      ]),
      center: blueHole,
      zoom: 9,
    );
    expect(find.byType(MapLabelMark), findsOneWidget);
    expect(find.text('Deepest 62.0m +1'), findsOneWidget);
  });

  testWidgets('a record with no number is flagged by its name alone', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([entry(MapRecordKind.northernmost, at: silfra)]),
      center: silfra,
      zoom: 9,
    );
    expect(find.text('Northernmost'), findsOneWidget);
  });

  testWidgets('tapping a flag lists its records, each with its dive', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        entry(MapRecordKind.deepest, value: 62, number: 41),
        entry(MapRecordKind.longest, value: 4500),
      ]),
      center: blueHole,
      zoom: 9,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(MapLabelMark),
        matching: find.byType(Text),
      ),
    );
    await settleMap(tester);

    expect(container.read(selectedMapItemProvider)?.layerId, kRecordsLayerId);
    expect(find.byType(MapRecordCard), findsOneWidget);
    expect(find.text('Blue Hole'), findsOneWidget);
    expect(find.text('Deepest Dive'), findsOneWidget);
    expect(find.text('Longest Dive'), findsOneWidget);
    expect(find.text('62.0m'), findsOneWidget);
    expect(find.text('75 min'), findsOneWidget);
    expect(find.textContaining('Dive #41'), findsOneWidget);
    expect(find.byKey(const ValueKey('record_row_deepest')), findsOneWidget);
  });

  testWidgets('the legend counts the flags\' records and names records '
      'that are not on the map', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        entry(MapRecordKind.deepest, value: 62),
        entry(MapRecordKind.coldest, at: null, value: 4),
        entry(MapRecordKind.last, at: null),
      ]),
      center: blueHole,
      zoom: 9,
    );
    expect(find.text('Records and extremes'), findsOneWidget);
    expect(find.text('1 record'), findsOneWidget);
    expect(find.text('Not on the map: Coldest, Latest dive'), findsOneWidget);
  });

  testWidgets('an empty log shows None in this view', (tester) async {
    await pumpMapLayer(tester, layer, overrides: data(const []));
    expect(find.text('None in this view'), findsOneWidget);
    expect(find.byType(MapLabelMark), findsNothing);
  });

  testWidgets('a card whose flag left the data closes', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([entry(MapRecordKind.deepest, value: 62)]),
    );
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection(kRecordsLayerId, 'nowhere');
    await settleMap(tester);
    expect(container.read(selectedMapItemProvider), isNull);
  });

  testWidgets('Retry reloads the records the flags are read from', (
    tester,
  ) async {
    // The Records page's own provider fails once. The layer reads it, so a
    // retry that reloaded the layer alone would read the same failure.
    var reads = 0;
    await pumpMapLayer(
      tester,
      layer,
      overrides: [
        filteredDiveRecordsProvider.overrideWith((ref) async {
          reads++;
          if (reads == 1) throw StateError('unreadable');
          return DiveRecords();
        }),
      ],
    );
    expect(find.text("Couldn't load this layer"), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await settleMap(tester);
    expect(reads, 2);
    expect(find.text("Couldn't load this layer"), findsNothing);
    expect(find.text('None in this view'), findsOneWidget);
  });
}
