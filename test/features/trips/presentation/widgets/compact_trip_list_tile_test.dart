import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/widgets/compact_trip_list_tile.dart';
import 'package:submersion/features/trips/presentation/widgets/upcoming_trip_stripe.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/record_chevron_expectations.dart';

TripWithStats _makeTrip({
  String name = 'Test Trip',
  int diveCount = 5,
  int totalRuntime = 0,
}) {
  final now = DateTime(2025, 6, 1);
  return TripWithStats(
    trip: Trip(
      id: 'trip-1',
      name: name,
      startDate: now,
      endDate: now.add(const Duration(days: 7)),
      tripType: TripType.shore,
      createdAt: now,
      updatedAt: now,
    ),
    diveCount: diveCount,
    totalRuntime: totalRuntime,
  );
}

// The tile watches settingsProvider for the diver's date format. The real
// notifier reaches for DiverSettingsRepository and a DatabaseService this
// harness never starts, and its constructor load is unlistened, so a failure
// would escape to the zone and fail whichever test is running at the time.
List<dynamic> _settingsOverrides() => [
  settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
];

void main() {
  group('CompactTripListTile', () {
    testWidgets('renders trip name and date range', (tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: _settingsOverrides(),
          child: CompactTripListTile(
            tripWithStats: _makeTrip(name: 'Palau Adventure'),
            onTap: () {},
          ),
        ),
      );

      expect(find.text('Palau Adventure'), findsOneWidget);
      // Date text should be visible somewhere in the row
      expect(find.byType(Text), findsWidgets);
    });

    testWidgets('renders dive count', (tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: _settingsOverrides(),
          child: CompactTripListTile(
            tripWithStats: _makeTrip(diveCount: 12),
            onTap: () {},
          ),
        ),
      );

      expect(find.textContaining('12'), findsWidgets);
    });

    testWidgets('renders bottom time when non-zero', (tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: _settingsOverrides(),
          child: CompactTripListTile(
            // 3600 seconds = 1h 0m
            tripWithStats: _makeTrip(totalRuntime: 3600),
            onTap: () {},
          ),
        ),
      );

      expect(find.byIcon(Icons.timer), findsOneWidget);
      expect(find.text('1h 0m'), findsOneWidget);
    });

    testWidgets('hides bottom time when zero', (tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: _settingsOverrides(),
          child: CompactTripListTile(
            tripWithStats: _makeTrip(totalRuntime: 0),
            onTap: () {},
          ),
        ),
      );

      expect(find.byIcon(Icons.timer), findsNothing);
    });

    testWidgets('shows selected color when isSelected is true', (tester) async {
      await tester.pumpWidget(
        testApp(
          overrides: _settingsOverrides(),
          child: CompactTripListTile(
            tripWithStats: _makeTrip(),
            isSelected: true,
            onTap: () {},
          ),
        ),
      );

      final card = tester.widget<Card>(find.byType(Card));
      expect(card.color, isNotNull);
    });

    testWidgets('calls onTap when tapped', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        testApp(
          overrides: _settingsOverrides(),
          child: CompactTripListTile(
            tripWithStats: _makeTrip(),
            onTap: () => tapped = true,
          ),
        ),
      );

      await tester.tap(find.byType(InkWell).first);
      expect(tapped, isTrue);
    });
  });

  testWidgets('chevron ends one card padding from the edge (#4639)', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        overrides: _settingsOverrides(),
        child: CompactTripListTile(tripWithStats: _makeTrip(), onTap: () {}),
      ),
    );

    expectChevronAtEndPadding(
      tester,
      bounds: recordCardBounds(tester),
      padding: kRecordCardCompactPadding,
    );
  });

  // Upcoming trips carry a stripe on the card's leading edge (#5384).
  group('upcoming stripe', () {
    Future<void> pump(
      WidgetTester tester, {
      bool? isUpcoming,
      bool isSelected = false,
    }) => tester.pumpWidget(
      testApp(
        overrides: _settingsOverrides(),
        child: isUpcoming == null
            ? CompactTripListTile(tripWithStats: _makeTrip(), onTap: () {})
            : CompactTripListTile(
                tripWithStats: _makeTrip(),
                isUpcoming: isUpcoming,
                isSelected: isSelected,
                onTap: () {},
              ),
      ),
    );

    testWidgets('an upcoming trip carries the stripe', (tester) async {
      await pump(tester, isUpcoming: true);
      expect(find.byKey(upcomingTripStripeKey), findsOneWidget);
    });

    testWidgets('a tile is not upcoming by default', (tester) async {
      // Global search reuses this tile and passes no flag.
      await pump(tester);
      expect(find.byKey(upcomingTripStripeKey), findsNothing);
    });

    testWidgets('a selected upcoming trip keeps both fill and stripe', (
      tester,
    ) async {
      await pump(tester, isUpcoming: true, isSelected: true);
      expect(find.byKey(upcomingTripStripeKey), findsOneWidget);
      final scheme = Theme.of(
        tester.element(find.byType(CompactTripListTile)),
      ).colorScheme;
      expect(
        tester.widget<Card>(find.byType(Card)).color,
        scheme.primaryContainer.withValues(alpha: 0.5),
      );
    });
    testWidgets('only an upcoming card clips; a past one keeps the theme '
        'default', (tester) async {
      await pump(tester, isUpcoming: true);
      expect(
        tester.widget<Card>(find.byType(Card)).clipBehavior,
        Clip.antiAlias,
      );
      await pump(tester);
      expect(tester.widget<Card>(find.byType(Card)).clipBehavior, isNull);
    });
  });
}
