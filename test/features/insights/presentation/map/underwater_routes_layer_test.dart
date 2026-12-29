import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/coverage_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/underwater_routes_layer.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_route_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const routes = UnderwaterRoutesLayer();
  const coverage = CoverageLayer();
  final start = DateTime.utc(2025, 3, 10, 9);
  const anchorA = LatLng(12.08, -68.28);
  const anchorB = LatLng(12.081, -68.281);
  const anchorC = LatLng(12.082, -68.282);

  MapRouteRef route(
    String id,
    LatLng anchor, {
    String? name,
    double? distance,
    double? depth,
  }) => MapRouteRef(
    id: id,
    name: name,
    start: start,
    distanceMeters: distance,
    maxDepthMeters: depth,
    anchor: anchor,
  );

  const lineA = [
    LatLng(12.08, -68.28),
    LatLng(12.0805, -68.2795),
    LatLng(12.081, -68.28),
  ];
  const lineB = [LatLng(12.081, -68.281), LatLng(12.0805, -68.2795)];

  var routeReads = 0;
  setUp(() => routeReads = 0);

  /// The tracks, and the line each id draws. The lines provider is
  /// overridden whole, so no track blob is decoded.
  List<Object> data(
    List<MapRouteRef> refs,
    Map<String, List<LatLng>> lines, {
    int? total,
    int unanchored = 0,
  }) => [
    mapRoutesProvider.overrideWith((ref) async {
      routeReads++;
      return MapRoutes(refs, total ?? refs.length, unanchored);
    }),
    mapRouteLinesProvider.overrideWith((ref) {
      // Loaded together with the tracks, as the real provider is.
      ref.watch(mapRoutesProvider);
      return lines;
    }),
  ];

  testWidgets('a track draws its line and a glyph at its anchor', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      routes,
      overrides: data([route('a', anchorA)], {'a': lineA}),
      center: anchorA,
      zoom: 16,
    );
    final lines = tester.widget<PolylineLayer>(
      find.byKey(const ValueKey('underwater_route_lines')),
    );
    expect(lines.polylines.single.points, lineA);
    expect(
      find.byKey(const ValueKey('underwater_route_glyph_a')),
      findsOneWidget,
    );
  });

  testWidgets('an anchored route with no drawable samples keeps its '
      'glyph', (tester) async {
    await pumpMapLayer(
      tester,
      routes,
      overrides: data([route('a', anchorA)], {'a': const []}),
      center: anchorA,
      zoom: 16,
    );
    expect(find.byKey(const ValueKey('underwater_route_lines')), findsNothing);
    expect(
      find.byKey(const ValueKey('underwater_route_glyph_a')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping the glyph opens the track\'s card in the diver\'s '
      'units', (tester) async {
    final container = await pumpMapLayer(
      tester,
      routes,
      overrides: data(
        [route('a', anchorA, name: 'Wall run', distance: 412, depth: 31.5)],
        {'a': lineA},
      ),
      center: anchorA,
      zoom: 16,
      settings: const AppSettings(depthUnit: DepthUnit.feet),
    );
    await tester.tap(find.byKey(const ValueKey('underwater_route_glyph_a')));
    await settleMap(tester);

    expect(
      container.read(selectedMapItemProvider),
      const InsightsMapSelection(kRoutesLayerId, 'a'),
    );
    expect(find.byType(MapRecordCard), findsOneWidget);
    expect(find.text('Wall run'), findsOneWidget);
    // 412 m and 31.5 m, in feet.
    expect(find.textContaining('Distance: 1352ft'), findsOneWidget);
    expect(find.textContaining('Deepest: 103'), findsOneWidget);
    expect(find.text('Open track'), findsOneWidget);
  });

  testWidgets('a track with no name is titled Underwater track', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      routes,
      overrides: data([route('a', anchorA)], {'a': lineA}),
    );
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection(kRoutesLayerId, 'a');
    await settleMap(tester);
    expect(find.text('Underwater track'), findsOneWidget);
  });

  testWidgets('coverage draws one metre-width band per track', (tester) async {
    await pumpMapLayer(
      tester,
      coverage,
      overrides: data(
        [route('a', anchorA), route('b', anchorB)],
        {'a': lineA, 'b': lineB},
      ),
      center: anchorA,
      zoom: 17,
    );
    for (final (id, line) in [('a', lineA), ('b', lineB)]) {
      final band = tester.widget<PolylineLayer>(
        find.byKey(ValueKey('coverage_band_$id')),
      );
      final polyline = band.polylines.single;
      expect(polyline.points, line);
      expect(polyline.useStrokeWidthInMeter, isTrue);
      expect(polyline.strokeWidth, kCoverageWidthMeters);
      expect(polyline.color.a, closeTo(kCoverageAlpha, 0.01));
    }
  });

  testWidgets('coverage skips a track with no line', (tester) async {
    await pumpMapLayer(
      tester,
      coverage,
      overrides: data([route('a', anchorA)], {'a': const []}),
    );
    expect(find.byType(PolylineLayer), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('coverage frames only the tracks it may draw a band along', (
    tester,
  ) async {
    // b has loaded with a single point, so it has no band; c is still
    // loading, so it may yet have one.
    final refs = [
      route('a', anchorA),
      route('b', anchorB),
      route('c', anchorC),
    ];
    final lines = {
      'a': lineA,
      'b': const [anchorB],
    };
    expect(
      await readFramePoints(tester, coverage, overrides: data(refs, lines)),
      [anchorA, anchorC],
    );
    // Underwater tracks draws a glyph at every anchor, so it frames them all.
    expect(
      await readFramePoints(tester, routes, overrides: data(refs, lines)),
      [anchorA, anchorB, anchorC],
    );
  });

  testWidgets('coverage with no band to draw frames nothing, so the page '
      'can call the map empty', (tester) async {
    expect(
      await readFramePoints(
        tester,
        coverage,
        overrides: data([route('a', anchorA)], {'a': const []}),
      ),
      isEmpty,
    );
  });

  testWidgets('the coverage legend shows its swatches only with a band to '
      'draw, and counts the tracks that have none', (tester) async {
    await pumpMapLayer(
      tester,
      coverage,
      overrides: data(
        [route('a', anchorA)],
        {
          'a': const [anchorA],
        },
      ),
    );
    expect(find.text('Underwater coverage'), findsOneWidget);
    expect(find.text('Passed once'), findsNothing);
    expect(find.text('Passed more than once'), findsNothing);
    expect(find.text('Zoom in to a site to see it'), findsNothing);
    expect(
      find.text('1 underwater track has no recorded positions'),
      findsOneWidget,
    );
    expect(find.text('None in this view'), findsNothing);

    await pumpMapLayer(
      tester,
      coverage,
      overrides: data(
        [route('a', anchorA), route('b', anchorB), route('c', anchorC)],
        {'a': lineA, 'b': const [], 'c': const []},
      ),
    );
    expect(find.text('Passed once'), findsOneWidget);
    expect(find.text('Zoom in to a site to see it'), findsOneWidget);
    expect(
      find.text('2 underwater tracks have no recorded positions'),
      findsOneWidget,
    );
  });

  testWidgets('the coverage legend keeps its swatches while a line is '
      'still loading', (tester) async {
    await pumpMapLayer(
      tester,
      coverage,
      overrides: data([route('a', anchorA)], const {}),
    );
    expect(find.text('Passed once'), findsOneWidget);
    expect(find.textContaining('no recorded positions'), findsNothing);
  });

  testWidgets('both layers on read the tracks once', (tester) async {
    await pumpMapLayer(
      tester,
      routes,
      alsoDrawn: const [coverage],
      overrides: data([route('a', anchorA)], {'a': lineA}),
      center: anchorA,
      zoom: 17,
    );
    expect(find.byKey(const ValueKey('coverage_band_a')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('underwater_route_lines')),
      findsOneWidget,
    );
    expect(routeReads, 1);
  });

  testWidgets('the legends count tracks that are not placed', (tester) async {
    await pumpMapLayer(
      tester,
      routes,
      overrides: data([route('a', anchorA)], {'a': lineA}, unanchored: 2),
    );
    expect(find.text('Underwater tracks'), findsOneWidget);
    expect(
      find.text("2 underwater tracks aren't placed on the map"),
      findsOneWidget,
    );

    await pumpMapLayer(
      tester,
      coverage,
      overrides: data([route('a', anchorA)], {'a': lineA}, unanchored: 1),
    );
    expect(find.text('Underwater coverage'), findsOneWidget);
    expect(find.text('Passed once'), findsOneWidget);
    expect(find.text('Passed more than once'), findsOneWidget);
    expect(find.text('Within 5m of each track'), findsOneWidget);
    expect(find.text('Zoom in to a site to see it'), findsOneWidget);
    expect(
      find.text("1 underwater track isn't placed on the map"),
      findsOneWidget,
    );
  });

  testWidgets('the coverage width follows the diver\'s units', (tester) async {
    await pumpMapLayer(
      tester,
      coverage,
      overrides: data([route('a', anchorA)], {'a': lineA}),
      settings: const AppSettings(depthUnit: DepthUnit.feet),
    );
    expect(find.text('Within 16ft of each track'), findsOneWidget);
  });

  testWidgets('with no tracks both legends say none', (tester) async {
    await pumpMapLayer(tester, routes, overrides: data(const [], const {}));
    expect(find.text('None in this view'), findsOneWidget);
    await pumpMapLayer(tester, coverage, overrides: data(const [], const {}));
    expect(find.text('None in this view'), findsOneWidget);
  });

  testWidgets('the cap is stated when it dropped tracks', (tester) async {
    await pumpMapLayer(
      tester,
      routes,
      overrides: data([route('a', anchorA)], {'a': lineA}, total: 240),
    );
    expect(find.text('Showing the newest 1 of 240'), findsOneWidget);
  });

  testWidgets('coverage frames the anchors, as Underwater tracks does', (
    tester,
  ) async {
    final refs = [route('a', anchorA), route('b', anchorB)];
    final lines = {'a': lineA, 'b': lineB};
    expect(
      await readFramePoints(tester, coverage, overrides: data(refs, lines)),
      [anchorA, anchorB],
    );
    expect(
      await readFramePoints(tester, routes, overrides: data(refs, lines)),
      [anchorA, anchorB],
    );
  });
}
