import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/editing/trip_edit_fields.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import 'trip_itinerary_tab_harness.dart';

/// The trip's return flight on the itinerary (issue #5837): the line on the
/// day it falls on, and the row on the one day that carries it.
void main() {
  final l = AppLocalizationsEn();
  const sheetRow = Key('itinerary-return-flight');
  final rows = [
    for (final (i, d) in [8, 9, 10].indexed)
      row('d$d', DateTime(2026, 3, d), i + 3),
  ];
  Trip flying(DateTime? at) => resortTrip().copyWith(returnFlightAt: at);
  final line = find.textContaining('Flight departs');

  Future<void> openDay(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('a locked itinerary names the departure on its day', (
    tester,
  ) async {
    await pumpTab(
      tester,
      trip: flying(DateTime.utc(2026, 3, 10, 14, 30)),
      days: rows,
    );
    expect(find.text('Flight departs 2:30 PM'), findsOneWidget);
    // On the last card, not above it.
    expect(
      tester.getTopLeft(line).dy,
      greaterThan(tester.getTopLeft(find.text('Day 5')).dy),
    );
  });

  testWidgets('two rows on the date show it once', (tester) async {
    await pumpTab(
      tester,
      trip: flying(DateTime.utc(2026, 3, 10, 14, 30)),
      days: [...rows, row('d10-twin', DateTime(2026, 3, 10), 5)],
    );
    expect(line, findsOneWidget);
  });

  testWidgets('a flight off the itinerary shows on no card', (tester) async {
    await pumpTab(
      tester,
      trip: flying(DateTime.utc(2026, 3, 11, 9)),
      days: rows,
    );
    expect(line, findsNothing);
  });

  testWidgets('no flight, no line', (tester) async {
    await pumpTab(tester, trip: flying(null), days: rows);
    expect(line, findsNothing);
  });

  testWidgets('the last day sets the flight in the sitting', (tester) async {
    final sitting = await pumpTab(
      tester,
      trip: flying(null),
      days: rows,
      inSitting: true,
    );
    await openDay(tester, 'Day 5');
    await tester.tap(find.byKey(sheetRow));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l.common_action_save));
    await tester.pumpAndSettle();
    expect(
      sitting!.session.valueOf(tripReturnFlightField),
      DateTime.utc(2026, 3, 10, 12),
    );
  });

  testWidgets('a new flight leaves on the trip\'s last day when the itinerary '
      'stops short of it', (tester) async {
    final sitting = await pumpTab(
      tester,
      trip: flying(null),
      days: [row('d8', DateTime(2026, 3, 8), 3)],
      inSitting: true,
    );
    await openDay(tester, 'Day 3');
    await tester.tap(find.byKey(sheetRow));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    // Not this day, so the row names the date.
    expect(find.textContaining('2026'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, l.common_action_save));
    await tester.pumpAndSettle();
    expect(
      sitting!.session.valueOf(tripReturnFlightField),
      DateTime.utc(2026, 3, 10, 12),
    );
  });

  testWidgets('saving a day without touching the flight changes nothing', (
    tester,
  ) async {
    final sitting = await pumpTab(
      tester,
      trip: flying(DateTime.utc(2026, 3, 10, 14, 30)),
      days: rows,
      inSitting: true,
    );
    await openDay(tester, 'Day 5');
    await tester.tap(find.widgetWithText(FilledButton, l.common_action_save));
    await tester.pumpAndSettle();
    expect(sitting!.session.changedCardIds, isEmpty);
  });

  testWidgets('only the day that carries the flight offers it', (tester) async {
    await pumpTab(
      tester,
      trip: flying(DateTime.utc(2026, 3, 9, 14, 30)),
      days: rows,
      inSitting: true,
    );
    await openDay(tester, 'Day 5');
    expect(find.byKey(sheetRow), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await openDay(tester, 'Day 4');
    expect(find.byKey(sheetRow), findsOneWidget);
  });

  testWidgets('a day left after a shortened trip does not take the row from '
      'the last day', (tester) async {
    final kept = row('d11', DateTime(2026, 3, 11), 6).copyWith(notes: 'Kept');
    await pumpTab(
      tester,
      trip: flying(null),
      days: [...rows, kept],
      inSitting: true,
    );
    await openDay(tester, 'Day 5');
    expect(find.byKey(sheetRow), findsOneWidget);
  });

  testWidgets('the line fits a 360px phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpTab(
      tester,
      trip: flying(DateTime.utc(2026, 3, 10, 14, 30)),
      days: rows,
      viewSize: const Size(360, 1600),
    );
    expect(tester.takeException(), isNull);
    expect(line, findsOneWidget);
  });
}
