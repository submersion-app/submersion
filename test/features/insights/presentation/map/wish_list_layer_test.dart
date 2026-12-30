import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/wish_list_layer.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_place_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = WishListLayer();
  const elphinstone = LatLng(25.3, 34.86);
  const daedalus = LatLng(24.92, 35.87);

  final twice = MapWishSite(
    siteId: 'a',
    name: 'Elphinstone',
    position: elphinstone,
    trips: [
      MapWishTrip(
        tripId: 't1',
        name: 'Red Sea South',
        start: DateTime.utc(2027, 3, 1),
        end: DateTime.utc(2027, 3, 8),
        planned: true,
      ),
      const MapWishTrip(tripId: 't2', name: 'Some day'),
    ],
  );
  const once = MapWishSite(
    siteId: 'b',
    name: 'Daedalus',
    position: daedalus,
    trips: [MapWishTrip(tripId: 't2', name: 'Some day')],
  );

  List<Object> data(List<MapWishSite> sites, {int noPosition = 0}) => [
    mapWishesProvider.overrideWith((ref) async => MapWishes(sites, noPosition)),
  ];

  testWidgets('a star is drawn per wished site, with a count for more than '
      'one trip', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([twice, once]),
      center: const LatLng(25.1, 35.3),
      zoom: 8,
    );
    final a = tester.widget<MapMark>(find.byKey(const ValueKey('wish_mark_a')));
    final b = tester.widget<MapMark>(find.byKey(const ValueKey('wish_mark_b')));
    expect(a.shape, MapMarkShape.star);
    expect(a.label, '2');
    expect(b.label, isNull);
  });

  testWidgets('wished sites that merge are counted as sites, not as '
      'trips', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([twice, once]),
      center: const LatLng(25.1, 35.3),
      zoom: 3,
    );
    final merged = tester.widget<MapMark>(
      find.descendant(
        of: find.byType(FlutterMap),
        matching: find.byType(MapMark),
      ),
    );
    expect(merged.shape, MapMarkShape.star);
    // Two sites with three trips between them.
    expect(merged.label, '2');
    expect(
      merged.semanticsLabel,
      allOf(startsWith('Wish list'), contains('2 wished sites')),
    );
  });

  testWidgets('the card lists the trips and marks a planned one', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([twice]),
      center: elphinstone,
      zoom: 9,
    );
    await tester.tap(find.byKey(const ValueKey('wish_mark_a')));
    await settleMap(tester);

    final card = find.byType(MapRecordCard);
    Finder inCard(String text) =>
        find.descendant(of: card, matching: find.textContaining(text));
    expect(inCard('Elphinstone'), findsOneWidget);
    expect(inCard('Red Sea South'), findsOneWidget);
    expect(inCard('Some day'), findsOneWidget);
    expect(inCard('Planned'), findsOneWidget);
    expect(inCard('2027'), findsOneWidget);
    expect(find.text('Open site'), findsOneWidget);
  });

  testWidgets('a trip row opens the trip', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          ...data([twice]),
        ],
        child: WishListCard(
          siteId: 'a',
          openTrip: (context, id) => opened.add(id),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('wish_row_t2')));
    expect(opened, ['t2']);
  });

  testWidgets('the legend counts sites and those with no position, and '
      'says the filter does not apply while one is on', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([twice, once], noPosition: 3),
      center: elphinstone,
      zoom: 8,
    );
    expect(find.text('Wish list'), findsOneWidget);
    expect(find.text('2 wished sites'), findsOneWidget);
    expect(find.text('3 wished sites have no position'), findsOneWidget);
    expect(find.text('Not affected by the filter'), findsNothing);

    container.read(insightsFilterProvider.notifier).state =
        const DiveFilterState(minDepth: 30);
    await settleMap(tester);
    expect(find.text('Not affected by the filter'), findsOneWidget);
    expect(find.byKey(const ValueKey('wish_mark_a')), findsOneWidget);
  });

  testWidgets('with nothing wished the legend says None in this view', (
    tester,
  ) async {
    await pumpMapLayer(tester, layer, overrides: data(const []));
    expect(find.text('None in this view'), findsOneWidget);
  });

  testWidgets('frame points are the wished sites', (tester) async {
    final points = await readFramePoints(
      tester,
      layer,
      overrides: data([twice, once]),
    );
    expect(points, [elphinstone, daedalus]);
  });
}
