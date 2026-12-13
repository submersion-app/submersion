import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_list_item.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_country.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_country_flags.dart';
import 'package:submersion/shared/widgets/country_flag.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Every trip list density shows a trip's flags after its name, at most
/// three then "+N" (issue #4426).
void main() {
  final trip = TripWithStats(
    trip: Trip(
      id: 't1',
      name: 'Central America',
      startDate: DateTime(2026, 3, 1),
      endDate: DateTime(2026, 3, 14),
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    ),
    diveCount: 20,
  );

  Future<void> pumpTile(WidgetTester tester, Widget tile) async {
    await tester.pumpWidget(
      testApp(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          tripCountriesProvider.overrideWith(
            (ref) async => {
              't1': const [
                TripCountry(code: 'MX', name: 'Mexico'),
                TripCountry(code: 'BZ', name: 'Belize'),
                TripCountry(code: 'HN', name: 'Honduras'),
                TripCountry(code: 'GT', name: 'Guatemala'),
              ],
            },
          ),
        ],
        child: tile,
      ),
    );
    await tester.pumpAndSettle();
  }

  void expectThreeFlagsAndMore(WidgetTester tester) {
    final flags = tester.widget<TripCountryFlags>(
      find.byType(TripCountryFlags),
    );
    expect(flags.tripId, 't1');
    expect(flags.maxFlags, 3);
    expect(find.byType(CountryFlag), findsNWidgets(3));
    expect(find.text('+1'), findsOneWidget);
  }

  testWidgets('detailed tile', (tester) async {
    await pumpTile(tester, TripListItem(tripWithStats: trip, onTap: () {}));
    expectThreeFlagsAndMore(tester);
  });

  testWidgets('compact tile', (tester) async {
    await pumpTile(
      tester,
      TripListItem(
        mode: ListViewMode.compact,
        tripWithStats: trip,
        onTap: () {},
      ),
    );
    expectThreeFlagsAndMore(tester);
  });

  testWidgets('compact tile from a stored dense mode', (tester) async {
    await pumpTile(
      tester,
      TripListItem(
        mode: ListViewMode.compact,
        tripWithStats: trip,
        onTap: () {},
      ),
    );
    expectThreeFlagsAndMore(tester);
  });

  testWidgets('a trip without flags keeps a plain title', (tester) async {
    final bare = TripWithStats(
      trip: trip.trip.copyWith(id: 'no-countries', name: 'Home reef'),
    );
    await pumpTile(tester, TripListItem(tripWithStats: bare, onTap: () {}));

    expect(find.text('Home reef'), findsOneWidget);
    expect(find.byType(TripCountryFlags), findsNothing);
  });

  testWidgets('a long trip name still fits beside the flags', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final longTrip = TripWithStats(
      trip: trip.trip.copyWith(
        name: 'Kingston and the Thousand Islands with a very long name 2026',
      ),
    );
    await pumpTile(
      tester,
      TripListItem(
        mode: ListViewMode.compact,
        tripWithStats: longTrip,
        onTap: () {},
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(CountryFlag), findsNWidgets(3));
  });

  testWidgets('a name that fits keeps its flag on the same line', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const name = 'Santa Marta and Taganga 2026';
    final fitting = TripWithStats(trip: trip.trip.copyWith(name: name));
    await pumpTile(tester, TripListItem(tripWithStats: fitting, onTap: () {}));

    final title = tester.getRect(find.textContaining(name));
    final flags = tester.getRect(find.byType(TripCountryFlags));
    expect(flags.center.dy, lessThan(title.bottom));
  });
}
