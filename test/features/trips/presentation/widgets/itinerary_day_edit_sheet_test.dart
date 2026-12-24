import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/trips/domain/entities/itinerary_day.dart';
import 'package:submersion/features/trips/presentation/widgets/itinerary_day_edit_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';

/// The day sheet's Return Flight row (issue #5837).
void main() {
  final l = AppLocalizationsEn();
  const row = Key('itinerary-return-flight');
  final day = ItineraryDay(
    id: 'd8',
    tripId: 't',
    dayNumber: 3,
    date: DateTime(2026, 3, 8),
    dayType: DayType.travel,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  /// Opens the sheet on [day]; answers the flights it hands back.
  Future<List<DateTime?>> openSheet(
    WidgetTester tester, {
    DateTime? flight,
    bool offered = true,
  }) async {
    final held = <DateTime?>[];
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showItineraryDayEditSheet(
                  context: context,
                  day: day,
                  isLiveaboard: false,
                  hold: (_) {},
                  returnFlight: flight,
                  holdReturnFlight: offered ? held.add : null,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return held;
  }

  Future<void> tapSave(WidgetTester tester) async {
    final save = find.widgetWithText(FilledButton, l.common_action_save);
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
  }

  Future<void> pickOfferedTime(WidgetTester tester) async {
    await tester.tap(find.byKey(row));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  testWidgets('a day that does not carry the flight offers no row', (
    tester,
  ) async {
    await openSheet(tester, offered: false);
    expect(find.byKey(row), findsNothing);
  });

  testWidgets('a new flight takes the day, from noon', (tester) async {
    final held = await openSheet(tester);
    expect(find.text(l.trips_edit_returnFlightNotSet), findsOneWidget);
    await pickOfferedTime(tester);
    expect(find.text('12:00 PM'), findsOneWidget);
    await tapSave(tester);
    expect(held, [DateTime.utc(2026, 3, 8, 12)]);
  });

  testWidgets('a flight on the day reads as its time alone', (tester) async {
    await openSheet(tester, flight: DateTime.utc(2026, 3, 8, 14, 30));
    expect(find.text('2:30 PM'), findsOneWidget);
  });

  testWidgets('a flight on another date shows it, and keeps it when its time '
      'is picked', (tester) async {
    final flight = DateTime.utc(2026, 3, 9, 10);
    final held = await openSheet(tester, flight: flight);
    expect(find.textContaining('2026'), findsOneWidget);
    await tester.tap(find.byKey(row));
    await tester.pumpAndSettle();
    // The dial opens on AM; PM moves 10:00 to 22:00.
    await tester.tap(find.text('PM'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tapSave(tester);
    expect(held, [DateTime.utc(2026, 3, 9, 22)]);
  });

  testWidgets('saving with the flight untouched hands none back, so one that '
      'changed underneath stands', (tester) async {
    final held = await openSheet(
      tester,
      flight: DateTime.utc(2026, 3, 8, 14, 30),
    );
    await tapSave(tester);
    expect(held, isEmpty);
  });

  testWidgets('clearing the flight holds none', (tester) async {
    final held = await openSheet(
      tester,
      flight: DateTime.utc(2026, 3, 8, 14, 30),
    );
    await tester.tap(find.byTooltip(l.trips_edit_returnFlightClear));
    await tester.pumpAndSettle();
    expect(held, isEmpty);
    await tapSave(tester);
    expect(held, [null]);
  });

  testWidgets('a flight cleared and picked again keeps its date', (
    tester,
  ) async {
    final held = await openSheet(tester, flight: DateTime.utc(2026, 3, 9, 10));
    await tester.tap(find.byTooltip(l.trips_edit_returnFlightClear));
    await tester.pumpAndSettle();
    await pickOfferedTime(tester);
    await tapSave(tester);
    expect(held, [DateTime.utc(2026, 3, 9, 12)]);
  });

  testWidgets('dismissing the sheet drops the flight picked', (tester) async {
    final held = await openSheet(tester);
    await pickOfferedTime(tester);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byKey(row), findsNothing);
    expect(held, isEmpty);
  });

  testWidgets('dragging the handle down closes the sheet, however little room '
      'its fields have', (tester) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await openSheet(tester);
    final title = find.textContaining(l.trips_itinerary_editDay);
    await tester.drag(title, const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(find.byKey(row), findsNothing);
  });

  testWidgets('on a small phone with the keyboard up, Save is reachable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.reset);
    await openSheet(tester, flight: DateTime.utc(2026, 3, 8, 14, 30));
    expect(tester.takeException(), isNull);
    await tapSave(tester);
    expect(find.byKey(row), findsNothing);
  });
}
