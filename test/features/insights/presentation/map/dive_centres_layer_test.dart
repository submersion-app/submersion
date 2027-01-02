import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/presentation/map/layers/dive_centres_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_place_providers.dart';

import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = DiveCentresLayer();
  const kralendijk = LatLng(12.15, -68.27);
  const rincon = LatLng(12.24, -68.33);
  const lacBay = LatLng(12.1, -68.23);

  final busy = MapDiveCentre(
    id: 'busy',
    name: 'Dive Friends',
    position: kralendijk,
    dives: 120,
    firstDive: DateTime.utc(2019, 4, 2),
    lastDive: DateTime.utc(2026, 1, 9),
    fills: 4,
    fillsByMix: const {MapFillMix.nitrox: 3, MapFillMix.air: 1},
  );
  final quiet = MapDiveCentre(
    id: 'quiet',
    name: 'Rincon Divers',
    position: rincon,
    dives: 60,
    firstDive: DateTime.utc(2024, 2, 1),
    lastDive: DateTime.utc(2024, 2, 4),
    fills: 40,
    fillsByMix: const {MapFillMix.nitrox: 40},
  );
  const idle = MapDiveCentre(
    id: 'idle',
    name: 'Lac Bay',
    position: lacBay,
    dives: 0,
    fills: 0,
  );

  List<Object> data(
    List<MapDiveCentre> centres, {
    int noPosition = 0,
    int fillsNoCentre = 0,
    bool passport = false,
  }) => [
    mapDiveCentresProvider.overrideWith(
      (ref) async => MapDiveCentres(
        centres: centres,
        noPosition: noPosition,
        fillsNoCentre: fillsNoCentre,
        hasPassportFills: passport,
      ),
    ),
  ];

  MapMark mark(WidgetTester tester, String id) =>
      tester.widget<MapMark>(find.byKey(ValueKey('centre_mark_$id')));

  Finder onMap(Finder matching) =>
      find.descendant(of: find.byType(FlutterMap), matching: matching);

  testWidgets('a pentagon is drawn per centre and sized by dives, and a '
      'centre with none keeps the smallest size', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([busy, quiet, idle]),
      center: const LatLng(12.17, -68.28),
      zoom: 12,
    );
    expect(mark(tester, 'busy').shape, MapMarkShape.pentagon);
    expect(mark(tester, 'busy').label, isNull);
    expect(mark(tester, 'busy').size, 36);
    expect(mark(tester, 'idle').size, 18);
    expect(mark(tester, 'quiet').size, greaterThan(18));
    expect(mark(tester, 'quiet').size, lessThan(mark(tester, 'busy').size));
  });

  testWidgets('Size by Gas fills resizes the marks and Same size makes '
      'them equal', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([busy, quiet, idle]),
      center: const LatLng(12.17, -68.28),
      zoom: 12,
    );
    expect(find.text('Size by'), findsOneWidget);

    container.read(mapCentreSizeByProvider.notifier).state =
        MapCentreSizeBy.fills;
    await settleMap(tester);
    expect(mark(tester, 'quiet').size, 36);
    expect(mark(tester, 'busy').size, lessThan(36));
    expect(find.text('Larger marks have more gas fills'), findsOneWidget);

    container.read(mapCentreSizeByProvider.notifier).state =
        MapCentreSizeBy.same;
    await settleMap(tester);
    expect(
      {
        for (final id in ['busy', 'quiet', 'idle']) mark(tester, id).size,
      },
      {22.0},
    );
  });

  testWidgets('the card gives the dives with their years and the fills by '
      'mix', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([busy, quiet]),
      center: kralendijk,
      zoom: 13,
    );
    await tester.tap(find.byKey(const ValueKey('centre_mark_busy')));
    await settleMap(tester);

    expect(find.byType(MapRecordCard), findsOneWidget);
    expect(find.text('Dive Friends'), findsOneWidget);
    expect(find.textContaining('120 dives, 2019 to 2026'), findsOneWidget);
    expect(find.textContaining('4 gas fills: 3 nitrox, 1 air'), findsOneWidget);
    expect(find.text('View dives'), findsOneWidget);
    expect(find.text('Open center'), findsOneWidget);
  });

  testWidgets('a card with one year shows one year, and one with nothing '
      'there says neither', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([quiet, idle]),
      center: rincon,
      zoom: 13,
    );
    await tester.tap(find.byKey(const ValueKey('centre_mark_quiet')));
    await settleMap(tester);
    expect(find.textContaining('60 dives, 2024'), findsOneWidget);
    expect(find.textContaining('2024 to'), findsNothing);

    await moveMap(tester, zoom: 13, center: lacBay);
    await tester.tap(find.byKey(const ValueKey('centre_mark_idle')));
    await settleMap(tester);
    expect(find.text('Lac Bay'), findsOneWidget);
    Finder inCard(String text) => find.descendant(
      of: find.byType(MapRecordCard),
      matching: find.textContaining(text),
    );
    expect(inCard('dives'), findsNothing);
    expect(inCard('gas fill'), findsNothing);
    // Nothing to list, so no way offered to an empty list.
    expect(find.text('View dives'), findsNothing);
  });

  testWidgets('the legend counts centres and, with Gas fills, the fills it '
      'could not place', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data(
        [busy, quiet],
        noPosition: 2,
        fillsNoCentre: 5,
        passport: true,
      ),
      center: kralendijk,
      zoom: 12,
    );
    expect(find.text('Dive centers'), findsOneWidget);
    expect(find.text('2 dive centers'), findsOneWidget);
    expect(find.text('Larger marks have more dives'), findsOneWidget);
    expect(find.text('2 dive centers have no position'), findsOneWidget);
    expect(find.textContaining('name no dive center'), findsNothing);
    expect(find.textContaining("cylinder's own history"), findsNothing);

    container.read(mapCentreSizeByProvider.notifier).state =
        MapCentreSizeBy.fills;
    await settleMap(tester);
    expect(find.text('5 gas fills name no dive center'), findsOneWidget);
    expect(find.textContaining("cylinder's own history"), findsOneWidget);
  });

  testWidgets('with nothing to draw the legend says None in this view', (
    tester,
  ) async {
    await pumpMapLayer(tester, layer, overrides: data(const []));
    expect(find.text('None in this view'), findsOneWidget);
  });

  testWidgets('sized by gas fills with no center to draw, the legend still '
      'says which fills it left out', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data(const [], fillsNoCentre: 3, passport: true),
    );
    // Sized by dives, the fills are not this view's business.
    expect(find.text('None in this view'), findsOneWidget);

    container.read(mapCentreSizeByProvider.notifier).state =
        MapCentreSizeBy.fills;
    await settleMap(tester);
    expect(find.text('None in this view'), findsNothing);
    expect(find.text('3 gas fills name no dive center'), findsOneWidget);
    expect(find.textContaining("cylinder's own history"), findsOneWidget);
  });

  testWidgets('a merged mark shows how many centres it holds', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([busy, quiet, idle]),
      center: kralendijk,
      zoom: 4,
    );
    expect(find.byKey(const ValueKey('centre_mark_busy')), findsNothing);
    final merged = tester.widget<MapMark>(onMap(find.byType(MapMark)));
    expect(merged.shape, MapMarkShape.pentagon);
    expect(merged.label, '3');
  });

  testWidgets('five hundred centres build and merge', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        for (var i = 0; i < 500; i++)
          MapDiveCentre(
            id: 'c$i',
            name: 'Centre $i',
            position: LatLng(10 + (i % 25) * 0.2, -70 + (i ~/ 25) * 0.2),
            dives: i,
            fills: 0,
          ),
      ]),
      center: const LatLng(12.5, -68),
      zoom: 5,
    );
    expect(tester.takeException(), isNull);
    final drawn = onMap(find.byType(MapMark)).evaluate().length;
    expect(drawn, greaterThan(0));
    expect(drawn, lessThan(500));
  });

  testWidgets('frame points are the centres\' positions', (tester) async {
    final points = await readFramePoints(
      tester,
      layer,
      overrides: data([busy, idle]),
    );
    expect(points, [kralendijk, lacBay]);
  });
}
