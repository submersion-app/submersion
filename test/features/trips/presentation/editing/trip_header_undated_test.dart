import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_frame.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../pages/trip_detail_page_unlock_harness.dart';

/// The header editor clears and sets a trip's dates (issue #5287): a trip
/// not dated yet shows one Dates row, and a trip with dives keeps its dates.
void main() {
  final l = AppLocalizationsEn();
  final header = l.settings_conflict_ref_trip;
  final undated = Trip(
    id: 't1',
    diverId: 'd1',
    name: 'Raja Ampat',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Future<void> openHeader(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l.recordEdit_editCardTooltip(header)));
    await tester.pumpAndSettle();
  }

  EditSession<Trip> sessionOf(WidgetTester tester) {
    final element = tester.element(find.byType(RecordCardFrame<Trip>).first);
    return RecordEditScope.maybeOf<Trip>(element)!.session!;
  }

  Future<void> tapClear(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('trip-edit-clear-dates')));
    await tester.tap(find.byKey(const Key('trip-edit-clear-dates')));
    await tester.pumpAndSettle();
  }

  testWidgets('Clear dates takes a trip back to no dates, and its return '
      'flight with them', (tester) async {
    await pumpTripPage(
      tester,
      trip: redSea.copyWith(returnFlightAt: DateTime.utc(2030, 6, 9, 14)),
    );
    await openHeader(tester);

    await tapClear(tester);

    final working = sessionOf(tester).working;
    expect(working.hasDates, isFalse);
    expect(working.returnFlightAt, isNull);
    expect(find.byKey(const Key('trip-edit-start')), findsNothing);
    expect(find.byKey(const Key('trip-edit-dates')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('trip-edit-dates')),
        matching: find.text(l.trips_edit_datesNotSet),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('trip-edit-return-flight')), findsNothing);
  });

  testWidgets('a trip with dives keeps its dates', (tester) async {
    await pumpTripPage(
      tester,
      dives: [Dive(id: 'dv', tripId: 't1', dateTime: DateTime.utc(2030, 6, 2))],
    );
    await openHeader(tester);

    await tapClear(tester);

    expect(sessionOf(tester).working.hasDates, isTrue);
    expect(find.text(l.trips_edit_clearDatesRefused), findsOneWidget);
  });

  testWidgets('a shared trip with only another diver\'s dives keeps its '
      'dates', (tester) async {
    await pumpTripPage(tester, otherDiversDiveIds: const ['dv-other']);
    await openHeader(tester);

    await tapClear(tester);

    expect(sessionOf(tester).working.hasDates, isTrue);
    expect(find.text(l.trips_edit_clearDatesRefused), findsOneWidget);
  });

  testWidgets('an undated trip gets a week from the start picked', (
    tester,
  ) async {
    await pumpTripPage(tester, trip: undated);
    await openHeader(tester);
    expect(find.byKey(const Key('trip-edit-clear-dates')), findsNothing);

    await tester.tap(find.byKey(const Key('trip-edit-dates')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.byIcon(Icons.edit_outlined),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.byType(TextField),
      ),
      '03/03/2031',
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final working = sessionOf(tester).working;
    expect(working.startDate, DateTime(2031, 3, 3));
    expect(working.endDate, DateTime(2031, 3, 10));
    expect(find.byKey(const Key('trip-edit-start')), findsOneWidget);
  });

  testWidgets('the page of an undated trip says its dates are not set', (
    tester,
  ) async {
    await pumpTripPage(tester, trip: undated);
    expect(find.text(l.trips_list_datesNotSet), findsWidgets);
  });
}
