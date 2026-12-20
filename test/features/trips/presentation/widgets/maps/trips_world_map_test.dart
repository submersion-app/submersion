import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/maps/presentation/widgets/locked_map_scroll_passthrough.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';
import 'package:submersion/features/maps/presentation/widgets/trackpad_zoom_map.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';
import 'package:submersion/features/trips/presentation/pages/trips_world_map_page.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trip_map_pins.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trips_world_map.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../helpers/mock_providers.dart';

final _today = DateTime(2026, 12, 18);

Trip _trip(String id, {DateTime? start, TripType type = TripType.shore}) =>
    Trip(
      id: id,
      name: 'Trip $id',
      startDate: start,
      endDate: start?.add(const Duration(days: 6)),
      tripType: type,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

List<TripMapPoint> _at(String tripId, double lat, double lon) => [
  TripMapPoint(
    tripId: tripId,
    latitude: lat,
    longitude: lon,
    kind: TripMapPointKind.diveSite,
    label: 'Site of $tripId',
    siteId: 'site-$tripId',
  ),
];

final _past = _trip('bonaire', start: DateTime(2026, 3, 25));
final _upcoming = _trip(
  'raja',
  start: DateTime(2027, 3, 3),
  type: TripType.liveaboard,
);
final _noPoints = _trip('quarry', start: DateTime(2026, 8, 15));

final _points = {
  'bonaire': _at('bonaire', 12.1, -68.2),
  'raja': _at('raja', -0.5, 130.6),
};

Future<List<Trip>> _pump(
  WidgetTester tester, {
  List<Trip>? trips,
  Map<String, List<TripMapPoint>>? points,
  String? selected,
  VoidCallback? onExpand,
  bool interactive = false,
  Size box = const Size(900, 400),
}) async {
  final taps = <Trip>[];
  final overrides = await getBaseOverrides();
  tester.view.physicalSize = const Size(900, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides.cast(),
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: box.width,
              height: box.height,
              child: TripsWorldMap(
                trips: trips ?? [_past, _upcoming, _noPoints],
                points: points ?? _points,
                today: _today,
                onTripTap: taps.add,
                selectedTripId: selected,
                onExpand: onExpand,
                interactive: interactive,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return taps;
}

Finder _pin(String tripId) => find.byKey(Key('trips-world-map-pin-$tripId'));

/// The Trips list's world map (issue #5886): a pin per trip with places,
/// shared badges where pins would overlap, locked in the list.
void main() {
  testWidgets('one pin per trip with points, none for a trip without', (
    tester,
  ) async {
    await _pump(tester);

    expect(_pin('bonaire'), findsOneWidget);
    expect(_pin('raja'), findsOneWidget);
    expect(_pin('quarry'), findsNothing);
  });

  testWidgets("an upcoming trip's pin is tertiary with its type glyph", (
    tester,
  ) async {
    await _pump(tester);

    final raja = tester.widget<TripMapDot>(
      find.descendant(of: _pin('raja'), matching: find.byType(TripMapDot)),
    );
    expect(raja.upcoming, isTrue);
    expect(raja.glyph, Icons.sailing);
    final bonaire = tester.widget<TripMapDot>(
      find.descendant(of: _pin('bonaire'), matching: find.byType(TripMapDot)),
    );
    expect(bonaire.upcoming, isFalse);
  });

  testWidgets('a trip with no dates is pinned as one still to come', (
    tester,
  ) async {
    final undated = _trip('someday');
    await _pump(
      tester,
      trips: [undated],
      points: {'someday': _at('someday', -0.9, -89.6)},
    );

    final dot = tester.widget<TripMapDot>(
      find.descendant(of: _pin('someday'), matching: find.byType(TripMapDot)),
    );
    expect(dot.upcoming, isTrue);
  });

  testWidgets("the selected trip's pin is emphasized", (tester) async {
    await _pump(tester, selected: 'bonaire');

    final dot = tester.widget<TripMapDot>(
      find.descendant(of: _pin('bonaire'), matching: find.byType(TripMapDot)),
    );
    expect(dot.emphasized, isTrue);
  });

  testWidgets('tapping a pin reports its trip', (tester) async {
    final taps = await _pump(tester);

    await tester.tap(_pin('raja'));
    await tester.pump();

    expect(taps, [_upcoming]);
  });

  testWidgets('trips at one place share a badge that opens a sheet of them, '
      'newest first', (tester) async {
    final early = _trip('early', start: DateTime(2024, 5, 1));
    final late = _trip('late', start: DateTime(2026, 5, 1));
    final taps = await _pump(
      tester,
      trips: [early, late],
      points: {
        'early': _at('early', 12.1, -68.2),
        'late': _at('late', 12.1, -68.2),
      },
    );

    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('trips-world-map-group-early')));
    await tester.pumpAndSettle();

    final lateY = tester.getTopLeft(find.text('Trip late')).dy;
    final earlyY = tester.getTopLeft(find.text('Trip early')).dy;
    expect(lateY, lessThan(earlyY));

    await tester.tap(find.text('Trip early'));
    await tester.pumpAndSettle();
    expect(taps, [early]);
  });

  testWidgets('a badge of 300 trips opens a sheet that scrolls to the last', (
    tester,
  ) async {
    final trips = [
      for (var i = 0; i < 300; i++)
        _trip('t$i', start: DateTime(2000).add(Duration(days: i * 7))),
    ];
    await _pump(
      tester,
      trips: trips,
      points: {for (final t in trips) t.id: _at(t.id, 40.0, -74.0)},
    );

    expect(find.text('300'), findsOneWidget);
    await tester.tap(find.byKey(const Key('trips-world-map-group-t0')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('trip-pin-group-sheet')), findsOneWidget);
    expect(find.text('Trip t299'), findsOneWidget);
    // Newest first, so the oldest trip is the last row.
    expect(find.text('Trip t0'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Trip t0'),
      // 300 rows of a list tile's height: 50 steps of this reach the end.
      1500,
      scrollable: find.descendant(
        of: find.byKey(const Key('trip-pin-group-sheet')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Trip t0'), findsOneWidget);
  });

  testWidgets('each pin is a button named for its trip', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);

    expect(
      tester.getSemantics(_pin('raja')),
      matchesSemantics(
        label: 'Trip raja',
        isButton: true,
        hasTapAction: true,
        isSelected: false,
        hasSelectedState: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('the embedded map is locked and has the expand button', (
    tester,
  ) async {
    var expanded = 0;
    await _pump(tester, onExpand: () => expanded++);

    expect(find.byType(LockedMapScrollPassthrough), findsOneWidget);
    expect(find.byType(TrackpadZoomMap), findsNothing);
    expect(find.byType(MapCornerControls), findsNothing);
    await tester.tap(find.byKey(const Key('trips-world-map-expand')));
    expect(expanded, 1);
  });

  testWidgets('the full screen page pans and zooms and carries the layers '
      'control; a pin tap closes it and reports the trip', (tester) async {
    final taps = <Trip>[];
    final overrides = await getBaseOverrides();
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides.cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showTripsWorldMapPage(
                  context,
                  trips: [_past, _upcoming],
                  points: _points,
                  today: _today,
                  onTripTap: taps.add,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(TripsWorldMapPage), findsOneWidget);
    expect(find.byType(TrackpadZoomMap), findsOneWidget);
    expect(find.byType(MapCornerControls), findsOneWidget);
    expect(find.text('Trips map'), findsOneWidget);

    await tester.tap(_pin('bonaire'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TripsWorldMapPage), findsNothing);
    expect(taps, [_past]);
  });

  // A diver who has dived around the world (issue #5886 review): every pin
  // must be on the locked list map, which cannot be panned to find one.
  testWidgets('a locked phone-sized map frames trips all round the world', (
    tester,
  ) async {
    final places = {
      'hawaii': (20.8, -156.3),
      'caribbean': (18.0, -66.0),
      'redsea': (27.2, 33.8),
      'indonesia': (-0.5, 130.6),
      'fiji': (-17.7, 178.0),
      'norway': (69.6, 18.9),
      'newzealand': (-35.1, 174.3),
    };
    final trips = [
      for (final (i, id) in places.keys.indexed)
        _trip(id, start: DateTime(2020 + i, 1, 1)),
    ];
    await _pump(
      tester,
      trips: trips,
      points: {
        for (final MapEntry(key: id, value: (lat, lon)) in places.entries)
          id: _at(id, lat, lon),
      },
      box: const Size(328, 180),
    );

    // Every trip is on the map: as a pin of its own, or counted in a badge,
    // inside the frame. A pin on the very edge may also peek in from the next
    // copy of the world; one copy inside is what counts.
    final mapBox = tester.getRect(find.byType(TripsWorldMap));
    final shown = <String>{};
    for (final id in places.keys) {
      final pin = find.byKey(Key('trips-world-map-pin-$id'));
      final group = find.byKey(Key('trips-world-map-group-$id'));
      for (final finder in [pin, group]) {
        for (final element in finder.evaluate()) {
          final box = element.renderObject! as RenderBox;
          final centre = box.localToGlobal(box.size.center(Offset.zero));
          if (!mapBox.contains(centre)) continue;
          if (identical(finder, pin)) {
            shown.add(id);
          } else {
            final count = int.parse(
              tester
                  .widget<Text>(
                    find
                        .descendant(
                          of: find.byWidget(element.widget),
                          matching: find.byType(Text),
                        )
                        .first,
                  )
                  .data!,
            );
            shown.add('$id+$count');
          }
        }
      }
    }
    final counted = shown.fold<int>(
      0,
      (sum, s) => sum + (s.contains('+') ? int.parse(s.split('+').last) : 1),
    );
    expect(counted, places.length, reason: '$shown');
  });

  testWidgets('a filter that changes the listed trips frames the new ones', (
    tester,
  ) async {
    final bonaire = _trip('bonaire', start: DateTime(2026, 3, 25));
    final raja = _trip('raja', start: DateTime(2026, 1, 3));
    final trips = ValueNotifier<List<Trip>>([bonaire]);
    addTearDown(trips.dispose);
    final overrides = await getBaseOverrides();
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides.cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              height: 300,
              child: ValueListenableBuilder<List<Trip>>(
                valueListenable: trips,
                builder: (_, listed, _) => TripsWorldMap(
                  trips: listed,
                  points: _points,
                  today: _today,
                  onTripTap: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    final before = MapCamera.of(
      tester.element(find.byType(MarkerLayer)),
    ).center;

    trips.value = [raja];
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final after = MapCamera.of(tester.element(find.byType(MarkerLayer))).center;
    expect(after.longitude, closeTo(130.6, 1));
    expect(after, isNot(before));
    final mapBox = tester.getRect(find.byType(TripsWorldMap));
    expect(mapBox.contains(tester.getCenter(_pin('raja'))), isTrue);
  });

  // A portrait phone's full screen map is taller than the whole world at the
  // zoom that shows trips on three oceans; it must still frame every one.
  testWidgets('the full screen map on a portrait phone shows every trip', (
    tester,
  ) async {
    final overrides = await getBaseOverrides();
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final points = {..._points, 'redsea': _at('redsea', 27.2, 33.8)};
    final redSea = _trip('redsea', start: DateTime(2026, 10, 2));
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides.cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TripsWorldMapPage(
            trips: [_past, _upcoming, redSea],
            points: points,
            today: _today,
            onTripTap: (_) {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    final screen = Offset.zero & const Size(430, 900);
    for (final id in ['bonaire', 'raja', 'redsea']) {
      expect(screen.contains(tester.getCenter(_pin(id))), isTrue, reason: id);
    }
  });

  testWidgets('a trip not dated yet comes last in a shared pin sheet, '
      'marked as such', (tester) async {
    final someday = _trip('someday');
    final dated = _trip('dated', start: DateTime(2024, 5, 1));
    final older = _trip('older', start: DateTime(2020, 5, 1));
    await _pump(
      tester,
      trips: [someday, dated, older],
      points: {
        'someday': _at('someday', 12.1, -68.2),
        'dated': _at('dated', 12.1, -68.2),
        'older': _at('older', 12.1, -68.2),
      },
    );

    await tester.tap(find.byKey(const Key('trips-world-map-group-someday')));
    await tester.pumpAndSettle();

    final ys = [
      for (final name in ['Trip dated', 'Trip older', 'Trip someday'])
        tester.getTopLeft(find.text(name)).dy,
    ];
    expect(ys, orderedEquals([...ys]..sort()));
    expect(find.text('Dates not set'), findsOneWidget);
  });
}
