import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/area_totals_layer.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';
import 'map_layer_harness.dart';
import 'site_anchored_fixtures.dart';
import 'site_totals_override.dart';

/// The Insights map's Area totals layer (issue #6431).
void main() {
  late AppDatabase db;
  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = AreaTotalsLayer();
  const home = LatLng(12.1, -68.28);
  // At zoom 11 a pixel is about 0.00069 degrees of longitude.
  const east = LatLng(12.1, -68.1);

  SiteMapAggregate site(
    String id,
    LatLng at, {
    int dives = 1,
    double? deepest,
  }) => SiteMapAggregate(
    siteId: id,
    name: 'Site $id',
    latitude: at.latitude,
    longitude: at.longitude,
    values: SiteMapValues(
      diveCount: dives,
      runtimeSeconds: dives * 1800,
      deepestMeters: deepest,
    ),
  );
  final sites = [
    site('home', home, dives: 6, deepest: 20),
    site('east', east, dives: 4, deepest: 30),
  ];

  final box = find.byKey(const ValueKey('insights_map_area_totals'));
  Finder inBox(String text) =>
      find.descendant(of: box, matching: find.text(text));

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    List<SiteMapAggregate>? at,
    int offMap = 0,
    LatLng center = home,
    double zoom = 11,
    double coveredBottom = 0,
    AppSettings settings = const AppSettings(),
    Size size = const Size(900, 900),
    double? textScale,
  }) => pumpMapLayer(
    tester,
    layer,
    center: center,
    zoom: zoom,
    settings: settings,
    size: size,
    textScale: textScale,
    coveredBottom: coveredBottom,
    overrides: [
      siteTotalsOverride((ref) => at ?? sites),
      offMapDivesOverride((ref) => List.filled(offMap, 'd')),
    ],
  );

  MapController controller(WidgetTester tester) =>
      MapController.of(tester.element(box));

  testWidgets('with every site in view it is the sites\' dives, time and '
      'deepest dive together', (tester) async {
    await pump(tester);
    expect(inBox('In view'), findsOneWidget);
    expect(inBox('10 dives \u2022 2 sites'), findsOneWidget);
    expect(inBox('Time underwater: 5h 0m'), findsOneWidget);
    expect(inBox('Deepest: 30.0m'), findsOneWidget);
    expect(find.text('Totals count the sites in view'), findsOneWidget);
  });

  testWidgets('the deepest dive is in the diver\'s unit', (tester) async {
    await pump(tester, settings: const AppSettings(depthUnit: DepthUnit.feet));
    expect(
      find.descendant(of: box, matching: find.textContaining('ft')),
      findsOneWidget,
    );
  });

  testWidgets('a site panned out of view leaves the totals, while the map '
      'still moves and when it rests', (tester) async {
    await pump(tester);
    final map = controller(tester);
    // Just past the left edge: home is off, east is on.
    map.move(const LatLng(12.1, -67.95), 11);
    await tester.pump();
    map.move(const LatLng(12.1, -67.94), 11);
    await tester.pump(kAreaTotalsPace);
    await tester.pump();
    expect(inBox('4 dives \u2022 1 site'), findsOneWidget);
    map.move(const LatLng(20, -60), 11);
    await tester.pump(kAreaTotalsPace);
    await tester.pump();
    expect(inBox('No dives in view'), findsOneWidget);
    expect(inBox('View dives'), findsNothing);
  });

  testWidgets('a site under the bottom panel is not in view', (tester) async {
    final low = [
      site('home', home, dives: 6),
      // About 250 px below the middle of the map.
      site('low', const LatLng(11.93, -68.28), dives: 4),
    ];
    await pump(tester, at: low);
    expect(inBox('10 dives \u2022 2 sites'), findsOneWidget);
    await pump(tester, at: low, coveredBottom: 300);
    expect(inBox('6 dives \u2022 1 site'), findsOneWidget);
  });

  testWidgets('a site in the next copy of the world counts, once', (
    tester,
  ) async {
    await pump(
      tester,
      at: [
        site('fiji', const LatLng(-17, 179.9), dives: 3),
        site('beyond', const LatLng(-17, -179.9), dives: 2),
      ],
      center: const LatLng(-17, 179.95),
    );
    expect(inBox('5 dives \u2022 2 sites'), findsOneWidget);
    // Zoomed out the world shows more than once.
    controller(tester).move(const LatLng(0, 0), 1);
    await tester.pump(kAreaTotalsPace);
    await tester.pump();
    expect(inBox('5 dives \u2022 2 sites'), findsOneWidget);
  });

  testWidgets('a turned map counts what is on screen', (tester) async {
    // A wide map: east is near its right edge, and off it once the map is
    // turned a quarter.
    await pump(tester, size: const Size(900, 560));
    expect(inBox('10 dives \u2022 2 sites'), findsOneWidget);
    controller(tester).rotate(90);
    await tester.pump(kAreaTotalsPace);
    await tester.pump();
    expect(inBox('6 dives \u2022 1 site'), findsOneWidget);
  });

  testWidgets('it says how many dives are on no map', (tester) async {
    await pump(tester, offMap: 3);
    expect(inBox("3 dives aren't on the map"), findsOneWidget);
    await pump(tester);
    expect(
      find.descendant(of: box, matching: find.textContaining("aren't on")),
      findsNothing,
    );
  });

  testWidgets('it shows progress while the sites load, and a retry when '
      'they cannot be read', (tester) async {
    var reads = 0;
    await pumpMapLayer(
      tester,
      layer,
      overrides: [
        siteTotalsOverride((ref) async {
          if (reads++ == 0) throw StateError('unreadable');
          return sites;
        }),
        offMapDivesOverride((ref) => const []),
      ],
    );
    expect(inBox("Couldn't load this layer"), findsOneWidget);
    await tester.tap(inBox('Retry'));
    await settleMap(tester);
    expect(inBox('10 dives \u2022 2 sites'), findsOneWidget);
  });

  testWidgets('View dives opens the dives of the sites in view', (
    tester,
  ) async {
    late String seen;
    late String away;
    late String dive;
    await tester.runAsync(() async {
      final seed = MapTestSeed(db);
      seen = await seed.site();
      away = await seed.site();
      dive = await seed.dive(siteId: seen);
      await seed.dive(siteId: away);
    });
    expect(
      await openedFromCard(
        tester,
        layer,
        // The layer has no card: its own box carries the button.
        const InsightsMapSelection(kAreaTotalsLayerId, 'none'),
        overrides: [
          siteTotalsOverride(
            (ref) => [site(seen, home), site(away, const LatLng(30, 30))],
          ),
          offMapDivesOverride((ref) => const []),
        ],
        body: (context) => FlutterMap(
          options: const MapOptions(initialCenter: home, initialZoom: 11),
          children: [layer.buildMapLayer(context)],
        ),
      ),
      [dive],
    );
  });

  testWidgets('right to left it still keeps clear of the corner buttons, '
      'which stay at the right', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      size: const Size(600, 740),
      locale: const Locale('ar'),
      overrides: [
        siteTotalsOverride((ref) => sites),
        offMapDivesOverride((ref) => const []),
      ],
    );
    final map = tester.getRect(find.byType(FlutterMap));
    expect(
      tester.getRect(box).right,
      lessThanOrEqualTo(map.right - 16 - MapRoundControl.side),
    );
  });

  testWidgets('on a narrow phone at twice the text size it stays clear of '
      'the corner buttons', (tester) async {
    await pump(tester, size: const Size(360, 740), textScale: 2, offMap: 12);
    expect(tester.takeException(), isNull);
    final map = tester.getRect(find.byType(FlutterMap));
    expect(
      tester.getRect(box).right,
      lessThanOrEqualTo(map.right - 16 - MapRoundControl.side),
    );
  });
}
