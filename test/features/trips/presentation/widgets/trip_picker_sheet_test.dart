import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_picker.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_app.dart';

void main() {
  testWidgets('a failed trip load says so without the exception', (
    tester,
  ) async {
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          allTripsProvider.overrideWith(
            (ref) => Future<List<Trip>>.error(StateError('database is locked')),
          ),
        ],
        child: TripPickerSheet(
          scrollController: scrollController,
          selectedTrip: null,
          onTripSelected: (_) {},
          onCreateNewTrip: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("Couldn't load your trips."), findsOneWidget);
    expect(find.textContaining('database is locked'), findsNothing);
  });

  group('packed trips (issue #2654)', () {
    // The tile dates come from intl, which reads the process-wide
    // Intl.defaultLocale rather than the app's locale. Pin it, and restore it
    // so no other test file inherits it.
    late String? previousLocale;
    setUp(() {
      previousLocale = Intl.defaultLocale;
      Intl.defaultLocale = 'en';
    });
    tearDown(() => Intl.defaultLocale = previousLocale);

    final now = DateTime(2026, 10, 12);
    Trip trip(String id) => Trip(
      id: id,
      name: 'Trip $id',
      startDate: DateTime(2026, 11, 1),
      endDate: DateTime(2026, 11, 7),
      createdAt: now,
      updatedAt: now,
    );

    Future<(AppLocalizations, List<Trip>)> pump(
      WidgetTester tester, {
      Set<String>? packedTripIds,
      String? packedLabel,
      bool undatedA = false,
    }) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final picked = <Trip>[];
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            allTripsProvider.overrideWith(
              (ref) async => [
                undatedA
                    ? trip('a').copyWith(startDate: null, endDate: null)
                    : trip('a'),
                trip('b'),
              ],
            ),
          ],
          child: packedTripIds == null
              ? TripPickerSheet(
                  scrollController: scrollController,
                  selectedTrip: null,
                  onTripSelected: picked.add,
                  onCreateNewTrip: () {},
                )
              : TripPickerSheet(
                  scrollController: scrollController,
                  selectedTrip: null,
                  packedTripIds: packedTripIds,
                  packedLabel: packedLabel,
                  onTripSelected: picked.add,
                  onCreateNewTrip: () {},
                ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(TripPickerSheet)),
      );
      return (l10n, picked);
    }

    testWidgets('a packed trip says so and cannot be picked', (tester) async {
      final (l10n, picked) = await pump(tester, packedTripIds: {'a'});
      expect(find.text(l10n.trips_picker_alreadyPacked), findsOneWidget);
      final tile = find.ancestor(
        of: find.text('Trip a'),
        matching: find.byType(ListTile),
      );
      expect(tester.widget<ListTile>(tile).enabled, isFalse);
      expect(
        find.descendant(
          of: tile,
          matching: find.byIcon(Icons.luggage_outlined),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Trip a'));
      await tester.pumpAndSettle();
      expect(picked, isEmpty);
    });

    testWidgets('a trip marked in other words says those', (tester) async {
      final (l10n, picked) = await pump(
        tester,
        packedTripIds: {'a'},
        packedLabel: 'Already added',
      );
      expect(find.text('Already added'), findsOneWidget);
      expect(find.text(l10n.trips_picker_alreadyPacked), findsNothing);
      expect(find.byIcon(Icons.luggage_outlined), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('^Trip a, .*, Already added')),
        findsOneWidget,
      );
      await tester.tap(find.text('Trip a'));
      await tester.pumpAndSettle();
      expect(picked, isEmpty);
    });

    testWidgets('an unpacked trip beside it can still be picked', (
      tester,
    ) async {
      final (_, picked) = await pump(tester, packedTripIds: {'a'});
      await tester.tap(find.text('Trip b'));
      await tester.pumpAndSettle();
      expect(picked.map((t) => t.id), ['b']);
    });

    testWidgets('a packed trip reads as already packed', (tester) async {
      final handle = tester.ensureSemantics();
      // Disposed in finally: a leaked handle fails the test on its own and
      // buries a real mismatch.
      try {
        final (l10n, _) = await pump(tester, packedTripIds: {'a'});
        expect(
          // The tile's own text follows the label in the merged node.
          find.bySemanticsLabel(
            RegExp(
              '^${RegExp.escape(l10n.trips_picker_tileSemanticsPacked('Trip a', 'Nov 1, 2026', 'Nov 7, 2026'))}',
            ),
          ),
          findsOneWidget,
        );
      } finally {
        handle.dispose();
      }
    });

    testWidgets('a packed trip not dated yet still reads as already packed '
        '(issue #5287)', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        final (l10n, _) = await pump(
          tester,
          packedTripIds: {'a'},
          undatedA: true,
        );
        expect(
          find.bySemanticsLabel(
            RegExp(
              '^${RegExp.escape('Trip a, ${l10n.trips_list_datesNotSet}, ${l10n.trips_picker_alreadyPacked}')}',
            ),
          ),
          findsOneWidget,
        );
      } finally {
        handle.dispose();
      }
    });

    testWidgets('with no packed trips given, nothing is marked', (
      tester,
    ) async {
      final (l10n, picked) = await pump(tester);
      expect(find.text(l10n.trips_picker_alreadyPacked), findsNothing);
      expect(find.byIcon(Icons.luggage_outlined), findsNothing);
      await tester.tap(find.text('Trip a'));
      await tester.pumpAndSettle();
      expect(picked.map((t) => t.id), ['a']);
    });
  });

  group('the dive\'s trips first, and search (issue #5245)', () {
    late String? previousLocale;
    setUp(() {
      previousLocale = Intl.defaultLocale;
      Intl.defaultLocale = 'en';
    });
    tearDown(() => Intl.defaultLocale = previousLocale);

    final stamp = DateTime(2026);
    Trip trip(String id, String name, DateTime start, DateTime end) => Trip(
      id: id,
      name: name,
      startDate: start,
      endDate: end,
      createdAt: stamp,
      updatedAt: stamp,
    );

    // Newest first, as the repository reads them.
    final egypt = trip(
      'e',
      'Egypt',
      DateTime(2026, 9, 1),
      DateTime(2026, 9, 9),
    );
    final redSea = trip(
      'r',
      'Red Sea',
      DateTime(2026, 3, 7),
      DateTime(2026, 3, 14),
    );

    Future<(AppLocalizations, List<Trip>)> pump(
      WidgetTester tester,
      List<Trip> trips, {
      DateTime? diveDate,
    }) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final picked = <Trip>[];
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [allTripsProvider.overrideWith((ref) async => trips)],
          child: TripPickerSheet(
            scrollController: scrollController,
            selectedTrip: null,
            diveDate: diveDate,
            onTripSelected: picked.add,
            onCreateNewTrip: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(TripPickerSheet)),
      );
      return (l10n, picked);
    }

    testWidgets('a trip covering the dive\'s date comes first, headed', (
      tester,
    ) async {
      final (l10n, _) = await pump(tester, [
        egypt,
        redSea,
      ], diveDate: DateTime(2026, 3, 10));
      final covering = find.text(l10n.trips_picker_section_diveDate);
      final others = find.text(l10n.trips_picker_section_otherTrips);
      expect(covering, findsOneWidget);
      expect(others, findsOneWidget);
      double y(Finder f) => tester.getTopLeft(f).dy;
      expect(y(covering), lessThan(y(find.text('Red Sea'))));
      expect(y(find.text('Red Sea')), lessThan(y(others)));
      expect(y(others), lessThan(y(find.text('Egypt'))));
    });

    testWidgets('no trip on the dive\'s date: one plain list', (tester) async {
      final (l10n, _) = await pump(tester, [
        egypt,
        redSea,
      ], diveDate: DateTime(2025, 1, 1));
      expect(find.text(l10n.trips_picker_section_diveDate), findsNothing);
      expect(find.text(l10n.trips_picker_section_otherTrips), findsNothing);
      expect(
        tester.getTopLeft(find.text('Egypt')).dy,
        lessThan(tester.getTopLeft(find.text('Red Sea')).dy),
      );
    });

    testWidgets('a few trips need no search', (tester) async {
      await pump(tester, [egypt, redSea]);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('hundreds of trips: search finds one far down', (tester) async {
      final many = [
        for (var i = 0; i < 300; i++)
          trip(
            'x$i',
            'Weekend $i',
            DateTime(2020, 1, 1).add(Duration(days: i * 3)),
            DateTime(2020, 1, 2).add(Duration(days: i * 3)),
          ),
        redSea,
      ];
      final (_, picked) = await pump(tester, many);
      expect(find.text('Red Sea'), findsNothing);
      await tester.enterText(find.byType(TextField), 'red');
      await tester.pumpAndSettle();
      expect(find.text('Weekend 0'), findsNothing);
      await tester.tap(find.text('Red Sea'));
      await tester.pumpAndSettle();
      expect(picked.map((t) => t.id), ['r']);
    });

    testWidgets('a search with no match says so', (tester) async {
      final many = [
        for (var i = 0; i < 20; i++)
          trip(
            'x$i',
            'Weekend $i',
            DateTime(2020, 1, i + 1),
            DateTime(2020, 1, i + 1),
          ),
      ];
      final (l10n, _) = await pump(tester, many);
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text(l10n.trips_picker_noSearchMatches), findsOneWidget);
    });
  });

  group('selection and the older picker (issue #5245)', () {
    late String? previousLocale;
    setUp(() {
      previousLocale = Intl.defaultLocale;
      Intl.defaultLocale = 'en';
    });
    tearDown(() => Intl.defaultLocale = previousLocale);

    final stamp = DateTime(2026);
    final redSea = Trip(
      id: 'r',
      name: 'Red Sea',
      startDate: DateTime(2026, 3, 7),
      endDate: DateTime(2026, 3, 14),
      createdAt: stamp,
      updatedAt: stamp,
    );
    final bonaire = Trip(
      id: 'b',
      name: 'Bonaire',
      startDate: DateTime(2025, 6, 1),
      endDate: DateTime(2025, 6, 10),
      createdAt: stamp,
      updatedAt: stamp,
    );

    testWidgets('a diver with no trips is offered a new one', (tester) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      var created = 0;
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [allTripsProvider.overrideWith((ref) async => <Trip>[])],
          child: TripPickerSheet(
            scrollController: scrollController,
            selectedTrip: null,
            diveDate: DateTime(2026, 3, 10),
            onTripSelected: (_) {},
            onCreateNewTrip: () => created++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(TripPickerSheet)),
      );

      expect(find.text(l10n.trips_picker_empty_title), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text(l10n.trips_picker_section_diveDate), findsNothing);
      await tester.tap(find.text(l10n.trips_picker_empty_createButton));
      expect(created, 1);
    });

    testWidgets('the picked trip is marked, and only it', (tester) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            allTripsProvider.overrideWith((ref) async => [redSea, bonaire]),
          ],
          child: TripPickerSheet(
            scrollController: scrollController,
            selectedTrip: redSea,
            onTripSelected: (_) {},
            onCreateNewTrip: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder tileOf(String name) =>
          find.ancestor(of: find.text(name), matching: find.byType(ListTile));
      expect(
        find.descendant(
          of: tileOf('Red Sea'),
          matching: find.byIcon(Icons.check_circle),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('TripPicker gives its sheet the dive\'s day', (tester) async {
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            allTripsProvider.overrideWith((ref) async => [bonaire, redSea]),
            tripForDateProvider.overrideWith((ref, day) async => null),
          ],
          child: TripPicker(
            diveDate: DateTime(2026, 3, 10),
            onTripSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ListTile));
      await tester.pumpAndSettle();

      final sheet = tester.widget<TripPickerSheet>(
        find.byType(TripPickerSheet),
      );
      expect(sheet.diveDate, DateTime(2026, 3, 10));
      // A dive is never put on a trip not dated yet (issue #5287).
      expect(sheet.datedOnly, isTrue);
      expect(
        tester.getTopLeft(find.text('Red Sea')).dy,
        lessThan(tester.getTopLeft(find.text('Bonaire')).dy),
      );
    });
  });
}
