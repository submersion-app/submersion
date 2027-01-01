import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/landmarks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_place_providers.dart';
import 'package:submersion/features/site_scape/presentation/site_feature_glyph.dart';

import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = LandmarksLayer();
  const hooker = LatLng(12.104, -68.287);

  const bow = MapLandmark(
    id: 'bow',
    siteId: 's1',
    siteName: 'Hilma Hooker',
    typeName: 'wreck',
    name: 'Bow',
    position: hooker,
    bearingDeg: 90,
    depthMeters: 28.5,
    notes:
        'Lies on her starboard side.\nPenetration is for the trained.\n'
        'A third line that the card leaves out.',
  );
  const mooring = MapLandmark(
    id: 'mooring',
    siteId: 's1',
    siteName: 'Hilma Hooker',
    typeName: 'mooring',
    position: LatLng(12.1045, -68.2868),
  );
  const elsewhere = MapLandmark(
    id: 'elsewhere',
    siteId: 's2',
    siteName: 'Elphinstone',
    typeName: 'hazard',
    name: 'Down current',
    position: LatLng(25.3, 34.86),
  );
  const odd = MapLandmark(
    id: 'odd',
    siteId: 's1',
    siteName: 'Hilma Hooker',
    typeName: 'typeFromANewerBuild',
    position: LatLng(12.1038, -68.2872),
  );

  List<Object> data(List<MapLandmark> landmarks, {int noPosition = 0}) => [
    mapLandmarksProvider.overrideWith(
      (ref) async => MapLandmarks(landmarks, noPosition),
    ),
  ];

  Finder markOf(String id) => find.byKey(ValueKey('landmark_mark_$id'));

  Finder inLegend(String text) => find.descendant(
    of: find.byType(MapLegendBlock),
    matching: find.text(text),
  );

  /// The note under the layer's switch in the panel.
  Finder inOptions(String text) => find.descendant(
    of: find.byKey(const ValueKey('insights_map_landmarksNotes')),
    matching: find.text(text),
  );

  testWidgets('nothing is drawn below zoom 14 and the legend says how many '
      'there are to see', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([bow, mooring, elsewhere]),
      center: hooker,
      zoom: 12,
    );
    expect(find.byType(SiteFeatureGlyph), findsNothing);
    expect(find.text('Landmarks'), findsOneWidget);
    expect(inLegend('Zoom in to see 3 landmarks'), findsOneWidget);
  });

  testWidgets('zoomed out, the layer\'s switch says to zoom in as well, '
      'where a phone with its legend closed still shows it', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([bow, mooring, elsewhere]),
      center: hooker,
      zoom: 16,
    );
    // While they are drawn there is nothing to explain.
    expect(
      find.byKey(const ValueKey('insights_map_landmarksNotes')),
      findsNothing,
    );

    await moveMap(tester, zoom: 12);
    expect(inOptions('Zoom in to see 3 landmarks'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('from zoom 14 each feature in view is drawn with its type\'s '
      'glyph, and one outside the view is not built', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([bow, mooring, elsewhere]),
      center: hooker,
      zoom: 16,
    );
    expect(markOf('bow'), findsOneWidget);
    expect(markOf('mooring'), findsOneWidget);
    expect(markOf('elsewhere'), findsNothing);
    final glyph = tester.widget<SiteFeatureGlyph>(
      find.descendant(
        of: markOf('bow'),
        matching: find.byType(SiteFeatureGlyph),
      ),
    );
    expect(glyph.typeName, 'wreck');
    expect(find.textContaining('Zoom in'), findsNothing);
  });

  testWidgets('a feature with a bearing is turned to it, whatever its '
      'type', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([bow, mooring]),
      center: hooker,
      zoom: 16,
    );
    double angleOf(String id) => tester
        .widget<Transform>(
          find.descendant(of: markOf(id), matching: find.byType(Transform)),
        )
        .transform
        .getRotation()
        .entry(1, 0);
    // A wreck at 90 degrees: sin(90) in the rotation's first column.
    expect(angleOf('bow'), closeTo(math.sin(math.pi / 2), 1e-9));
    expect(angleOf('mooring'), closeTo(0, 1e-9));
  });

  testWidgets('an unknown type draws the generic marker', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([odd]),
      center: hooker,
      zoom: 16,
    );
    expect(
      find.descendant(of: markOf('odd'), matching: find.byIcon(Icons.place)),
      findsOneWidget,
    );
  });

  testWidgets('the card gives type, depth in the diver\'s unit, bearing, '
      'site and two lines of notes', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([bow, mooring]),
      center: hooker,
      zoom: 16,
    );
    await tester.tap(markOf('bow'));
    await settleMap(tester);

    final card = find.byType(MapRecordCard);
    Finder inCard(String text) =>
        find.descendant(of: card, matching: find.textContaining(text));
    expect(inCard('Bow'), findsOneWidget);
    expect(inCard('Wreck'), findsOneWidget);
    expect(inCard('Depth: 28.5m'), findsOneWidget);
    expect(inCard('Bearing: 090'), findsOneWidget);
    expect(inCard('Hilma Hooker'), findsOneWidget);
    final notes = tester.widget<Text>(inCard('Lies on her starboard side'));
    expect(notes.maxLines, 2);
    expect(find.text('Open site'), findsOneWidget);
  });

  testWidgets('an unnamed feature is titled by its type', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([bow, mooring]),
      center: hooker,
      zoom: 16,
    );
    await tester.tap(markOf('mooring'));
    await settleMap(tester);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('map_record_card_title')))
          .data,
      'Mooring',
    );
  });

  testWidgets('zoomed in, the legend has a row per type present', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([bow, mooring, odd, elsewhere]),
      center: hooker,
      zoom: 16,
    );
    expect(find.text('Wreck: 1'), findsOneWidget);
    expect(find.text('Mooring: 1'), findsOneWidget);
    expect(find.text('Hazard: 1'), findsOneWidget);
    expect(find.text('typeFromANewerBuild: 1'), findsOneWidget);

    await moveMap(tester, zoom: 10);
    expect(inLegend('Zoom in to see 4 landmarks'), findsOneWidget);
    expect(find.text('Wreck: 1'), findsNothing);
  });

  testWidgets('a feature just across the date line from the view\'s centre '
      'is still drawn', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data(const [
        MapLandmark(
          id: 'west',
          siteId: 's9',
          siteName: 'Taveuni',
          typeName: 'mooring',
          position: LatLng(-16.8, -179.9995),
        ),
        MapLandmark(
          id: 'east',
          siteId: 's9',
          siteName: 'Taveuni',
          typeName: 'wreck',
          position: LatLng(-16.8, 179.9992),
        ),
      ]),
      center: const LatLng(-16.8, 179.9995),
      zoom: 16,
    );
    expect(markOf('east'), findsWidgets);
    expect(markOf('west'), findsWidgets);
  });

  testWidgets('zooming out past the line closes a landmark\'s card', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([bow, mooring]),
      center: hooker,
      zoom: 16,
    );
    await tester.tap(markOf('bow'));
    await settleMap(tester);
    expect(find.byType(MapRecordCard), findsOneWidget);

    await moveMap(tester, zoom: 10);
    await settleMap(tester);
    expect(find.byType(MapRecordCard), findsNothing);
    expect(container.read(selectedMapItemProvider), isNull);
  });

  testWidgets('landmarks at one position sit side by side, so each can be '
      'opened', (tester) async {
    const entry = MapLandmark(
      id: 'entry',
      siteId: 's',
      siteName: 'Hilma Hooker',
      typeName: 'entry',
      position: hooker,
    );
    const moored = MapLandmark(
      id: 'moored',
      siteId: 's',
      siteName: 'Hilma Hooker',
      typeName: 'mooring',
      position: hooker,
    );
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([entry, moored]),
      center: hooker,
      zoom: 17,
    );
    // Neither covers the other's centre.
    final a = tester.getRect(markOf('entry'));
    final b = tester.getRect(markOf('moored'));
    expect(a.contains(b.center), isFalse);
    expect(b.contains(a.center), isFalse);

    for (final id in ['entry', 'moored']) {
      await tester.tap(markOf(id));
      await settleMap(tester);
      expect(
        container.read(selectedMapItemProvider),
        InsightsMapSelection(kLandmarksLayerId, id),
        reason: id,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a landmark marked on its site\'s own position sits beside it, '
      'so the site under it can still be tapped', (tester) async {
    const onSite = MapLandmark(
      id: 'entry',
      siteId: 's',
      siteName: 'Hilma Hooker',
      typeName: 'entry',
      position: hooker,
      sitePosition: hooker,
    );
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([onSite]),
      center: hooker,
      zoom: 17,
    );
    final site = tester.getCenter(find.byType(FlutterMap));
    final mark = tester.getRect(markOf('entry'));
    // The smallest site mark is 20 px across, and all of it is clear.
    expect(mark.right, lessThanOrEqualTo(site.dx - 10 + 0.01));
    expect(mark.center.dy, closeTo(site.dy, 0.5));

    await tester.tapAt(site);
    await settleMap(tester);
    expect(container.read(selectedMapItemProvider), isNull);

    await tester.tap(markOf('entry'));
    await settleMap(tester);
    expect(
      container.read(selectedMapItemProvider),
      const InsightsMapSelection(kLandmarksLayerId, 'entry'),
    );
  });

  testWidgets('landmarks eleven metres apart, which the closest zoom cannot '
      'separate, can both be opened there', (tester) async {
    // 0.0001 degrees of latitude: about 38 px at this map's closest zoom,
    // less than one mark.
    const close = LatLng(12.1041, -68.287);
    const one = MapLandmark(
      id: 'one',
      siteId: 's',
      siteName: 'Hilma Hooker',
      typeName: 'wreck',
      position: hooker,
    );
    const two = MapLandmark(
      id: 'two',
      siteId: 's',
      siteName: 'Hilma Hooker',
      typeName: 'hazard',
      position: close,
    );
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([one, two]),
      center: hooker,
      zoom: 19,
    );
    final a = tester.getRect(markOf('one'));
    final b = tester.getRect(markOf('two'));
    expect(a.contains(b.center), isFalse);
    expect(b.contains(a.center), isFalse);
    expect(a.overlaps(b.deflate(1)), isFalse);

    for (final id in ['one', 'two']) {
      await tester.tap(markOf(id));
      await settleMap(tester);
      expect(
        container.read(selectedMapItemProvider),
        InsightsMapSelection(kLandmarksLayerId, id),
        reason: id,
      );
    }
  });

  testWidgets('landmarks a few steps apart keep their own positions', (
    tester,
  ) async {
    // About 55 m north: zooming in tells them apart.
    const north = LatLng(12.1045, -68.287);
    const one = MapLandmark(
      id: 'one',
      siteId: 's',
      siteName: 'Hilma Hooker',
      typeName: 'wreck',
      position: hooker,
    );
    const two = MapLandmark(
      id: 'two',
      siteId: 's',
      siteName: 'Hilma Hooker',
      typeName: 'hazard',
      position: north,
    );
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([one, two]),
      center: hooker,
      zoom: 17,
    );
    // Straight above one another, as they are on the ground.
    expect(
      tester.getCenter(markOf('one')).dx,
      closeTo(tester.getCenter(markOf('two')).dx, 0.5),
    );
  });

  testWidgets('with no landmark the legend says None in this view', (
    tester,
  ) async {
    await pumpMapLayer(tester, layer, overrides: data(const []), zoom: 16);
    expect(find.text('None in this view'), findsOneWidget);
    expect(find.byType(MarkerLayer), findsNothing);
  });

  testWidgets('the legend counts the landmarks the map cannot place, zoomed '
      'in and zoomed out', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([bow, mooring], noPosition: 2),
      center: hooker,
      zoom: 16,
    );
    expect(find.text('Wreck: 1'), findsOneWidget);
    expect(inLegend("2 landmarks can't be placed on the map"), findsOneWidget);

    await moveMap(tester, zoom: 12);
    expect(inLegend('Zoom in to see 2 landmarks'), findsOneWidget);
    expect(inLegend("2 landmarks can't be placed on the map"), findsOneWidget);
  });

  testWidgets('with only landmarks the map cannot place the legend counts '
      'them, and says neither None nor to zoom in', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data(const [], noPosition: 1),
      zoom: 12,
    );
    expect(find.text('None in this view'), findsNothing);
    expect(find.textContaining('Zoom in'), findsNothing);
    expect(inLegend("1 landmark can't be placed on the map"), findsOneWidget);
    expect(find.byType(MarkerLayer), findsNothing);
  });

  testWidgets('frame points are the landmarks', (tester) async {
    final points = await readFramePoints(
      tester,
      layer,
      overrides: data([bow, elsewhere]),
    );
    expect(points, [hooker, const LatLng(25.3, 34.86)]);
  });
}
