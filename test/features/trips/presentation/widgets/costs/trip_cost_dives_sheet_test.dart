import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost_dive.dart';
import 'package:submersion/features/trips/presentation/widgets/costs/trip_cost_dives_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import 'trip_cost_sheet_harness.dart';

/// Choosing the dives that used a cost line (issue #5959).
void main() {
  final l = AppLocalizationsEn();
  List<String>? chosen;
  var closed = false;

  Future<void> open(
    WidgetTester tester,
    TripCost line,
    List<TripCostDive> dives, {
    List<TripCost> otherLines = const [],
    Size size = const Size(800, 1400),
  }) {
    chosen = null;
    closed = false;
    return openCostSheet(tester, (context) async {
      chosen = await showTripCostDivesSheet(
        context,
        line: line,
        lineTitle: line.description,
        dives: dives,
        otherLines: otherLines,
        titleOf: (l) => l.description,
      );
      closed = true;
    }, size: size);
  }

  CheckboxListTile tile(WidgetTester tester, int n) =>
      tester.widget(find.byKey(ValueKey('cost-dive-dv$n')));

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('cost-dives-confirm')));
    await tester.pumpAndSettle();
  }

  final two = costLine(quantity: 1);

  testWidgets('opens with the likely dives ticked the first time', (
    tester,
  ) async {
    await open(tester, two, [
      costDive(1, cost: 45),
      costDive(2),
      costDive(3, center: null),
      costDive(4),
      costDive(5),
    ]);
    expect(
      [for (var i = 1; i <= 5; i++) tile(tester, i).value],
      [false, true, false, true, false],
    );
    expect(find.text(l.trips_costs_chooseCount(2, 2)), findsOneWidget);
    expect(find.text(l.trips_costs_allUsed), findsOneWidget);
    expect(tile(tester, 5).onChanged, isNull);
    await confirm(tester);
    expect(chosen, ['dv2', 'dv4']);
  });

  for (final n in [2, 40]) {
    testWidgets('its buttons clear the system navigation bar with $n '
        'dives', (tester) async {
      const bar = FakeViewPadding(bottom: 48);
      tester.view
        ..padding = bar
        ..viewPadding = bar;
      await open(tester, two, [
        for (var i = 1; i <= n; i++) costDive(i),
      ], size: const Size(390, 844));
      final button = find.byKey(const ValueKey('cost-dives-confirm'));
      expect(tester.getRect(button).bottom, lessThanOrEqualTo(844 - 48));
    });
  }

  testWidgets('later opens with what is assigned, and offers the rest', (
    tester,
  ) async {
    await open(tester, costLine(quantity: 2, dives: ['dv2']), [
      for (var i = 1; i <= 3; i++) costDive(i),
    ]);
    expect(
      [for (var i = 1; i <= 3; i++) tile(tester, i).value],
      [false, true, false],
    );
    await tester.tap(find.byKey(const ValueKey('cost-dives-tick-center')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cost-dives-tick-center')), findsNothing);
    await confirm(tester);
    expect(chosen, ['dv1', 'dv2', 'dv3']);
  });

  testWidgets('closing it chooses nothing', (tester) async {
    await open(tester, two, [costDive(1)]);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(chosen, isNull);
  });

  testWidgets('unticking one at the limit frees the others', (tester) async {
    await open(tester, two, [for (var i = 1; i <= 3; i++) costDive(i)]);
    expect(tile(tester, 3).onChanged, isNull);
    await tester.tap(find.byKey(const ValueKey('cost-dive-dv1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cost-dive-dv3')));
    await tester.pumpAndSettle();
    await confirm(tester);
    expect(chosen, ['dv2', 'dv3']);
  });

  testWidgets('one dive too many opens with its ticks and can be kept', (
    tester,
  ) async {
    await open(tester, costLine(quantity: 1, dives: ['dv1', 'dv2', 'dv3']), [
      for (var i = 1; i <= 4; i++) costDive(i),
    ]);
    expect(find.text(l.trips_costs_tooMany(1)), findsOneWidget);
    expect(tile(tester, 4).onChanged, isNull);
    await confirm(tester);
    expect(chosen, ['dv1', 'dv2', 'dv3']);
  });

  testWidgets('a dive no longer on the trip does not fill the count', (
    tester,
  ) async {
    await open(tester, costLine(quantity: 1, dives: ['gone', 'dv2']), [
      costDive(2),
      costDive(3),
    ]);
    expect(find.text(l.trips_costs_chooseCount(1, 2)), findsOneWidget);
    expect(find.text(l.trips_costs_allUsed), findsNothing);
    expect(tile(tester, 3).value, isFalse);
    await tester.tap(find.byKey(const ValueKey('cost-dive-dv3')));
    await tester.pumpAndSettle();
    await confirm(tester);
    expect(chosen, ['dv2', 'dv3']);
  });

  testWidgets('a dive says what else already pays for it', (tester) async {
    final other = costLine(
      id: 'other',
      description: 'House reef pass',
      dives: ['dv2'],
    );
    final dives = [costDive(1, cost: 45), costDive(2)];
    await open(tester, two, dives, otherLines: [other]);
    expect(
      find.textContaining(l.trips_costs_ownCostSetAside(r'$45.00')),
      findsOneWidget,
    );
    expect(
      find.textContaining(l.trips_costs_onOtherLine('House reef pass')),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // On a planned line the typed cost still counts.
    await open(
      tester,
      costLine(quantity: 1, status: TripCostStatus.planned),
      dives,
    );
    expect(
      find.textContaining(l.trips_costs_ownCostUntilPaid(r'$45.00')),
      findsOneWidget,
    );
  });

  testWidgets('sixty dives scroll and stay confirmable', (tester) async {
    await open(tester, two, [
      for (var i = 1; i <= 60; i++) costDive(i),
    ], size: const Size(360, 700));
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('cost-dive-dv60')),
      400,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Dive 60 · Site 60'), findsOneWidget);
    await confirm(tester);
    expect(chosen, ['dv1', 'dv2']);
  });

  testWidgets('a trip with no dives says so', (tester) async {
    await open(tester, two, const []);
    expect(find.text(l.trips_costs_noLoggedDives), findsOneWidget);
  });

  testWidgets('a long site name fits a narrow phone', (tester) async {
    await open(tester, two, [
      costDive(1, cost: 45, site: 'The Very Long Reef Name ' * 3),
    ], size: const Size(360, 700));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a dive with no number and no site goes by its date', (
    tester,
  ) async {
    await open(tester, two, [
      TripCostDive(
        id: 'old',
        number: null,
        dateTime: DateTime.utc(2026, 11, 3, 9, 15),
        tripId: 't1',
      ),
    ]);
    final row = find.byKey(const ValueKey('cost-dive-old'));
    final title = tester.widget<CheckboxListTile>(row).title! as Text;
    expect(title.data, contains('2026'));
    await tester.tap(row);
    await tester.pumpAndSettle();
    await confirm(tester);
    expect(chosen, ['old']);
  });
}
