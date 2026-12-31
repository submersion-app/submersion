import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_site_wish_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_slots.dart';
import 'package:submersion/features/trips/presentation/editing/trip_edit_fields.dart';
import 'package:submersion/features/trips/presentation/editing/trip_site_wishes_sitting.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_site_wish_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_dives_tab.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/dive_number_badge_expectations.dart';
import '../../../../helpers/mock_providers.dart';
import 'trip_itinerary_tab_harness.dart' show slots;

final _trip = Trip(
  id: 't1',
  name: 'Red Sea',
  startDate: DateTime(2026, 3, 7),
  endDate: DateTime(2026, 3, 14),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  testWidgets('dives list in entry-time order, as the story numbers them', (
    tester,
  ) async {
    // The morning dive was logged late in the day with its real entry time;
    // ordering by the log time would put it after the afternoon dive.
    final morning = Dive(
      id: 'm',
      diveNumber: 7,
      dateTime: DateTime(2026, 3, 8, 18),
      entryTime: DateTime(2026, 3, 8, 9),
    );
    final afternoon = Dive(
      id: 'a',
      diveNumber: 8,
      dateTime: DateTime(2026, 3, 8, 14),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          divesForTripProvider(
            't1',
          ).overrideWith((ref) async => [afternoon, morning]),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: TripDivesTab(trip: _trip)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final morningTop = tester.getTopLeft(find.text('#7')).dy;
    final afternoonTop = tester.getTopLeft(find.text('#8')).dy;
    expect(morningTop, lessThan(afternoonTop));
  });

  testWidgets('rows show measured runtimes, as the trip total adds them up', (
    tester,
  ) async {
    final timed = Dive(
      id: 't',
      dateTime: DateTime(2026, 3, 8, 9),
      runtime: const Duration(minutes: 52),
    );
    final logged = Dive(
      id: 'l',
      dateTime: DateTime(2026, 3, 8, 14),
      bottomTime: const Duration(minutes: 47),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          divesForTripProvider(
            't1',
          ).overrideWith((ref) async => [timed, logged]),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: TripDivesTab(trip: _trip)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('52'), findsOneWidget);
    expect(find.textContaining('47'), findsNothing);
  });

  // #4497: the badge was a fixed 40 point box, so a four digit dive number
  // wrapped onto two lines.
  testWidgets('dive numbers past 999 stay on one line in their badges', (
    tester,
  ) async {
    final dive = Dive(
      id: 'big',
      diveNumber: 12345,
      dateTime: DateTime(2026, 3, 8, 9),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          divesForTripProvider('t1').overrideWith((ref) async => [dive]),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: TripDivesTab(trip: _trip)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expectDiveNumberOnOneLineInBadge(tester, '#12345');
  });

  group('Log a dive in advance (issue #5245)', () {
    /// The tab on a router, recording what `/dives/new` was opened with.
    /// [session], when given, is the unlocked trip page's open sitting.
    Future<List<GoRouterState>> pump(
      WidgetTester tester,
      List<Dive> dives, {
      EditSession<Trip>? session,
    }) async {
      final opened = <GoRouterState>[];
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: session == null
                  ? TripDivesTab(trip: _trip)
                  : TripCardSlotsScope(
                      slots: slots(_trip, session),
                      child: TripDivesTab(trip: _trip),
                    ),
            ),
          ),
          GoRoute(
            path: '/dives/new',
            builder: (_, state) {
              opened.add(state);
              return const Scaffold(body: Text('new dive'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
            divesForTripProvider('t1').overrideWith((ref) async => dives),
            // The sitting's wish list reads the repository, not the
            // provider: an empty one keeps the test off the database.
            tripSiteWishRepositoryProvider.overrideWithValue(_NoSiteWishes()),
          ],
          child: MaterialApp.router(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return opened;
    }

    testWidgets('an empty trip offers to plan its first dive', (tester) async {
      await pump(tester, const []);
      expect(find.text('No dives in this trip yet'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('Log a dive in advance'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a trip with dives offers it above them', (tester) async {
      await pump(tester, [
        Dive(id: 'd', diveNumber: 3, dateTime: DateTime(2026, 3, 8, 9)),
      ]);
      final plan = find.ancestor(
        of: find.text('Log a dive in advance'),
        matching: find.byWidgetPredicate((w) => w is TextButton),
      );
      expect(plan, findsOneWidget);
      expect(
        tester.getTopLeft(plan).dy,
        lessThan(tester.getTopLeft(find.text('#3')).dy),
      );
    });

    testWidgets('opens a planned dive on the trip, dated today during it', (
      tester,
    ) async {
      await withClock(Clock.fixed(DateTime(2026, 3, 10, 15)), () async {
        final opened = await pump(tester, const []);
        await tester.tap(find.text('Log a dive in advance'));
        await tester.pumpAndSettle();

        expect(opened, hasLength(1));
        expect(opened.single.uri.queryParameters['tripId'], 't1');
        final prefill = opened.single.extra! as DivePrefill;
        expect(prefill.isPlanned, isTrue);
        expect(prefill.dateTime, DateTime(2026, 3, 10));
        expect(prefill.hasTimeOfDay, isFalse);
      });
    });

    testWidgets('dates it on the first day of a trip still ahead', (
      tester,
    ) async {
      await withClock(Clock.fixed(DateTime(2026, 2, 1)), () async {
        final opened = await pump(tester, const []);
        await tester.tap(find.text('Log a dive in advance'));
        await tester.pumpAndSettle();

        final prefill = opened.single.extra! as DivePrefill;
        expect(prefill.dateTime, DateTime(2026, 3, 7));
      });
    });

    testWidgets('dates it from the dates being edited, before Save', (
      tester,
    ) async {
      // The trip page is unlocked and its dates moved a month on; the
      // stored trip still starts on 7 March.
      final session = EditSession<Trip>(_trip)
        ..set(tripDatesField, (
          start: DateTime(2026, 4, 7),
          end: DateTime(2026, 4, 14),
        ));
      addTearDown(session.dispose);
      // Read as the page reads it when it unlocks.
      await tripSiteWishes(_NoSiteWishes()).load(session);
      await withClock(Clock.fixed(DateTime(2026, 2, 1)), () async {
        final opened = await pump(tester, const [], session: session);
        await tester.tap(find.text('Log a dive in advance'));
        await tester.pumpAndSettle();

        final prefill = opened.single.extra! as DivePrefill;
        expect(prefill.dateTime, DateTime(2026, 4, 7));
      });
    });
  });
}

/// A trip with no site wishes, for the tab's unlocked sitting.
class _NoSiteWishes implements TripSiteWishRepository {
  @override
  Future<List<TripSiteWish>> getByTripId(String tripId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
