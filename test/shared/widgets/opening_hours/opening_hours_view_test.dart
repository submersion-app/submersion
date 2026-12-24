import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/opening_hours/opening_hours_view.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';

/// The status line and week a dive site and a dive center share (issues
/// #5073 and #4667).
void main() {
  // Saturday.
  final saturday = DateTime(2026, 11, 28, 11);

  Future<void> pump(
    WidgetTester tester,
    OpeningHours hours, {
    DateTime Function()? now,
    bool showsNow = true,
  }) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: await getBaseOverrides(
          settingsNotifier: MockSettingsNotifier(
            const AppSettings(timeFormat: TimeFormat.twentyFourHour),
          ),
        ),
        child: OpeningHoursView(
          hours: hours,
          showsNow: showsNow,
          now: now ?? () => saturday,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('open around the clock every day names no closing time', (
    tester,
  ) async {
    await pump(
      tester,
      OpeningHours(
        schedules: [
          OpeningSchedule(
            days: {for (var d = 1; d <= 7; d++) d: const DayHours.open24h()},
          ),
        ],
      ),
    );

    expect(find.text('Open now'), findsOneWidget);
    expect(find.text('Open 24 hours'), findsOneWidget);
  });

  testWidgets('out of season names the day it opens again', (tester) async {
    await pump(
      tester,
      OpeningHours(
        schedules: [
          OpeningSchedule(
            season: const YearlyDateRange(
              start: MonthDay(4, 1),
              end: MonthDay(10, 31),
            ),
            days: {
              for (var d = 1; d <= 7; d++)
                d: DayHours.ranges(const [TimeRange(600, 840)]),
            },
          ),
        ],
      ),
    );

    expect(find.text('Closed for the season, opens Apr 1'), findsOneWidget);
  });

  testWidgets('a week with every day closed names no next opening', (
    tester,
  ) async {
    await pump(
      tester,
      OpeningHours(
        schedules: [
          OpeningSchedule(
            days: {for (var d = 1; d <= 7; d++) d: const DayHours.closed()},
          ),
        ],
      ),
    );

    final status = tester.widget<Text>(
      find.byKey(const ValueKey('opening_hours_status')),
    );
    expect(status.data, 'Closed');
  });

  group('as time passes', () {
    final weekend = OpeningHours(
      schedules: [
        OpeningSchedule(
          days: {
            DateTime.saturday: DayHours.ranges(const [TimeRange(600, 840)]),
            DateTime.sunday: DayHours.ranges(const [TimeRange(660, 900)]),
          },
        ),
      ],
    );

    testWidgets('an open page turns to closed at closing time', (tester) async {
      var clock = DateTime(2026, 11, 28, 13, 59, 30);
      await pump(tester, weekend, now: () => clock);
      expect(find.text('Open now, closes 14:00'), findsOneWidget);

      clock = DateTime(2026, 11, 28, 14);
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('Closed, opens Sun 11:00'), findsOneWidget);
    });

    testWidgets('the day marked as today moves on at midnight', (tester) async {
      var clock = DateTime(2026, 11, 28, 23, 58);
      await pump(tester, weekend, now: () => clock);
      FontWeight? weight(String day) =>
          tester.widget<Text>(find.text(day)).style!.fontWeight;
      expect(weight('Sat'), FontWeight.bold);

      // More than one tick, so each has to set up the next.
      clock = DateTime(2026, 11, 28, 23, 59);
      await tester.pump(const Duration(minutes: 1));
      clock = DateTime(2026, 11, 29);
      await tester.pump(const Duration(minutes: 1));
      expect(weight('Sat'), isNot(FontWeight.bold));
      expect(weight('Sun'), FontWeight.bold);
      expect(find.text('Closed, opens 11:00'), findsOneWidget);
    });

    testWidgets('the status is read again when the app resumes', (
      tester,
    ) async {
      var clock = saturday;
      await pump(tester, weekend, now: () => clock);
      expect(find.text('Open now, closes 14:00'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      clock = DateTime(2026, 11, 28, 16);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text('Closed, opens Sun 11:00'), findsOneWidget);
    });
  });

  testWidgets('a place shut for good keeps its round the clock week, without '
      'saying it is open', (tester) async {
    await pump(tester, OpeningHours(alwaysOpen: true), showsNow: false);

    expect(find.text('Open 24/7'), findsNothing);
    expect(find.byKey(const ValueKey('opening_hours_status')), findsNothing);
    final week = tester.widget<Text>(find.text('Open 24 hours'));
    expect(week.style!.fontWeight, isNot(FontWeight.bold));
  });

  testWidgets('a place open around the clock says so', (tester) async {
    await pump(tester, OpeningHours(alwaysOpen: true));
    expect(find.text('Open 24/7'), findsOneWidget);
  });
}
