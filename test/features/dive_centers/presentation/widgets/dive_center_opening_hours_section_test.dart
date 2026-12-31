import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_opening_hours_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Whether a dive center reads as open now (issue #4667).
void main() {
  const status = ValueKey('opening_hours_status');

  // Bonaire, UTC-4 all year.
  final center = DiveCenter(
    id: 'c1',
    name: 'Dive Friends',
    latitude: 12.15,
    longitude: -68.27,
    openingHours: OpeningHours(
      schedules: [
        OpeningSchedule(
          days: {
            DateTime.saturday: DayHours.ranges(const [TimeRange(600, 840)]),
          },
        ),
      ],
      note: 'Ring the bell',
    ),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Future<void> pump(
    WidgetTester tester,
    DiveCenter center, {
    double width = 390,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: await getBaseOverrides(
          settingsNotifier: MockSettingsNotifier(
            const AppSettings(timeFormat: TimeFormat.twentyFourHour),
          ),
        ),
        child: SingleChildScrollView(
          child: DiveCenterOpeningHoursSection(
            center: center,
            // Saturday 28 Nov 2026: 15:00 UTC is 11:00 on Bonaire.
            now: () => DateTime.utc(2026, 11, 28, 15),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('open now is read on the center\'s own clock', (tester) async {
    await pump(tester, center);
    expect(find.text('Open now, closes 14:00'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Sat')).style!.fontWeight,
      FontWeight.bold,
    );
  });

  testWidgets('a permanently closed center keeps its week but is never open', (
    tester,
  ) async {
    await pump(tester, center.copyWith(isPermanentlyClosed: true));
    expect(find.byKey(status), findsNothing);
    expect(find.text('10:00–14:00'), findsOneWidget);
    expect(find.text('Ring the bell'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Sat')).style!.fontWeight,
      isNot(FontWeight.bold),
    );
  });

  testWidgets('a day stays near its hours on a wide window', (tester) async {
    await pump(tester, center, width: 1600);
    final gap =
        tester.getTopRight(find.text('10:00–14:00')).dx -
        tester.getTopLeft(find.text('Sat')).dx;
    expect(gap, lessThanOrEqualTo(480));
  });

  testWidgets('a busy week fits a narrow phone at large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final day = DayHours.ranges(const [
      TimeRange(480, 720),
      TimeRange(780, 1020),
      TimeRange(1080, 1320),
    ]);
    await pump(
      tester,
      center.copyWith(
        openingHours: OpeningHours(
          schedules: [
            for (var i = 0; i < 6; i++)
              OpeningSchedule(
                name: 'Schedule with a rather long name $i',
                season: YearlyDateRange(
                  start: MonthDay(i * 2 + 1, 1),
                  end: MonthDay(i * 2 + 2, 28),
                ),
                days: {for (var d = 1; d <= 7; d += 2) d: day},
              ),
          ],
        ),
      ),
      width: 320,
    );
    expect(tester.takeException(), isNull);
  });
}
