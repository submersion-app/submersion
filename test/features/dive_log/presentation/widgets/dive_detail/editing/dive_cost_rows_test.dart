import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_cost_rows.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_details_fields.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/presentation/providers/side_trip_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cost_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../../../helpers/fill_cards.dart';
import '../../../../../../helpers/mock_providers.dart';

final _center = DiveCenter(
  id: 'c1',
  name: 'Blue Ocean',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

DiveCenterPrice _single(double amount) => DiveCenterPrice(
  id: 'p$amount',
  diveCenterId: 'c1',
  kind: PriceKind.singleDive,
  unit: PriceUnit.perDive,
  amount: amount,
  currency: 'EUR',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

void main() {
  final l = AppLocalizationsEn();

  Future<EditSession<Dive>> pump(
    WidgetTester tester, {
    Dive? dive,
    List<TripCost> tripLines = const [],
    bool tripLinesPending = false,
    List<TripCost> sideTripLines = const [],
    String? sideTripParent = 't1',
    List<dynamic> extra = const [],
  }) async {
    final shown =
        dive ??
        createTestDiveWithBottomTime().copyWith(
          diveCenter: _center,
          tripId: 't1',
        );
    final session = EditSession<Dive>(shown);
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          ...overrides,
          diveCenterPricesProvider(
            'c1',
          ).overrideWith((ref) async => [_single(50), _single(45)]),
          tripCostsProvider('t1').overrideWith(
            (ref) => tripLinesPending
                ? Completer<List<TripCost>>().future
                : Future.value(tripLines),
          ),
          tripCostsProvider('s1').overrideWith((ref) async => sideTripLines),
          parentTripIdProvider('t1').overrideWith((ref) async => null),
          for (final side in ['s1', 's2'])
            parentTripIdProvider(
              side,
            ).overrideWith((ref) async => sideTripParent),
          ...extra,
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ListenableBuilder(
              listenable: session,
              builder: (_, _) => DiveCostRows(session: session),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return session;
  }

  testWidgets('offers the centre single-dive price and stores it on tap', (
    tester,
  ) async {
    final session = await pump(tester);
    expect(session.valueOf(diveCostField), isNull);
    final offer = find.byTooltip(l.diveLog_edit_costFromPriceList);
    expect(offer, findsOneWidget);
    await tester.tap(offer);
    await tester.pumpAndSettle();
    expect(session.valueOf(diveCostField), 45);
    expect(session.valueOf(diveCostCurrencyField), 'EUR');
  });

  testWidgets('no offer when the trip paid a package from the centre', (
    tester,
  ) async {
    await pump(
      tester,
      tripLines: [
        TripCost(
          id: 'k',
          tripId: 't1',
          diverId: 'd1',
          diveCenterId: 'c1',
          kind: PriceKind.divePackage,
          unitAmount: 400,
          status: TripCostStatus.paid,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      ],
    );
    expect(find.byTooltip(l.diveLog_edit_costFromPriceList), findsNothing);
  });

  testWidgets('no offer on a side trip when its parent paid a package', (
    tester,
  ) async {
    final sideTrip = Trip(
      id: 's1',
      name: 'Day trip',
      startDate: DateTime(2026, 11, 4),
      endDate: DateTime(2026, 11, 4),
      parentTripId: 't1',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    await pump(
      tester,
      dive: createTestDiveWithBottomTime().copyWith(
        diveCenter: _center,
        tripId: 's1',
        trip: sideTrip,
      ),
      tripLines: [
        TripCost(
          id: 'k',
          tripId: 't1',
          diverId: 'd1',
          diveCenterId: 'c1',
          kind: PriceKind.divePackage,
          unitAmount: 400,
          status: TripCostStatus.paid,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      ],
    );
    expect(find.byTooltip(l.diveLog_edit_costFromPriceList), findsNothing);
  });

  testWidgets('no offer once the dive has a cost', (tester) async {
    await pump(
      tester,
      dive: createTestDiveWithBottomTime().copyWith(
        diveCenter: _center,
        cost: 30,
        costCurrency: 'EUR',
      ),
    );
    expect(find.byTooltip(l.diveLog_edit_costFromPriceList), findsNothing);
  });

  testWidgets('no offer while the trip lines are still being read', (
    tester,
  ) async {
    await pump(tester, tripLinesPending: true);
    expect(find.byTooltip(l.diveLog_edit_costFromPriceList), findsNothing);
  });

  group('a dive on a cost line (issue #5959)', () {
    TripCost boats(TripCostStatus status, List<String> dives) => TripCost(
      id: 'k',
      tripId: 't1',
      diverId: 'd1',
      diveCenterId: 'c1',
      kind: PriceKind.divePackage,
      description: '2-Tank Boat Dive',
      quantity: 4,
      unitAmount: 121.8,
      currency: 'EUR',
      status: status,
      divesEach: 2,
      diveIds: dives,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final dive = createTestDiveWithBottomTime().copyWith(
      diveCenter: _center,
      tripId: 't1',
    );
    final note = l.diveLog_edit_costSetByPackage(
      '2-Tank Boat Dive',
      formatMoney(60.9, 'EUR'),
    );

    testWidgets('says a paid line sets its cost, and offers no price', (
      tester,
    ) async {
      await pump(
        tester,
        dive: dive,
        tripLines: [
          boats(TripCostStatus.paid, [dive.id]),
        ],
      );
      expect(find.text(note), findsOneWidget);
      expect(find.byKey(const ValueKey('dive-cost')), findsOneWidget);
      expect(find.byTooltip(l.diveLog_edit_costFromPriceList), findsNothing);
    });

    testWidgets('says nothing while the line is only planned', (tester) async {
      await pump(
        tester,
        dive: dive,
        tripLines: [
          boats(TripCostStatus.planned, [dive.id]),
        ],
      );
      expect(find.text(note), findsNothing);
    });

    // After a sync merge the stored larger trip may itself be a side trip.
    testWidgets("reads the dive's own trip when its larger trip does not "
        'hold', (tester) async {
      final onSide = dive.copyWith(
        tripId: 's1',
        trip: Trip(
          id: 's1',
          name: 'Day trip',
          startDate: DateTime(2026, 11, 4),
          endDate: DateTime(2026, 11, 4),
          parentTripId: 't1',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      await pump(
        tester,
        dive: onSide,
        sideTripParent: null,
        sideTripLines: [
          boats(TripCostStatus.paid, [dive.id]).copyWith(tripId: 's1'),
        ],
      );
      expect(find.text(note), findsOneWidget);
      expect(find.byTooltip(l.diveLog_edit_costFromPriceList), findsNothing);
    });

    group('of a side trip', () {
      final offer = find.byTooltip(l.diveLog_edit_costFromPriceList);

      for (final (where, trip, offered) in [
        ('beside its own', 's1', true),
        ('of the trip it is on', 't1', true),
        ('it is on', 's2', false),
      ]) {
        testWidgets('$where, with dives left, '
            '${offered ? 'leaves' : 'holds back'} the offer', (tester) async {
          await pump(
            tester,
            dive: dive.copyWith(tripId: trip),
            tripLines: [
              boats(TripCostStatus.paid, ['x']).copyWith(tripId: 's2'),
            ],
          );
          expect(offer, offered ? findsOneWidget : findsNothing);
        });
      }

      testWidgets('the dive has just left does not set its cost', (
        tester,
      ) async {
        await pump(
          tester,
          dive: dive.copyWith(tripId: 's1'),
          tripLines: [
            boats(TripCostStatus.paid, [dive.id]).copyWith(tripId: 's2'),
          ],
        );
        expect(find.text(note), findsNothing);
      });
    });

    testWidgets('a ninth dive is offered the single price', (tester) async {
      await pump(
        tester,
        dive: dive,
        tripLines: [
          boats(TripCostStatus.paid, [for (var i = 0; i < 8; i++) 'x$i']),
        ],
      );
      expect(find.byTooltip(l.diveLog_edit_costFromPriceList), findsOneWidget);
    });
  });

  testWidgets('the fills from cards stand under the cost (#6093)', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text(l.diveLog_detail_label_fillsFromCards), findsNothing);

    final card = fillCard(capacity: 10, price: 100);
    await pump(
      tester,
      dive: createTestDiveWithBottomTime().copyWith(
        tanks: const [DiveTank(id: 'a', fillCardId: 'c1', fillCardFills: 2)],
      ),
      extra: [
        fillCardProvider('c1').overrideWith(
          (ref) async =>
              (card: card, usage: FillCardUsage.of(card, usedOnDives: 2)),
        ),
      ],
    );
    expect(find.text(l.diveLog_detail_label_fillsFromCards), findsOneWidget);
    expect(find.text('2 fills · ${formatMoney(20, 'EUR')}'), findsOneWidget);
  });
}
