import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/checklists/presentation/providers/checklist_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/constants/trip_field.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/pages/trip_list_page.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/upcoming_trip_banner.dart';
import 'package:submersion/features/trips/presentation/widgets/upcoming_trip_stripe.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/models/entity_table_config.dart';
import 'package:submersion/shared/providers/entity_table_config_providers.dart';
import 'package:submersion/shared/widgets/master_detail/keyboard_list_navigator.dart';

import '../../../../helpers/mock_providers.dart';

// ---------------------------------------------------------------------------
// Mock notifiers (copied from trip_list_page_test.dart scaffolding)
// ---------------------------------------------------------------------------

class _MockTripListNotifier
    extends StateNotifier<AsyncValue<List<TripWithStats>>>
    implements TripListNotifier {
  _MockTripListNotifier() : super(const AsyncValue.data(<TripWithStats>[]));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _TestTripTableConfigNotifier
    extends EntityTableConfigNotifier<TripField> {
  _TestTripTableConfigNotifier()
    : super(
        defaultConfig: EntityTableViewConfig<TripField>(
          columns: [
            EntityTableColumnConfig(field: TripField.tripName, isPinned: true),
          ],
        ),
        fieldFromName: TripFieldAdapter.instance.fieldFromName,
      );
}

// ---------------------------------------------------------------------------
// Helper to build the widget under test inside a GoRouter
// ---------------------------------------------------------------------------

Widget _buildTestWidget({required List<Override> overrides}) {
  final router = GoRouter(
    initialLocation: '/trips',
    routes: [
      GoRoute(
        path: '/trips',
        builder: (context, state) => const TripListPage(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (context, state) => const Scaffold(body: Text('detail')),
          ),
        ],
      ),
    ],
  );

  return ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(
      routerConfig: router,
      // The assertions read English labels, so do not follow the host locale.
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  );
}

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

/// Local midnight [days] calendar days from today, read from `clock` so a
/// test can pin "today". Built with calendar arithmetic, not by adding a
/// `Duration`: a `Duration` is elapsed time, so a window that crosses a
/// daylight-saving fall-back lands at 23:00 on the previous calendar day and
/// the countdown (which counts calendar days, correctly) reads one short.
DateTime _dayOffset(int days) {
  final now = clock.now();
  return DateTime(now.year, now.month, now.day + days);
}

void main() {
  // The fixtures below count calendar days from today, the way the countdown
  // does (Trip.daysUntilStart). Adding a Duration to local midnight instead
  // lands an hour short of the target day across a DST fall-back, so the
  // trip started a day early and the countdown read 23 (#3152). Pinned to a
  // date whose +24 days crosses the US and EU fall-back; CI runs in UTC, so
  // this only bites in a DST zone, where the suite is run locally.
  test('_dayOffset counts calendar days across a DST change', () {
    withClock(Clock.fixed(DateTime(2026, 10, 9, 12)), () {
      expect(_dayOffset(24), DateTime(2026, 11, 2));
      expect(calendarDaysBetween(clock.now(), _dayOffset(24)), 24);
    });
  });

  group('TripListContent upcoming section', () {
    late SharedPreferences prefs;
    late Trip upcomingTrip;
    late Trip inProgressTrip;
    late Trip pastTrip;

    /// The three trips, dated from [clock]'s today.
    void makeTrips() {
      final now = clock.now();
      upcomingTrip = Trip(
        id: 'trip-upcoming',
        name: 'Cozumel',
        startDate: _dayOffset(24),
        endDate: _dayOffset(31),
        createdAt: now,
        updatedAt: now,
      );
      inProgressTrip = Trip(
        id: 'trip-inprogress',
        name: 'Bonaire',
        startDate: _dayOffset(-2),
        endDate: _dayOffset(3),
        createdAt: now,
        updatedAt: now,
      );
      pastTrip = Trip(
        id: 'trip-past',
        name: 'Truk Lagoon',
        startDate: _dayOffset(-30),
        endDate: _dayOffset(-20),
        createdAt: now,
        updatedAt: now,
      );
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      makeTrips();
    });

    List<Override> baseOverrides(
      List<TripWithStats> trips, {
      Map<String, ({int done, int total})> checklistProgress = const {},
      ListViewMode mode = ListViewMode.detailed,
    }) {
      final overrides = <Override>[
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        currentDiverIdProvider.overrideWith(
          (ref) => MockCurrentDiverIdNotifier(),
        ),
        tripListNotifierProvider.overrideWith((ref) => _MockTripListNotifier()),
        sortedFilteredTripsProvider.overrideWith(
          (ref) => AsyncValue.data(trips),
        ),
        tripListViewModeProvider.overrideWith((ref) => mode),
        tripTableConfigProvider.overrideWith(
          (ref) => _TestTripTableConfigNotifier(),
        ),
      ];
      for (final trip in trips) {
        final progress = checklistProgress[trip.trip.id];
        overrides.add(
          tripChecklistCombinedProgressProvider(
            trip.trip.id,
          ).overrideWith((ref) async => progress ?? (done: 0, total: 0)),
        );
      }
      return overrides;
    }

    Future<void> setMobileSize(WidgetTester tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
    }

    testWidgets('partitions trips into Current, Upcoming and Past', (
      tester,
    ) async {
      await setMobileSize(tester);

      final trips = [
        TripWithStats(trip: pastTrip),
        TripWithStats(trip: inProgressTrip),
        TripWithStats(trip: upcomingTrip),
      ];

      await tester.pumpWidget(
        _buildTestWidget(overrides: baseOverrides(trips)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Current Trip'), findsOneWidget);
      expect(find.text('Upcoming'), findsOneWidget);
      expect(find.text('Past Trips'), findsOneWidget);

      // A running trip has its own section above Upcoming (#5710).
      final inProgressHeaderY = tester.getTopLeft(find.text('Current Trip')).dy;
      final upcomingHeaderY = tester.getTopLeft(find.text('Upcoming')).dy;
      final pastHeaderY = tester.getTopLeft(find.text('Past Trips')).dy;
      final inProgressNameY = tester.getTopLeft(find.text('Bonaire')).dy;
      final upcomingNameY = tester.getTopLeft(find.text('Cozumel')).dy;
      final pastNameY = tester.getTopLeft(find.text('Truk Lagoon')).dy;

      expect(inProgressHeaderY, lessThan(inProgressNameY));
      expect(inProgressNameY, lessThan(upcomingHeaderY));
      expect(upcomingHeaderY, lessThan(upcomingNameY));
      expect(upcomingNameY, lessThan(pastHeaderY));
      expect(pastHeaderY, lessThan(pastNameY));
    });

    testWidgets('upcoming tiles show countdown and progress', (tester) async {
      await setMobileSize(tester);

      final trips = [
        TripWithStats(trip: inProgressTrip),
        TripWithStats(trip: upcomingTrip),
        TripWithStats(trip: pastTrip),
      ];

      await tester.pumpWidget(
        _buildTestWidget(
          overrides: baseOverrides(
            trips,
            checklistProgress: {upcomingTrip.id: (done: 3, total: 12)},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('In 24 days'), findsOneWidget);
      // The section header says it; the banner does not repeat it (#5710).
      expect(find.text('Current Trip'), findsOneWidget);
      expect(find.text('In progress'), findsNothing);
      expect(find.text('3 of 12 to-dos done'), findsOneWidget);
    });

    testWidgets('a running trip\'s banner keeps its checklist progress', (
      tester,
    ) async {
      await setMobileSize(tester);
      await tester.pumpWidget(
        _buildTestWidget(
          overrides: baseOverrides(
            [TripWithStats(trip: inProgressTrip)],
            checklistProgress: {inProgressTrip.id: (done: 5, total: 6)},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('5 of 6 to-dos done'), findsOneWidget);
      expect(find.text('In progress'), findsNothing);
    });

    testWidgets('an upcoming trip\'s banner is part of its row', (
      tester,
    ) async {
      // The banner belongs to the trip's row, so a click on it moves the
      // keyboard cursor there (#3224).
      await setMobileSize(tester);

      await tester.pumpWidget(
        _buildTestWidget(
          overrides: baseOverrides([TripWithStats(trip: upcomingTrip)]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(UpcomingTripBanner), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byType(UpcomingTripBanner),
          matching: find.byType(KeyboardListItem),
        ),
        findsOneWidget,
      );
    });

    // Pinned, so this does not quietly depend on the date the suite runs.
    // 2026-10-09 is 24 days before the US fall-back on 2026-11-01, so a
    // fixture built from elapsed time starts the trip on 2026-11-01 23:00
    // and the tile reads "In 23 days". Green on a UTC runner either way,
    // which is why this file is on the CI Timezone Tests list.
    testWidgets('countdown keeps its count when the window crosses a '
        'daylight-saving change (regression #3152)', (tester) async {
      await setMobileSize(tester);

      await withClock(Clock.fixed(DateTime(2026, 10, 9, 12)), () async {
        final now = clock.now();
        final trip = Trip(
          id: 'trip-dst',
          name: 'Cozumel',
          startDate: _dayOffset(24),
          endDate: _dayOffset(31),
          createdAt: now,
          updatedAt: now,
        );
        // Ties the fixture to the pinned day: a helper that ignored `clock`
        // could otherwise still yield "In 24 days" by coincidence.
        expect(trip.startDate, DateTime(2026, 11, 2));

        await tester.pumpWidget(
          _buildTestWidget(
            overrides: baseOverrides([TripWithStats(trip: trip)]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('In 24 days'), findsOneWidget);
      });
    });

    testWidgets('past-only list renders without an Upcoming header', (
      tester,
    ) async {
      await setMobileSize(tester);

      final trips = [TripWithStats(trip: pastTrip)];

      await tester.pumpWidget(
        _buildTestWidget(overrides: baseOverrides(trips)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Upcoming'), findsNothing);
      expect(find.text('Past Trips'), findsNothing);
    });

    // Upcoming and in-progress rows carry a stripe on their leading edge in
    // every list view, so they read apart from past trips (#5384).
    Finder stripeInRowOf(String tripName) => find.descendant(
      of: find.ancestor(
        of: find.text(tripName),
        matching: find.byType(KeyboardListItem),
      ),
      matching: find.byKey(upcomingTripStripeKey),
    );

    for (final mode in [
      ListViewMode.detailed,
      ListViewMode.compact,
      ListViewMode.dense,
    ]) {
      testWidgets('${mode.name}: upcoming rows carry the stripe, past rows '
          'do not', (tester) async {
        await setMobileSize(tester);
        // A fixed today: from the real one, a range that crosses into the
        // next year carries the year and, in the test font's square glyphs,
        // overflows the compact row's 400px on some days and not others.
        await withClock(Clock.fixed(DateTime(2026, 10, 9, 12)), () async {
          makeTrips();
          final trips = [
            TripWithStats(trip: upcomingTrip),
            TripWithStats(trip: inProgressTrip),
            TripWithStats(trip: pastTrip),
          ];

          await tester.pumpWidget(
            _buildTestWidget(overrides: baseOverrides(trips, mode: mode)),
          );
          await tester.pumpAndSettle();

          expect(stripeInRowOf('Cozumel'), findsOneWidget);
          expect(stripeInRowOf('Bonaire'), findsOneWidget);
          expect(stripeInRowOf('Truk Lagoon'), findsNothing);
        });
      });
    }

    testWidgets('table: upcoming rows carry the stripe, past rows do not', (
      tester,
    ) async {
      // Table view has no section headers, so the stripe is the only thing
      // telling upcoming trips from past ones there (#5384).
      await setMobileSize(tester);
      await tester.pumpWidget(
        _buildTestWidget(
          overrides: baseOverrides([
            TripWithStats(trip: upcomingTrip),
            TripWithStats(trip: inProgressTrip),
            TripWithStats(trip: pastTrip),
          ], mode: ListViewMode.table),
        ),
      );
      await tester.pumpAndSettle();

      Finder stripeInTableRowOf(String tripName) => find.descendant(
        of: find.ancestor(
          of: find.text(tripName),
          matching: find.byType(UpcomingTripStripe),
        ),
        matching: find.byKey(upcomingTripStripeKey),
      );
      expect(stripeInTableRowOf('Cozumel'), findsOneWidget);
      expect(stripeInTableRowOf('Bonaire'), findsOneWidget);
      expect(stripeInTableRowOf('Truk Lagoon'), findsNothing);
      expect(find.byKey(upcomingTripStripeKey), findsNWidgets(2));
    });

    testWidgets('a trip ending today keeps the stripe; one that ended '
        'yesterday loses it', (tester) async {
      await setMobileSize(tester);
      // A fixed clock, so the dates built here and the list's own clock read
      // fall on the same day even when the run straddles midnight.
      await withClock(Clock.fixed(DateTime(2026, 3, 10, 12)), () async {
        final now = clock.now();
        final endsToday = Trip(
          id: 'trip-ends-today',
          name: 'Ends Today',
          startDate: _dayOffset(-5),
          endDate: _dayOffset(0),
          createdAt: now,
          updatedAt: now,
        );
        final endedYesterday = Trip(
          id: 'trip-ended-yesterday',
          name: 'Ended Yesterday',
          startDate: _dayOffset(-6),
          endDate: _dayOffset(-1),
          createdAt: now,
          updatedAt: now,
        );

        await tester.pumpWidget(
          _buildTestWidget(
            overrides: baseOverrides([
              TripWithStats(trip: endsToday),
              TripWithStats(trip: endedYesterday),
            ]),
          ),
        );
        await tester.pumpAndSettle();
      });

      expect(stripeInRowOf('Ends Today'), findsOneWidget);
      expect(stripeInRowOf('Ended Yesterday'), findsNothing);
    });

    testWidgets('a row built after midnight still matches its section', (
      tester,
    ) async {
      // The list splits its sections once per build, but ListView.builder
      // builds rows lazily. A row scrolled into view after midnight must
      // still be marked as the Current Trip section it sits in (#5384).
      await setMobileSize(tester);
      final day = DateTime(2026, 3, 10);
      final created = DateTime(2026, 1, 1);
      Trip trip(String id, String name, int start, int end) => Trip(
        id: id,
        name: name,
        startDate: DateTime(day.year, day.month, day.day + start),
        endDate: DateTime(day.year, day.month, day.day + end),
        createdAt: created,
        updatedAt: created,
      );
      // Enough longer trips, starting earlier, to push the target row well
      // below the first screen and its cache extent.
      final trips = [
        for (var i = 0; i < 12; i++)
          TripWithStats(trip: trip('long-$i', 'Long $i', -30, 5)),
        TripWithStats(trip: trip('ends-today', 'Ends Today', -1, 0)),
      ];

      await withClock(Clock.fixed(DateTime(2026, 3, 10, 23, 59)), () async {
        await tester.pumpWidget(
          _buildTestWidget(overrides: baseOverrides(trips)),
        );
        await tester.pumpAndSettle();
      });
      expect(find.text('Ends Today'), findsNothing);

      await withClock(Clock.fixed(DateTime(2026, 3, 11, 0, 1)), () async {
        await tester.scrollUntilVisible(
          find.text('Ends Today'),
          300,
          scrollable: find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
      });

      expect(stripeInRowOf('Ends Today'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('Ends Today'),
          matching: find.byType(KeyboardListItem),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Ends Today'),
            matching: find.byType(KeyboardListItem),
          ),
          matching: find.byType(UpcomingTripBanner),
        ),
        findsOneWidget,
      );
      // The banner counts from the same date as the section, so the trip
      // still reads as in progress, with no countdown, rather than a
      // zero-day one (#5710: the section header says it is in progress).
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Ends Today'),
            matching: find.byType(KeyboardListItem),
          ),
          matching: find.byIcon(Icons.schedule),
        ),
        findsNothing,
      );
    });
  });
}
