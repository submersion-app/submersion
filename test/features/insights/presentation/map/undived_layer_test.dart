import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/undived_layer.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_place_providers.dart';

import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = UndivedLayer();
  const elphinstone = LatLng(25.3, 34.86);
  const daedalus = LatLng(24.92, 35.87);

  const wished = MapUndivedSite(
    siteId: 'a',
    name: 'Elphinstone',
    position: elphinstone,
    place: 'Red Sea',
    wished: true,
  );
  const plain = MapUndivedSite(
    siteId: 'b',
    name: 'Daedalus',
    position: daedalus,
  );

  List<Object> data(List<MapUndivedSite> sites, {int noPosition = 0}) => [
    mapUndivedSitesProvider.overrideWith(
      (ref) async => MapUndived(sites, noPosition),
    ),
  ];

  Finder onMap(Finder matching) =>
      find.descendant(of: find.byType(FlutterMap), matching: matching);

  testWidgets('a small ring is drawn per site and a merged mark counts its '
      'sites', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([wished, plain]),
      center: const LatLng(25.1, 35.3),
      zoom: 8,
    );
    final a = tester.widget<MapMark>(
      find.byKey(const ValueKey('undived_mark_a')),
    );
    expect(a.shape, MapMarkShape.dotRing);
    expect(a.label, isNull);
    expect(a.size, lessThan(22));

    await moveMap(tester, zoom: 3);
    expect(find.byKey(const ValueKey('undived_mark_a')), findsNothing);
    expect(tester.widget<MapMark>(onMap(find.byType(MapMark))).label, '2');
  });

  testWidgets('the card says Not dived yet, where it is and whether it is '
      'wished for', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([wished, plain]),
      center: elphinstone,
      zoom: 9,
    );
    await tester.tap(find.byKey(const ValueKey('undived_mark_a')));
    await settleMap(tester);
    final card = find.byType(MapRecordCard);
    Finder inCard(String text) =>
        find.descendant(of: card, matching: find.textContaining(text));
    expect(inCard('Elphinstone'), findsOneWidget);
    expect(inCard('Red Sea'), findsOneWidget);
    expect(inCard('Not dived yet'), findsOneWidget);
    expect(inCard('On a wish list'), findsOneWidget);
    expect(find.text('Open site'), findsOneWidget);

    await moveMap(tester, zoom: 9, center: daedalus);
    await tester.tap(find.byKey(const ValueKey('undived_mark_b')));
    await settleMap(tester);
    expect(inCard('Daedalus'), findsOneWidget);
    expect(inCard('On a wish list'), findsNothing);
  });

  testWidgets('the legend counts the sites and says the filter does not '
      'apply while one is on', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([wished, plain]),
      center: elphinstone,
      zoom: 8,
    );
    expect(find.text('Sites not dived'), findsOneWidget);
    expect(find.text('2 sites not dived'), findsOneWidget);
    expect(find.text('Not affected by the filter'), findsNothing);

    container.read(insightsFilterProvider.notifier).state =
        const DiveFilterState(minDepth: 30);
    await settleMap(tester);
    expect(find.text('Not affected by the filter'), findsOneWidget);
  });

  testWidgets('with every site dived the legend says None in this view', (
    tester,
  ) async {
    await pumpMapLayer(tester, layer, overrides: data(const []));
    expect(find.text('None in this view'), findsOneWidget);
  });

  testWidgets('the legend counts the sites not dived that have no position', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([wished, plain], noPosition: 3),
      center: elphinstone,
      zoom: 8,
    );
    expect(find.text('2 sites not dived'), findsOneWidget);
    expect(find.text('3 sites not dived have no position'), findsOneWidget);
  });

  testWidgets('with only sites that have no position the legend counts '
      'them, and does not say None', (tester) async {
    await pumpMapLayer(tester, layer, overrides: data(const [], noPosition: 1));
    expect(find.text('None in this view'), findsNothing);
    expect(find.text('1 site not dived has no position'), findsOneWidget);
    expect(find.textContaining('0 sites'), findsNothing);
  });

  testWidgets('ten thousand sites build without a timeout', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        for (var i = 0; i < 10000; i++)
          MapUndivedSite(
            siteId: 's$i',
            name: 'Site $i',
            position: LatLng(-60 + (i % 100) * 1.2, -170 + (i ~/ 100) * 3.4),
          ),
      ]),
      center: const LatLng(0, 0),
      zoom: 3,
    );
    expect(tester.takeException(), isNull);
    final drawn = onMap(find.byType(MapMark)).evaluate().length;
    expect(drawn, greaterThan(0));
    expect(drawn, lessThan(10000));
    expect(find.text('10000 sites not dived'), findsOneWidget);
  });

  testWidgets('frame points are the sites', (tester) async {
    final points = await readFramePoints(
      tester,
      layer,
      overrides: data([wished, plain]),
    );
    expect(points, [elphinstone, daedalus]);
  });
}
