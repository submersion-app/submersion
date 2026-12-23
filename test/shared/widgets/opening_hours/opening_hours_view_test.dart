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
  Future<void> pump(WidgetTester tester, OpeningHours hours) async {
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
          // Saturday.
          now: () => DateTime(2026, 11, 28, 11),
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
}
