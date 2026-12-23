import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost_dive.dart';
import 'package:submersion/features/trips/presentation/widgets/costs/trip_cost_line_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import 'trip_cost_sheet_harness.dart';

/// How many dives a cost line covers, which used it, and the course it pays
/// for (issue #5959).
void main() {
  final l = AppLocalizationsEn();
  const each = ValueKey('cost-dives-each');
  const row = ValueKey('cost-dives-row');
  const course = ValueKey('cost-course');
  TripCostEdit? edit;

  Future<void> open(
    WidgetTester tester,
    TripCost? editing, {
    List<TripCostDive> dives = const [],
    List<TripCost> otherLines = const [],
    List<DiveCenterPrice> prices = const [],
    List<Course> courses = const [],
  }) {
    edit = null;
    return openCostSheet(
      tester,
      (context) async => edit = await showTripCostLineSheet(
        context,
        trip: costTrip,
        diverId: 'd1',
        editing: editing,
        currency: 'USD',
        dives: dives,
        otherLines: otherLines,
      ),
      prices: prices,
      courses: courses,
    );
  }

  Future<void> pickKind(WidgetTester tester, String from, String to) async {
    await tester.tap(find.text(from).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(to).last);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const ValueKey('cost-save')));
    await tester.tap(find.byKey(const ValueKey('cost-save')));
    await tester.pumpAndSettle();
  }

  testWidgets('only a dive package asks for the dives in each', (tester) async {
    await open(tester, costLine(divesEach: null));
    expect(find.byKey(each), findsOneWidget);
    expect(find.byKey(row), findsNothing);
    await pickKind(tester, 'Dive package', 'Boat fee');
    expect(find.byKey(each), findsNothing);
    await pickKind(tester, 'Boat fee', 'Single dive');
    expect(find.byKey(each), findsNothing);
    expect(find.byKey(row), findsOneWidget);
  });

  testWidgets('says how many dives in all and what one costs', (tester) async {
    await open(tester, costLine(divesEach: null));
    await tester.enterText(find.byKey(each), '2');
    await tester.pumpAndSettle();
    expect(find.text(r'8 dives in all, $60.90 a dive'), findsOneWidget);
    expect(find.text(r'0 of 8 used, 8 left ($487.20)'), findsOneWidget);
    await save(tester);
    expect(edit!.cost.divesEach, 2);
  });

  for (final typed in ['0', '1.5', 'abc']) {
    testWidgets('"$typed" is not a number of dives', (tester) async {
      await open(tester, costLine());
      await tester.enterText(find.byKey(each), typed);
      await save(tester);
      expect(find.text(l.trips_costs_divesEachInvalid), findsOneWidget);
      expect(edit, isNull);
    });
  }

  testWidgets('a line covers no more dives than a package may', (tester) async {
    await open(tester, costLine());
    await tester.enterText(find.byKey(each), '900');
    await save(tester);
    expect(
      find.text(l.diveCenters_prices_diveCountTooMany(1000)),
      findsOneWidget,
    );
    expect(edit, isNull);
  });

  testWidgets('a blank count saves as none', (tester) async {
    await open(tester, costLine());
    await tester.enterText(find.byKey(each), '');
    await save(tester);
    expect(edit!.cost.divesEach, isNull);
  });

  testWidgets("offers the price's count, and never fills it by itself", (
    tester,
  ) async {
    final ten = DiveCenterPrice(
      id: 'ten',
      diveCenterId: 'c1',
      kind: PriceKind.divePackage,
      diveCount: 10,
      unit: PriceUnit.each,
      amount: 400,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    await open(
      tester,
      costLine(divesEach: null, sourcePriceId: 'ten'),
      prices: [ten],
    );
    final offer = find.text(l.trips_costs_divesEachFromPrice(10));
    expect(offer, findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(each)).controller!.text, '');
    await tester.tap(offer);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(each)).controller!.text, '10');
    expect(offer, findsNothing);
  });

  testWidgets('a line that stops covering dives says so and releases them', (
    tester,
  ) async {
    await open(
      tester,
      costLine(dives: ['dv1', 'dv2']),
      dives: [costDive(1), costDive(2)],
    );
    expect(find.text(r'2 of 8 used, 6 left ($365.40)'), findsOneWidget);
    await pickKind(tester, 'Dive package', 'Boat fee');
    expect(find.text(l.trips_costs_divesReleased(2)), findsOneWidget);
    await save(tester);
    expect(edit!.cost.diveIds, isEmpty);
    expect(edit!.cost.divesEach, isNull);
  });

  testWidgets('a count lowered under the dives used says so', (tester) async {
    await open(
      tester,
      costLine(quantity: 2, dives: ['dv1', 'dv2', 'dv3']),
      dives: [for (var i = 1; i <= 3; i++) costDive(i)],
    );
    await tester.enterText(find.byKey(each), '1');
    await tester.pumpAndSettle();
    expect(find.text(l.trips_costs_divesOver(3, 2)), findsOneWidget);
    // What each dive's page shows: the 243.60 over all three.
    expect(
      find.text(l.trips_costs_divesInAll(2, formatMoney(81.2, 'USD'))),
      findsOneWidget,
    );
    await save(tester);
    expect(edit!.cost.diveIds, hasLength(3));
  });

  testWidgets('the dives chosen in the sheet go back with the line', (
    tester,
  ) async {
    await open(
      tester,
      costLine(divesEach: 1, quantity: 2),
      dives: [for (var i = 1; i <= 3; i++) costDive(i)],
    );
    await tester.tap(find.byKey(row));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cost-dives-confirm')));
    await tester.pumpAndSettle();
    expect(find.text(r'2 of 2 used, 0 left ($0.00)'), findsOneWidget);
    await save(tester);
    expect(edit!.cost.diveIds, ['dv1', 'dv2']);
  });

  group('a course line', () {
    final courses = [
      costCourse('aow', 'Advanced Open Water'),
      costCourse('rescue', 'Rescue'),
    ];
    TripCost line({String description = '', String? courseId}) => costLine(
      kind: PriceKind.course,
      description: description,
      quantity: 1,
      divesEach: null,
      courseId: courseId,
    );

    Future<void> pick(WidgetTester tester, String name) async {
      await tester.tap(find.byKey(course));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    testWidgets('names its course, filling a blank name', (tester) async {
      await open(tester, line(), courses: courses);
      await pick(tester, 'Advanced Open Water');
      await pick(tester, 'Rescue');
      await save(tester);
      expect(edit!.cost.courseId, 'rescue');
      expect(edit!.cost.description, 'Rescue');
    });

    testWidgets('a saved line named after its course takes the new name', (
      tester,
    ) async {
      await open(
        tester,
        line(description: 'Advanced Open Water', courseId: 'aow'),
        courses: courses,
      );
      await pick(tester, 'Rescue');
      await save(tester);
      expect(edit!.cost.courseId, 'rescue');
      expect(edit!.cost.description, 'Rescue');
    });

    testWidgets('a saved line keeps a name of its own', (tester) async {
      await open(
        tester,
        line(description: 'Balance', courseId: 'aow'),
        courses: courses,
      );
      await pick(tester, 'Rescue');
      await save(tester);
      expect(edit!.cost.description, 'Balance');
    });

    testWidgets('keeps the name the diver typed', (tester) async {
      await open(tester, line(description: 'Balance'), courses: courses);
      await pick(tester, 'Rescue');
      await save(tester);
      expect(edit!.cost.courseId, 'rescue');
      expect(edit!.cost.description, 'Balance');
    });

    testWidgets('drops the course when it becomes another kind', (
      tester,
    ) async {
      await open(tester, line(courseId: 'aow'), courses: courses);
      expect(find.text('Advanced Open Water'), findsOneWidget);
      await pickKind(tester, 'Course', 'Nitrox fill');
      expect(find.byKey(course), findsNothing);
      await save(tester);
      expect(edit!.cost.courseId, isNull);
    });
  });

  testWidgets('the dives in all follow the quantity and the price typed', (
    tester,
  ) async {
    await open(tester, costLine());
    await tester.enterText(find.byKey(const ValueKey('cost-quantity')), '3');
    await tester.pump();
    expect(find.text(l.trips_costs_divesInAll(6, r'$60.90')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('cost-amount')), '100');
    await tester.pump();
    expect(find.text(l.trips_costs_divesInAll(6, r'$50.00')), findsOneWidget);
  });

  testWidgets('a quantity of none or an unreadable amount keeps the sheet '
      'open', (tester) async {
    await open(tester, costLine());
    await tester.enterText(find.byKey(const ValueKey('cost-quantity')), '0');
    await tester.enterText(find.byKey(const ValueKey('cost-amount')), 'abc');
    await save(tester);
    expect(find.text(l.trips_costs_quantityInvalid), findsOneWidget);
    expect(find.text(l.diveCenters_prices_amountInvalid), findsOneWidget);
    expect(edit, isNull);
  });
}
