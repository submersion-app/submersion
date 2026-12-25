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
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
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
// Tests
// ---------------------------------------------------------------------------

/// The trip list puts trips not dated yet in their own section, first
/// (issue #5287), and every density says their dates are not set.
void main() {
  late SharedPreferences prefs;
  final made = DateTime(2026, 1, 1);

  DateTime day(int days) {
    final now = clock.now();
    return DateTime(now.year, now.month, now.day + days);
  }

  Trip undated(String id, String name) =>
      Trip(id: id, name: name, createdAt: made, updatedAt: made);
  Trip dated(String id, String name, int from, int to) => Trip(
    id: id,
    name: name,
    startDate: day(from),
    endDate: day(to),
    createdAt: made,
    updatedAt: made,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  List<Override> overrides(
    List<TripWithStats> trips, {
    ListViewMode mode = ListViewMode.detailed,
  }) => [
    sharedPreferencesProvider.overrideWithValue(prefs),
    settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
    currentDiverIdProvider.overrideWith((ref) => MockCurrentDiverIdNotifier()),
    tripListNotifierProvider.overrideWith((ref) => _MockTripListNotifier()),
    sortedFilteredTripsProvider.overrideWith((ref) => AsyncValue.data(trips)),
    tripListViewModeProvider.overrideWith((ref) => mode),
    tripTableConfigProvider.overrideWith(
      (ref) => _TestTripTableConfigNotifier(),
    ),
    for (final t in trips)
      tripChecklistCombinedProgressProvider(
        t.trip.id,
      ).overrideWith((ref) async => (done: 0, total: 0)),
  ];

  Future<void> setSize(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  final l10n = AppLocalizationsEn();

  testWidgets('undated trips come first, under their own header', (
    tester,
  ) async {
    await setSize(tester, const Size(400, 900));
    final trips = [
      TripWithStats(trip: dated('past', 'Cozumel', -90, -83)),
      TripWithStats(trip: undated('dream', 'Raja Ampat')),
      TripWithStats(trip: dated('up', 'Bonaire', 40, 47)),
    ];
    await tester.pumpWidget(_buildTestWidget(overrides: overrides(trips)));
    await tester.pumpAndSettle();

    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(y(l10n.trips_list_undatedSection), lessThan(y('Raja Ampat')));
    expect(y('Raja Ampat'), lessThan(y(l10n.trips_list_upcomingSection)));
    expect(y(l10n.trips_list_upcomingSection), lessThan(y('Bonaire')));
    expect(y('Bonaire'), lessThan(y(l10n.trips_list_pastSection)));
    expect(find.text(l10n.trips_list_datesNotSet), findsOneWidget);
  });

  // A running trip sits under its own header above Upcoming (#5710).
  for (final mode in [
    ListViewMode.detailed,
    ListViewMode.compact,
    ListViewMode.dense,
  ]) {
    testWidgets('the ${mode.name} list puts a running trip in progress', (
      tester,
    ) async {
      // Wide enough for the test font's box glyphs to fit a compact tile's
      // full date range on one line.
      await setSize(tester, const Size(800, 900));
      final trips = [
        TripWithStats(trip: dated('past', 'Cozumel', -90, -83)),
        TripWithStats(trip: dated('up', 'Bonaire', 40, 47)),
        TripWithStats(trip: dated('now', 'Red Sea', -2, 5)),
      ];
      await tester.pumpWidget(
        _buildTestWidget(overrides: overrides(trips, mode: mode)),
      );
      await tester.pumpAndSettle();

      double y(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(y(l10n.trips_list_currentSection(1)), lessThan(y('Red Sea')));
      expect(y('Red Sea'), lessThan(y(l10n.trips_list_upcomingSection)));
      expect(y(l10n.trips_list_upcomingSection), lessThan(y('Bonaire')));
      expect(y('Bonaire'), lessThan(y(l10n.trips_list_pastSection)));
      expect(y(l10n.trips_list_pastSection), lessThan(y('Cozumel')));
    });
  }

  testWidgets('a running side trip outside the current section says so', (
    tester,
  ) async {
    // Its larger trip has no dates, so the group sits under Not Dated Yet,
    // not under the Current Trip header: the banner keeps its label.
    await setSize(tester, const Size(800, 900));
    final side = dated('side', 'Dahab', -1, 1).copyWith(parentTripId: 'egypt');
    await tester.pumpWidget(
      _buildTestWidget(
        overrides: overrides([
          TripWithStats(trip: undated('egypt', 'Egypt')),
          TripWithStats(trip: side),
        ]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.trips_list_currentSection(1)), findsNothing);
    expect(find.text(l10n.trips_list_inProgress), findsOneWidget);
  });

  testWidgets('a running side trip under a running larger trip says so', (
    tester,
  ) async {
    // The Current Trip header speaks for the larger trip alone. Of its side
    // trips one has ended, one is under way and one is still to come, so the
    // one under way keeps its label.
    await setSize(tester, const Size(800, 1200));
    Trip side(String id, String name, int from, int to) =>
        dated(id, name, from, to).copyWith(parentTripId: 'indonesia');
    await tester.pumpWidget(
      _buildTestWidget(
        overrides: overrides([
          TripWithStats(trip: dated('indonesia', 'Indonesia', -11, 18)),
          TripWithStats(trip: side('ended', 'Raja Ampat', -10, -4)),
          TripWithStats(trip: side('now', 'Komodo', -2, 4)),
          TripWithStats(trip: side('later', 'Bali', 8, 13)),
        ]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.trips_list_currentSection(1)), findsOneWidget);
    // Once in the list, and in Komodo's row: not in the larger trip's.
    final label = find.text(l10n.trips_list_inProgress);
    expect(label, findsOneWidget);
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Komodo'),
          matching: find.byType(KeyboardListItem),
        ),
        matching: label,
      ),
      findsOneWidget,
    );
  });

  testWidgets('two running trips are Current Trips', (tester) async {
    await setSize(tester, const Size(400, 900));
    await tester.pumpWidget(
      _buildTestWidget(
        overrides: overrides([
          TripWithStats(trip: dated('a', 'Red Sea', -2, 5)),
          TripWithStats(trip: dated('b', 'Dahab', -1, 1)),
        ]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.trips_list_currentSection(2)), findsOneWidget);
    expect(find.text(l10n.trips_list_currentSection(1)), findsNothing);
  });

  testWidgets('a running trip alone has no Upcoming header', (tester) async {
    await setSize(tester, const Size(400, 900));
    await tester.pumpWidget(
      _buildTestWidget(
        overrides: overrides([
          TripWithStats(trip: dated('now', 'Red Sea', 0, 0)),
          TripWithStats(trip: dated('past', 'Cozumel', -90, -83)),
        ]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.trips_list_currentSection(1)), findsOneWidget);
    expect(find.text(l10n.trips_list_upcomingSection), findsNothing);
    expect(find.text(l10n.trips_list_pastSection), findsOneWidget);
  });

  testWidgets('a list of undated trips alone has just their header', (
    tester,
  ) async {
    await setSize(tester, const Size(400, 900));
    await tester.pumpWidget(
      _buildTestWidget(
        overrides: overrides([TripWithStats(trip: undated('d', 'Alor'))]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.trips_list_undatedSection), findsOneWidget);
    expect(find.text(l10n.trips_list_currentSection(1)), findsNothing);
    expect(find.text(l10n.trips_list_upcomingSection), findsNothing);
    expect(find.text(l10n.trips_list_pastSection), findsNothing);
  });

  for (final mode in [ListViewMode.compact, ListViewMode.dense]) {
    testWidgets('the ${mode.name} tile says the dates are not set', (
      tester,
    ) async {
      await setSize(tester, const Size(400, 900));
      await tester.pumpWidget(
        _buildTestWidget(
          overrides: overrides([
            TripWithStats(trip: undated('d', 'Alor')),
          ], mode: mode),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(l10n.trips_list_datesNotSet), findsOneWidget);
    });
  }

  for (final size in [const Size(375, 812), const Size(1280, 800)]) {
    testWidgets('many undated and dated trips lay out at ${size.width}', (
      tester,
    ) async {
      await setSize(tester, size);
      final trips = [
        for (var i = 0; i < 30; i++)
          TripWithStats(
            trip: undated('u$i', 'A trip to a far reef with a long name $i'),
          ),
        for (var i = 0; i < 300; i++)
          TripWithStats(trip: dated('d$i', 'Trip $i', -i * 10, -i * 10 + 5)),
      ];
      await tester.pumpWidget(_buildTestWidget(overrides: overrides(trips)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(l10n.trips_list_undatedSection), findsOneWidget);
    });
  }
}
