import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/maps/presentation/widgets/locked_map_scroll_passthrough.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';
import 'package:submersion/features/trips/presentation/pages/trip_plan_map_page.dart';
import 'package:submersion/features/trips/presentation/providers/trip_map_point_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trip_map_pins.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trip_plan_map_banner.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../helpers/mock_providers.dart';

final _trip = Trip(
  id: 'raja',
  name: 'Raja Ampat',
  startDate: DateTime(2027, 3, 3),
  endDate: DateTime(2027, 3, 14),
  tripType: TripType.liveaboard,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

TripMapPoint _wish(String id, double lat, double lon) => TripMapPoint(
  tripId: 'raja',
  latitude: lat,
  longitude: lon,
  kind: TripMapPointKind.wishedSite,
  label: id,
  siteId: id,
);

TripMapPoint _stop(String port, double lat, double lon, int day) =>
    TripMapPoint(
      tripId: 'raja',
      latitude: lat,
      longitude: lon,
      kind: TripMapPointKind.itineraryStop,
      label: port,
      date: DateTime(2027, 3, day),
    );

final _places = [
  _wish('Blue Magic', -0.48, 130.62),
  // Far enough from Blue Magic to keep a pin of its own on the banner.
  _wish('Wayag', -0.17, 130.03),
  _stop('Misool', -1.95, 130.35, 9),
  _stop('Sorong', -0.88, 131.26, 3),
];

Future<List<String>> _pump(
  WidgetTester tester, {
  List<TripMapPoint>? points,
  bool withAddSites = true,
  double? boxHeight,
}) async {
  final adds = <String>[];
  final overrides = await getBaseOverrides();
  tester.view.physicalSize = const Size(430, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final banner = TripPlanMapBanner(
    trip: _trip,
    onAddSites: withAddSites ? () => adds.add('add') : null,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...overrides,
        tripMapPointsProvider.overrideWith(
          (ref) async => {
            if ((points ?? _places).isNotEmpty) 'raja': points ?? _places,
          },
        ),
      ].cast(),
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: boxHeight == null
              ? ListView(children: [banner])
              : Column(
                  children: [
                    SizedBox(
                      height: boxHeight,
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: banner,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return adds;
}

/// A planned trip's map banner (issue #5886).
void main() {
  testWidgets('sites are tertiary dots and stops are flags', (tester) async {
    await _pump(tester);

    final dots = tester.widgetList<TripMapDot>(find.byType(TripMapDot));
    expect(dots, hasLength(2));
    expect(dots.every((d) => d.upcoming), isTrue);
    expect(find.byIcon(Icons.flag), findsNWidgets(2));
  });

  testWidgets('two dated stops draw a dashed route in date order', (
    tester,
  ) async {
    await _pump(tester);

    final layer = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
    final route = layer.polylines.single;
    expect(route.pattern, isNot(const StrokePattern.solid()));
    expect(route.points, const [LatLng(-0.88, 131.26), LatLng(-1.95, 130.35)]);
  });

  testWidgets('one stop draws no route', (tester) async {
    await _pump(
      tester,
      points: [
        _wish('Blue Magic', -0.48, 130.62),
        _stop('Sorong', -0.88, 131.26, 3),
      ],
    );
    expect(find.byType(PolylineLayer), findsNothing);
  });

  testWidgets('the whole banner is one button that opens the full screen map', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);

    expect(find.byType(LockedMapScrollPassthrough), findsOneWidget);
    expect(
      tester.getSemantics(find.byKey(TripPlanMapBanner.bannerKey)),
      matchesSemantics(
        label: 'Map of 4 places on this trip',
        isButton: true,
        hasTapAction: true,
      ),
    );

    // A tap on a pin is a tap on the banner.
    await tester.tap(find.byIcon(Icons.flag).first);
    await tester.pumpAndSettle();
    expect(find.byType(TripPlanMapPage), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('no points shows the invitation, whose button adds sites', (
    tester,
  ) async {
    final adds = await _pump(tester, points: const []);

    expect(find.byType(FlutterMap), findsNothing);
    expect(
      find.text('The sites you want to dive will show on a map here.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Add sites'));
    expect(adds, ['add']);
  });

  testWidgets('no points and nowhere to add sites shows nothing', (
    tester,
  ) async {
    await _pump(tester, points: const [], withAddSites: false);

    expect(find.byType(FlutterMap), findsNothing);
    expect(find.text('Add sites'), findsNothing);
    expect(
      tester
          .getSize(find.byType(TripPlanMapBanner, skipOffstage: false))
          .height,
      0,
    );
  });

  testWidgets('the banner is never taller than a third of its space', (
    tester,
  ) async {
    await _pump(tester, boxHeight: 300);

    expect(tester.getSize(find.byKey(TripPlanMapBanner.bannerKey)).height, 100);
  });

  testWidgets('a banner in a list is phone height', (tester) async {
    await _pump(tester);

    expect(
      tester.getSize(find.byKey(TripPlanMapBanner.bannerKey)).height,
      TripPlanMapBanner.phoneHeight,
    );
  });

  testWidgets('on the full screen map a pin tap shows its name', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.byKey(TripPlanMapBanner.bannerKey));
    await tester.pumpAndSettle();

    expect(find.byType(MapCornerControls), findsOneWidget);
    expect(find.text('Raja Ampat'), findsOneWidget);
    expect(find.byKey(TripPlanMapPage.labelKey), findsNothing);

    await tester.tap(find.byKey(const Key('trip-plan-map-pin-2')));
    await tester.pump();

    expect(
      find.descendant(
        of: find.byKey(TripPlanMapPage.labelKey),
        matching: find.text('Misool'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('on the full screen map a badge lists its places', (
    tester,
  ) async {
    await _pump(
      tester,
      points: [
        _wish('Pier North', 12.1, -68.2),
        _wish('Pier South', 12.10001, -68.20001),
      ],
    );
    await tester.tap(find.byKey(TripPlanMapBanner.bannerKey));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('trip-plan-map-group-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Pier South'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(TripPlanMapPage.labelKey),
        matching: find.text('Pier South'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('while the places load it shows neither map nor invitation', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    final never = Completer<Map<String, List<TripMapPoint>>>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          tripMapPointsProvider.overrideWith((ref) => never.future),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ListView(
              children: [TripPlanMapBanner(trip: _trip, onAddSites: () {})],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(FlutterMap), findsNothing);
    expect(find.text('Add sites'), findsNothing);
  });

  testWidgets('the banner frames its places again when they change', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    final places = StateProvider<List<TripMapPoint>>(
      (ref) => [_wish('Blue Magic', -0.48, 130.62)],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          tripMapPointsProvider.overrideWith(
            (ref) async => {'raja': ref.watch(places)},
          ),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ListView(children: [TripPlanMapBanner(trip: _trip)]),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    ProviderScope.containerOf(
      tester.element(find.byType(TripPlanMapBanner)),
    ).read(places.notifier).state = [
      _wish('Cozumel', 20.3, -87.0),
    ];
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final camera = MapCamera.of(tester.element(find.byType(MarkerLayer).first));
    expect(camera.center.longitude, closeTo(-87.0, 1));
  });

  testWidgets('on the full screen map a badge is named by its count', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      points: [
        _wish('Pier North', 12.1, -68.2),
        _wish('Pier South', 12.10001, -68.20001),
      ],
    );
    await tester.tap(find.byKey(TripPlanMapBanner.bannerKey));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.byKey(const Key('trip-plan-map-group-0'))),
      matchesSemantics(
        label: '2 places here',
        isButton: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  // Review round 1 (#5894): a tall page is taller than the world at the zoom
  // that frames places on two continents; the map must still frame them.
  testWidgets('full screen on a tall tablet frames widely spread places', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    tester.view.physicalSize = const Size(1024, 1366);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Four places a quarter of the globe apart: the narrowest band that holds
    // them spans 270 degrees.
    final spread = [
      _wish('Hawaii', 20.0, -150.0),
      _wish('Cozumel', 20.3, -60.0),
      _wish('Red Sea', 27.2, 30.0),
      _wish('Raja Ampat', -0.5, 120.0),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides.cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TripPlanMapPage(trip: _trip, points: spread),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    final screen = Offset.zero & const Size(1024, 1366);
    for (final i in [0, 1, 2, 3]) {
      final pin = find.byKey(Key('trip-plan-map-pin-$i'));
      expect(pin, findsOneWidget);
      expect(screen.contains(tester.getCenter(pin)), isTrue);
    }
  });
}
