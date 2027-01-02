import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost_dive.dart';
import 'package:submersion/features/trips/domain/entities/trip_cylinder_event.dart';
import 'package:submersion/features/trips/presentation/editing/trip_costs_sitting.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cost_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/costs/trip_cost_estimate_sheet.dart';
import 'package:submersion/features/trips/presentation/widgets/costs/trip_cost_line_sheet.dart';
import 'package:submersion/features/trips/presentation/widgets/costs/trip_costs_tab.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../helpers/mock_providers.dart';

final _trip = Trip(
  id: 't1',
  name: 'Red Sea',
  startDate: DateTime(2026, 11, 2),
  endDate: DateTime(2026, 11, 7),
  divesPerDayTarget: 2,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

final _center = DiveCenter(
  id: 'c1',
  name: 'Blue Ocean',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

TripCost _line(
  String id,
  String description,
  double amount, {
  double quantity = 1,
  TripCostStatus status = TripCostStatus.paid,
  String currency = 'EUR',
  DateTime? paidOn,
}) => TripCost(
  id: id,
  tripId: 't1',
  diverId: 'd1',
  diveCenterId: 'c1',
  kind: PriceKind.custom,
  description: description,
  quantity: quantity,
  unitAmount: amount,
  currency: currency,
  status: status,
  paidOn:
      paidOn ??
      (status == TripCostStatus.paid ? DateTime.utc(2026, 11, 2) : null),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

DiveCenterPrice _price(
  String id,
  PriceKind kind,
  double amount, {
  int? dives,
  String? currency = 'EUR',
  String notes = '',
}) => DiveCenterPrice(
  id: id,
  diveCenterId: 'c1',
  kind: kind,
  diveCount: dives,
  unit: kind.defaultUnit,
  amount: amount,
  currency: currency,
  notes: notes,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

TripCostDive _dive(String id, int number, {double? cost}) => TripCostDive(
  id: id,
  number: number,
  dateTime: DateTime.utc(2026, 11, 3),
  tripId: 't1',
  cost: cost,
  currency: 'EUR',
);

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    List<TripCost> lines = const [],
    int loggedDives = 11,
    Size size = const Size(800, 1400),
    List<DiveCenterPrice>? prices,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          tripCostsProvider('t1').overrideWith((ref) async => lines),
          tripCostInputsProvider('t1').overrideWith(
            (ref) async => (
              fills: const <TripCylinderEvent>[],
              dives: [
                _dive('dv', 413, cost: 45),
                for (var i = 1; i < loggedDives; i++) _dive('free$i', i),
              ],
              sideTripNames: const <String, String>{},
              parentLines: const <TripCost>[],
              parentTripName: null,
            ),
          ),
          allDiveCentersProvider.overrideWith((ref) async => [_center]),
          diveCenterPricesProvider('c1').overrideWith(
            (ref) async =>
                prices ??
                [
                  _price('single', PriceKind.singleDive, 45),
                  _price('ten', PriceKind.divePackage, 400, dives: 10),
                  _price(
                    'rental',
                    PriceKind.gearRental,
                    25,
                    notes: 'Includes BCD and regulator',
                  ),
                ],
          ),
          divesForTripProvider('t1').overrideWith((ref) async => <Dive>[]),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lines, a dive cost and totals per currency show', (
    tester,
  ) async {
    await pump(
      tester,
      TripCostsTab(trip: _trip),
      lines: [
        _line('package', '10-dive package', 400),
        _line('rental', 'Gear rental', 25, quantity: 5),
        _line(
          'nitrox',
          'Nitrox',
          8,
          quantity: 10,
          status: TripCostStatus.planned,
        ),
        _line('park', 'Park fee', 150, quantity: 2, currency: 'EGP'),
      ],
    );
    expect(find.text('10-dive package'), findsOneWidget);
    expect(find.text('Dive 413 (own cost)'), findsOneWidget);
    expect(find.text('Paid €570.00'), findsOneWidget);
    expect(find.text('Planned €80.00'), findsOneWidget);
    expect(find.text('€51.82 a dive over 11 dives'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Paid .*300\.00$')), findsOneWidget);
    // Read only here: no editing scope, so the buttons do nothing.
    expect(find.text('Mark paid'), findsNothing);
  });

  testWidgets('rows show planned first, then newest paid', (tester) async {
    await pump(
      tester,
      TripCostsTab(trip: _trip),
      lines: [
        _line('deposit', 'Deposit', 300),
        _line('nitrox', 'Nitrox', 8, status: TripCostStatus.planned),
        _line('park', 'Park fee', 25, paidOn: DateTime.utc(2026, 11, 5)),
      ],
    );
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Nitrox'), lessThan(top('Park fee')));
    expect(top('Park fee'), lessThan(top('Deposit')));
  });

  testWidgets('an empty trip explains the tab', (tester) async {
    await pump(tester, TripCostsTab(trip: _trip), loggedDives: 0);
    // The one dive cost still shows; with no lines the totals still come.
    expect(find.text('Add line'), findsOneWidget);
    expect(find.text('Estimate from prices'), findsOneWidget);
  });

  testWidgets('fifty lines scroll at phone width', (tester) async {
    await pump(
      tester,
      TripCostsTab(trip: _trip),
      size: const Size(375, 700),
      lines: [
        for (var i = 0; i < 50; i++)
          _line('l$i', 'A long description of cost line number $i', 10.0 + i),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(
      find.text('A long description of cost line number 0'),
      findsOneWidget,
    );
  });

  test('mark paid sets the date and leaves paid lines alone', () {
    final day = DateTime.utc(2026, 12, 4);
    final lines = costsMarkedPaid(
      [_line('a', 'A', 1, status: TripCostStatus.planned), _line('b', 'B', 1)],
      'a',
      day,
    );
    expect(lines.first.status, TripCostStatus.paid);
    expect(lines.first.paidOn, day);
    expect(lines.last.paidOn, DateTime.utc(2026, 11, 2));
  });

  testWidgets('the estimate suggests the cheapest mix and adds planned lines', (
    tester,
  ) async {
    List<TripCost>? added;
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => added = await showTripCostEstimateSheet(
            context,
            trip: _trip,
            diverId: 'd1',
            loggedDives: 0,
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Includes BCD and regulator'), findsOneWidget);
    // Two a day over six days: 12 dives.
    expect(find.text('€490.00 for 12 dives'), findsOneWidget);
    expect(find.text('12 single dives: €540.00'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('estimate-extra-rental')));
    await tester.pumpAndSettle();
    // A day's rental starts at the trip's six days.
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('estimate-extra-qty-rental')),
          )
          .controller!
          .text,
      '6',
    );
    await tester.enterText(
      find.byKey(const ValueKey('estimate-extra-qty-rental')),
      '5',
    );
    await tester.tap(find.byKey(const ValueKey('estimate-add')));
    await tester.pumpAndSettle();
    expect(added!.map((l) => (l.sourcePriceId, l.quantity)), [
      ('ten', 1),
      ('single', 2),
      ('rental', 5),
    ]);
    expect(added!.last.notes, 'Includes BCD and regulator');
    expect(added!.every((l) => l.status == TripCostStatus.planned), isTrue);
  });

  testWidgets('a planned line made paid in the sheet is paid today', (
    tester,
  ) async {
    TripCostEdit? edit;
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => edit = await showTripCostLineSheet(
            context,
            trip: _trip,
            diverId: 'd1',
            editing: _line('n', 'Nitrox', 8, status: TripCostStatus.planned),
            currency: 'EUR',
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paid'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cost-save')));
    await tester.pumpAndSettle();
    final now = DateTime.now();
    expect(edit!.cost.status, TripCostStatus.paid);
    expect(edit!.cost.paidOn, DateTime.utc(now.year, now.month, now.day));
  });

  Future<void> openEstimate(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Widget estimateButton() => Builder(
    builder: (context) => TextButton(
      onPressed: () => showTripCostEstimateSheet(
        context,
        trip: _trip,
        diverId: 'd1',
        loggedDives: 0,
      ),
      child: const Text('open'),
    ),
  );

  testWidgets('the estimate fits a narrow phone', (tester) async {
    await pump(tester, estimateButton(), size: const Size(360, 900));
    await openEstimate(tester);
    expect(find.byKey(const ValueKey('estimate-add')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a price with no currency combines with the default one', (
    tester,
  ) async {
    await pump(
      tester,
      estimateButton(),
      prices: [
        // No currency: the diver's default, USD in the test settings.
        _price('single', PriceKind.singleDive, 45, currency: null),
        _price('ten', PriceKind.divePackage, 400, dives: 10, currency: 'USD'),
      ],
    );
    await openEstimate(tester);
    expect(find.text(r'$490.00 for 12 dives'), findsOneWidget);
    expect(find.byKey(const ValueKey('estimate-currency')), findsNothing);
  });

  testWidgets('a new dive count moves untouched per-fill quantities', (
    tester,
  ) async {
    await pump(
      tester,
      estimateButton(),
      prices: [
        _price('single', PriceKind.singleDive, 45),
        _price('nitrox', PriceKind.nitrox, 8),
      ],
    );
    await openEstimate(tester);
    TextField qty() => tester.widget<TextField>(
      find.byKey(const ValueKey('estimate-extra-qty-nitrox')),
    );
    expect(qty().controller!.text, '12');
    await tester.enterText(find.byKey(const ValueKey('estimate-dives')), '8');
    await tester.pumpAndSettle();
    expect(qty().controller!.text, '8');
  });

  testWidgets('a ticked extra with no quantity keeps the sheet open', (
    tester,
  ) async {
    List<TripCost>? added;
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => added = await showTripCostEstimateSheet(
            context,
            trip: _trip,
            diverId: 'd1',
            loggedDives: 0,
          ),
          child: const Text('open'),
        ),
      ),
    );
    await openEstimate(tester);
    await tester.tap(find.byKey(const ValueKey('estimate-extra-rental')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('estimate-extra-qty-rental')),
      '',
    );
    await tester.tap(find.byKey(const ValueKey('estimate-add')));
    await tester.pumpAndSettle();
    // Not dropped without a word: the field says what is wrong.
    expect(find.text('Enter a quantity above zero'), findsOneWidget);
    expect(find.byKey(const ValueKey('estimate-add')), findsOneWidget);
    expect(added, isNull);

    await tester.enterText(
      find.byKey(const ValueKey('estimate-extra-qty-rental')),
      '3',
    );
    await tester.tap(find.byKey(const ValueKey('estimate-add')));
    await tester.pumpAndSettle();
    expect(added!.last.quantity, 3);
  });

  testWidgets('a dive count past the limit says so and suggests nothing', (
    tester,
  ) async {
    await pump(tester, estimateButton());
    await openEstimate(tester);
    await tester.enterText(
      find.byKey(const ValueKey('estimate-dives')),
      '999999999',
    );
    await tester.pumpAndSettle();
    expect(find.text('Enter 10000 dives or fewer'), findsOneWidget);
    expect(find.textContaining('for 999999999 dives'), findsNothing);
  });
}
