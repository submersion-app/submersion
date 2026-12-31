import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/checklists/presentation/providers/checklist_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/constants/trip_field.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';
import 'package:submersion/features/trips/presentation/pages/trip_list_page.dart';
import 'package:submersion/features/trips/presentation/providers/trip_map_point_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trip_list_world_map_row.dart';
import 'package:submersion/features/trips/presentation/widgets/maps/trips_world_map.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/models/entity_table_config.dart';
import 'package:submersion/shared/providers/entity_table_config_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/select_items_menu.dart';

class _MockTripListNotifier
    extends StateNotifier<AsyncValue<List<TripWithStats>>>
    implements TripListNotifier {
  _MockTripListNotifier() : super(const AsyncValue.data(<TripWithStats>[]));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _TableConfig extends EntityTableConfigNotifier<TripField> {
  _TableConfig()
    : super(
        defaultConfig: EntityTableViewConfig<TripField>(
          columns: [
            EntityTableColumnConfig(field: TripField.tripName, isPinned: true),
          ],
        ),
        fieldFromName: TripFieldAdapter.instance.fieldFromName,
      );
}

final _now = DateTime(2026, 12, 18, 12);

Trip _trip(String id, DateTime start, {TripType type = TripType.shore}) => Trip(
  id: id,
  name: 'Trip $id',
  startDate: start,
  endDate: start.add(const Duration(days: 6)),
  tripType: type,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

final _raja = _trip('raja', DateTime(2027, 3, 3), type: TripType.liveaboard);
final _bonaire = _trip('bonaire', DateTime(2026, 3, 25));
final _redSea = _trip('redsea', DateTime(2026, 10, 2));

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

final _points = {
  'raja': _at('raja', -0.5, 130.6),
  'bonaire': _at('bonaire', 12.1, -68.2),
  'redsea': _at('redsea', 27.2, 33.8),
};

Future<void> _pump(
  WidgetTester tester, {
  List<Trip>? listed,
  Map<String, List<TripMapPoint>>? points,
  ListViewMode mode = ListViewMode.detailed,
  String? highlighted,
  Future<Map<String, List<TripMapPoint>>>? pointsLater,
  Size size = const Size(430, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final trips = [
    for (final t in listed ?? [_raja, _redSea, _bonaire])
      TripWithStats(trip: t, diveCount: 3),
  ];
  final base = await getBaseOverrides();
  final router = GoRouter(
    initialLocation: '/trips',
    routes: [
      GoRoute(
        path: '/trips',
        builder: (context, state) => const TripListPage(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (context, state) =>
                Scaffold(body: Text('detail ${state.pathParameters['id']}')),
          ),
        ],
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...base,
        tripListNotifierProvider.overrideWith((ref) => _MockTripListNotifier()),
        sortedFilteredTripsProvider.overrideWith(
          (ref) => AsyncValue.data(trips),
        ),
        tripListViewModeProvider.overrideWith((ref) => mode),
        tripTableConfigProvider.overrideWith((ref) => _TableConfig()),
        tripMapPointsProvider.overrideWith(
          (ref) => pointsLater ?? Future.value(points ?? _points),
        ),
        if (highlighted != null)
          highlightedTripIdProvider.overrideWith((ref) => highlighted),
        for (final t in trips)
          tripChecklistCombinedProgressProvider(
            t.trip.id,
          ).overrideWith((ref) async => (done: 0, total: 0)),
      ].cast(),
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Finder _pin(String id) => find.byKey(Key('trips-world-map-pin-$id'));

/// The world map that opens the Trips list (issue #5886).
void main() {
  for (final mode in [
    ListViewMode.detailed,
    ListViewMode.compact,
    ListViewMode.dense,
  ]) {
    testWidgets('the list opens on the world map in ${mode.name} mode', (
      tester,
    ) async {
      await withClock(Clock.fixed(_now), () async {
        await _pump(tester, mode: mode);

        expect(find.byType(TripsWorldMap), findsOneWidget);
        final mapTop = tester.getTopLeft(find.byType(TripListWorldMapRow)).dy;
        final firstTrip = tester.getTopLeft(find.text('Trip raja')).dy;
        expect(mapTop, lessThan(firstTrip));
      });
    });
  }

  testWidgets('table mode has no world map', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      await _pump(tester, mode: ListViewMode.table);
      expect(find.byType(TripsWorldMap), findsNothing);
    });
  });

  testWidgets('no map when no listed trip has a point', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      await _pump(tester, points: const {});
      expect(find.byType(TripsWorldMap), findsNothing);
      expect(find.text('Trip raja'), findsOneWidget);
    });
  });

  testWidgets('the map shows only the listed trips', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      await _pump(tester, listed: [_raja, _bonaire]);

      expect(_pin('raja'), findsOneWidget);
      expect(_pin('bonaire'), findsOneWidget);
      expect(_pin('redsea'), findsNothing);
    });
  });

  testWidgets('the map scrolls away with the list', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      final many = [
        for (var i = 0; i < 12; i++)
          _trip('t$i', DateTime(2020 + i % 5, 1, i + 1)),
      ];
      await _pump(
        tester,
        listed: many,
        points: {for (final t in many) t.id: _at(t.id, i2lat(t.id), 10.0)},
      );
      final before = tester.getTopLeft(find.byType(TripListWorldMapRow)).dy;

      // Less than the map's height, so the row is still built to measure.
      await tester.drag(find.text('Trip t0'), const Offset(0, -100));
      await tester.pump();

      expect(
        tester.getTopLeft(find.byType(TripListWorldMapRow)).dy,
        lessThan(before),
      );
    });
  });

  testWidgets('a pin tap opens the trip as its row does', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      await _pump(tester);

      await tester.tap(_pin('bonaire'));
      await tester.pumpAndSettle();

      expect(find.text('detail bonaire'), findsOneWidget);
    });
  });

  testWidgets('in selection mode a pin tap ticks its trip', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      await _pump(tester);
      await enterSelectionViaMenu(tester);

      await tester.tap(_pin('bonaire'));
      await tester.pump();

      final checked = tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .where((c) => c.value ?? false);
      expect(checked, hasLength(1));
      expect(find.text('detail bonaire'), findsNothing);
    });
  });

  testWidgets('the list comes back to the remembered trip below the map', (
    tester,
  ) async {
    await withClock(Clock.fixed(_now), () async {
      final many = [
        for (var i = 0; i < 60; i++)
          _trip('t$i', DateTime(2025, 12, 1).subtract(Duration(days: i * 9))),
      ];
      await _pump(
        tester,
        listed: many,
        points: {for (final t in many) t.id: _at(t.id, 12.1, -68.2)},
        highlighted: 't50',
      );
      await tester.pumpAndSettle();

      expect(find.text('Trip t50'), findsOneWidget);
    });
  });

  testWidgets('while selecting, a pin on the full screen map opens the trip', (
    tester,
  ) async {
    await withClock(Clock.fixed(_now), () async {
      await _pump(tester);
      await enterSelectionViaMenu(tester);

      await tester.tap(find.byKey(const Key('trips-world-map-expand')));
      await tester.pumpAndSettle();
      await tester.tap(_pin('bonaire').last);
      await tester.pumpAndSettle();

      expect(find.text('detail bonaire'), findsOneWidget);
    });
  });

  // Copilot review (#5894): the map's places can arrive after the rows. The
  // list waits for them before coming back to the remembered trip, or the
  // map would push that trip down off a short screen.
  testWidgets('the list comes back to the remembered trip when the map '
      'arrives after the rows', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      final many = [
        for (var i = 0; i < 60; i++)
          _trip('t$i', DateTime(2025, 12, 1).subtract(Duration(days: i * 9))),
      ];
      final places = Completer<Map<String, List<TripMapPoint>>>();
      await _pump(
        tester,
        listed: many,
        highlighted: 't50',
        pointsLater: places.future,
        size: const Size(430, 420),
      );
      await tester.pumpAndSettle();

      places.complete({for (final t in many) t.id: _at(t.id, 12.1, -68.2)});
      await tester.pumpAndSettle();

      // The restore puts the trip a third of the way down the list; a map
      // arriving after it pushed the trip 190 px further, near the bottom.
      final row = tester.getRect(find.text('Trip t50'));
      expect(row.top, lessThan(420 / 2), reason: '$row');
    });
  });
}

/// A latitude per trip id, so a dozen trips spread out rather than share one
/// badge.
double i2lat(String id) => (int.parse(id.substring(1)) * 7 - 40).toDouble();
