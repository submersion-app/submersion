import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/domain/map/map_chamber_records.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/presentation/map/layers/chambers_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_place_providers.dart';
import 'package:submersion/features/safety/data/services/emergency_data_service.dart';
import 'package:submersion/features/safety/domain/entities/emergency_info.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';
import 'map_layer_harness.dart';

void main() {
  late MapTestSeed seed;

  setUp(() async => seed = MapTestSeed(await setUpTestDatabase()));
  tearDown(tearDownTestDatabase);

  const layer = ChambersLayer();
  const curacao = LatLng(12.11, -68.93);
  const bonaire = LatLng(12.15, -68.28);
  const rings = ValueKey('chamber_rings');
  const toggle = ValueKey('insights_map_chamberRings');

  EmergencyChamber entry(
    String id, {
    String name = 'Chamber',
    LatLng at = curacao,
    ChamberCapability capability = ChamberCapability.divingEmergency,
    ChamberVerification via = ChamberVerification.facility,
    bool builtIn = true,
  }) => EmergencyChamber(
    id: id,
    name: name,
    country: 'Curacao',
    city: 'Willemstad',
    phone: '+599 1 000',
    emergencyPhone: '+599 9 111',
    latitude: at.latitude,
    longitude: at.longitude,
    capability: capability,
    availability: ChamberAvailability.h24,
    lastVerified: DateTime.utc(2026, 8, 3),
    verifiedVia: via,
    isBuiltIn: builtIn,
  );

  MapChamber chamber(
    String id, {
    String name = 'Chamber',
    LatLng at = curacao,
    ChamberCapability capability = ChamberCapability.divingEmergency,
    String site = 'Blue Hole',
    double meters = 38000,
    ChamberVerification via = ChamberVerification.facility,
  }) {
    final e = entry(id, name: name, at: at, capability: capability, via: via);
    return MapChamber(
      chamber: e,
      position: at,
      treatsDivers: chamberTreatsDivers(e),
      nearestSite: MapSitePoint(siteId: 's', name: site, position: bonaire),
      nearestSiteMeters: meters,
    );
  }

  List<Object> data(
    List<MapChamber> chambers, {
    int noPosition = 0,
    int sitesBeyond = 0,
    int siteCount = 3,
  }) => [
    mapChambersProvider.overrideWith(
      (ref) async => MapChambers(
        chambers: chambers,
        noPosition: noPosition,
        sitesBeyond: sitesBeyond,
        siteCount: siteCount,
      ),
    ),
  ];

  MapMark mark(WidgetTester tester, String id) =>
      tester.widget<MapMark>(find.byKey(ValueKey('chamber_mark_$id')));

  Finder inLegend(String text) => find.descendant(
    of: find.byType(MapLegendBlock),
    matching: find.text(text),
  );

  Finder onMap(Finder matching) =>
      find.descendant(of: find.byType(FlutterMap), matching: matching);

  testWidgets('a chamber that treats divers gets a cross and three rings, '
      'an elective one a smaller hollow cross and none', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        chamber('treats'),
        chamber('clinic', at: bonaire, capability: ChamberCapability.elective),
      ]),
      center: const LatLng(12.13, -68.6),
      zoom: 9,
    );
    expect(mark(tester, 'treats').shape, MapMarkShape.cross);
    expect(mark(tester, 'treats').hollow, isFalse);
    expect(mark(tester, 'treats').size, 22);
    expect(mark(tester, 'clinic').hollow, isTrue);
    expect(mark(tester, 'clinic').size, 16);
    // One line per ring of the one chamber that treats divers.
    expect(
      tester.widget<PolylineLayer>(find.byKey(rings)).polylines,
      hasLength(3),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a merged mark is hollow when none of its chambers treats '
      'divers, and solid when one does', (tester) async {
    const near = LatLng(12.12, -68.94);
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        chamber('clinic1', capability: ChamberCapability.elective),
        chamber('clinic2', at: near, capability: ChamberCapability.unknown),
      ]),
      center: curacao,
      zoom: 4,
    );
    final clinics = tester.widget<MapMark>(onMap(find.byType(MapMark)));
    expect(clinics.label, '2');
    expect(clinics.hollow, isTrue);

    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        chamber('clinic1', capability: ChamberCapability.elective),
        chamber('treats', at: near),
      ]),
      center: curacao,
      zoom: 4,
    );
    final mixed = tester.widget<MapMark>(onMap(find.byType(MapMark)));
    expect(mixed.label, '2');
    expect(mixed.hollow, isFalse);
  });

  testWidgets('the rings fade outward and the faintest still stands out', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([chamber('treats')]),
      center: curacao,
      zoom: 8,
    );
    final alphas = [
      for (final line
          in tester.widget<PolylineLayer>(find.byKey(rings)).polylines)
        line.color.a,
    ];
    expect(alphas, hasLength(3));
    expect(alphas[0], greaterThan(alphas[1]));
    expect(alphas[1], greaterThan(alphas[2]));
    // Under about 0.6 the outer ring falls below 3:1 on a light basemap.
    expect(alphas[2], greaterThanOrEqualTo(0.6));
  });

  testWidgets('Distance rings off removes the rings and keeps the marks', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([chamber('treats')]),
      center: curacao,
      zoom: 8,
    );
    expect(find.text('Distance rings'), findsOneWidget);
    expect(find.byKey(rings), findsOneWidget);

    await tester.tap(find.byKey(toggle));
    await settleMap(tester);
    expect(find.byKey(rings), findsNothing);
    expect(find.byKey(const ValueKey('chamber_mark_treats')), findsOneWidget);
    // With no rings drawn the legend does not describe them.
    expect(find.textContaining('Rings at'), findsNothing);
  });

  testWidgets('rings are 50, 100 and 250 km, or 30, 60 and 150 miles for a '
      'diver in miles', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([chamber('treats')]),
      center: curacao,
      zoom: 6,
    );
    expect(find.text('Rings at 50 km, 100 km and 250 km'), findsOneWidget);

    await pumpMapLayer(
      tester,
      layer,
      overrides: data([chamber('treats')]),
      center: curacao,
      zoom: 6,
      settings: const AppSettings(distanceUnit: DistanceUnit.miles),
    );
    expect(find.text('Rings at 30 mi, 60 mi and 150 mi'), findsOneWidget);
  });

  testWidgets('a ring\'s distance has room at a large text size', (
    tester,
  ) async {
    double labelWidth() => tester
        .widget<MarkerLayer>(find.byKey(const ValueKey('chamber_ring_labels')))
        .markers
        .first
        .width;
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([chamber('treats')]),
      center: curacao,
      zoom: 8,
    );
    final normal = labelWidth();

    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([chamber('treats')]),
      center: curacao,
      zoom: 8,
    );
    expect(labelWidth(), greaterThanOrEqualTo(normal * 1.9));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the card gives capability, the number to call, the nearest '
      'site and its distance in the diver\'s unit', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([chamber('treats', name: 'St. Elisabeth Hospital')]),
      center: curacao,
      zoom: 9,
    );
    await tester.tap(find.byKey(const ValueKey('chamber_mark_treats')));
    await settleMap(tester);

    final card = find.byType(MapRecordCard);
    Finder inCard(String text) =>
        find.descendant(of: card, matching: find.textContaining(text));
    expect(inCard('St. Elisabeth Hospital'), findsOneWidget);
    expect(inCard('Willemstad'), findsOneWidget);
    expect(inCard('Treats diving injuries'), findsOneWidget);
    expect(inCard('24h'), findsOneWidget);
    // The number to call is the emergency line when there is one.
    expect(inCard('+599 9 111'), findsOneWidget);
    expect(inCard('+599 1 000'), findsNothing);
    expect(inCard('Nearest of your sites: Blue Hole, 38 km'), findsOneWidget);
    expect(inCard('Checked'), findsOneWidget);
    expect(find.text('Chamber directory'), findsOneWidget);
  });

  testWidgets('the card says, as the directory does, when the details were '
      'never confirmed with the facility', (tester) async {
    Finder caveat() => find.descendant(
      of: find.byType(MapRecordCard),
      matching: find.textContaining('Not confirmed with the facility'),
    );
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([chamber('listed', via: ChamberVerification.registry)]),
      center: curacao,
      zoom: 9,
    );
    await tester.tap(find.byKey(const ValueKey('chamber_mark_listed')));
    await settleMap(tester);
    expect(caveat(), findsOneWidget);

    // One checked against the facility's own page carries no such line.
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([chamber('confirmed')]),
      center: curacao,
      zoom: 9,
    );
    await tester.tap(find.byKey(const ValueKey('chamber_mark_confirmed')));
    await settleMap(tester);
    expect(find.byType(MapRecordCard), findsOneWidget);
    expect(caveat(), findsNothing);
  });

  testWidgets('a remote site\'s nearest chamber reads its long distance', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        chamber('far', site: 'Bikini Atoll', meters: 1240000),
      ], sitesBeyond: 1),
      center: curacao,
      zoom: 9,
    );
    await tester.tap(find.byKey(const ValueKey('chamber_mark_far')));
    await settleMap(tester);
    expect(
      find.textContaining('Nearest of your sites: Bikini Atoll, 1240 km'),
      findsOneWidget,
    );
  });

  testWidgets('both caveats also sit under the layer\'s switch, where a '
      'phone with its legend closed still shows them', (tester) async {
    final notes = find.byKey(const ValueKey('insights_map_chamberCaveats'));
    Finder inNotes(String text) =>
        find.descendant(of: notes, matching: find.text(text));
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([chamber('treats')]),
      center: curacao,
      zoom: 8,
    );
    expect(inNotes('Straight-line distance, not travel time.'), findsOneWidget);
    expect(
      inNotes(
        'This list is not complete. A place with no ring may still have a '
        'chamber.',
      ),
      findsOneWidget,
    );
    // Below the layer's own option, as part of it.
    expect(
      tester.getTopLeft(notes).dy,
      greaterThan(tester.getTopLeft(find.byKey(toggle)).dy),
    );

    // Said most of all where the layer draws nothing.
    await pumpMapLayer(tester, layer, overrides: data(const [], siteCount: 0));
    expect(inNotes('Straight-line distance, not travel time.'), findsOneWidget);
  });

  testWidgets('the legend always carries both caveats, and counts what it '
      'could not draw', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data(
        [
          chamber('treats'),
          chamber('clinic', at: bonaire, capability: ChamberCapability.unknown),
        ],
        noPosition: 1,
        sitesBeyond: 2,
      ),
      center: curacao,
      zoom: 8,
    );
    expect(find.text('Emergency chambers'), findsOneWidget);
    expect(find.text('2 chambers'), findsOneWidget);
    expect(find.text('Not confirmed for diving emergencies'), findsOneWidget);
    expect(
      inLegend('Straight-line distance, not travel time.'),
      findsOneWidget,
    );
    expect(
      inLegend(
        'This list is not complete. A place with no ring may still have a '
        'chamber.',
      ),
      findsOneWidget,
    );
    expect(find.text('1 chamber has no position'), findsOneWidget);
    expect(
      find.text(
        '2 of your sites are more than 250 km from a chamber listed here',
      ),
      findsOneWidget,
    );
    expect(find.text('Not affected by the filter'), findsNothing);
  });

  testWidgets('with nothing to measure from the legend says so', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data(const [], noPosition: 1, siteCount: 0),
    );
    expect(onMap(find.byType(MapMark)), findsNothing);
    expect(find.text('No sites to measure from yet'), findsOneWidget);
    expect(find.text('1 chamber has no position'), findsOneWidget);
    expect(
      inLegend('Straight-line distance, not travel time.'),
      findsOneWidget,
    );
    expect(find.text('None in this view'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a filter adds the Not affected by the filter note and '
      'changes nothing else', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([chamber('treats')]),
      center: curacao,
      zoom: 8,
    );
    container.read(insightsFilterProvider.notifier).state =
        const DiveFilterState(minDepth: 30);
    await settleMap(tester);
    expect(find.text('Not affected by the filter'), findsOneWidget);
    expect(find.byKey(const ValueKey('chamber_mark_treats')), findsOneWidget);
  });

  testWidgets('the real provider draws the chambers near a dived site and '
      'drops one the diver hid', (tester) async {
    EmergencyDataService.setBundledChambersForTesting([
      entry('kept', name: 'Kept'),
      entry('hidden', name: 'Hidden', at: const LatLng(12.2, -68.9)),
      entry('far', name: 'Far', at: const LatLng(-33.9, 151.2)),
    ]);
    addTearDown(EmergencyDataService.resetCacheForTesting);
    await tester.runAsync(() async {
      final site = await seed.site(lat: 12.15, lon: -68.28);
      await seed.dive(siteId: site);
    });

    await pumpMapLayer(
      tester,
      layer,
      center: curacao,
      zoom: 8,
      settings: const AppSettings(hiddenChamberIds: {'hidden'}),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await settleMap(tester);

    expect(find.byKey(const ValueKey('chamber_mark_kept')), findsOneWidget);
    expect(find.byKey(const ValueKey('chamber_mark_hidden')), findsNothing);
    expect(find.byKey(const ValueKey('chamber_mark_far')), findsNothing);
    expect(find.text('1 chamber'), findsOneWidget);
  });

  testWidgets('frame points are the chambers, not their rings', (tester) async {
    final points = await readFramePoints(
      tester,
      layer,
      overrides: data([chamber('treats')]),
    );
    expect(points, [curacao]);
  });
}
