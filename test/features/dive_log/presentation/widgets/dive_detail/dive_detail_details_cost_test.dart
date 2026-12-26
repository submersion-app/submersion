import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_details_section.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/presentation/providers/side_trip_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cost_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../../helpers/fill_cards.dart';
import '../../../../../helpers/mock_providers.dart';
import '../../../../../helpers/test_app.dart';
import '../../../../../helpers/test_database.dart';

/// The Details card shows the share of a trip cost line as the dive's cost
/// (issue #5959).
void main() {
  final l = AppLocalizationsEn();
  final typed = formatMoney(45, 'EUR');
  final share = formatMoney(60.9, 'EUR');

  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  /// The dive on [tripId], a side trip of [parentTripId] if it has one, and
  /// the line it is stored on, on trip t1.
  Future<void> pump(
    WidgetTester tester,
    TripCostStatus? status, {
    String tripId = 't1',
    String? parentTripId,
  }) async {
    final dive = createTestDiveWithBottomTime().copyWith(
      tripId: tripId,
      cost: 45,
      costCurrency: 'EUR',
    );
    final line = status == null
        ? null
        : TripCost(
            id: 'k',
            tripId: 't1',
            diverId: 'd1',
            kind: PriceKind.divePackage,
            description: '2-Tank Boat Dive',
            quantity: 4,
            unitAmount: 121.8,
            currency: 'EUR',
            status: status,
            divesEach: 2,
            diveIds: [dive.id],
            createdAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          );
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testAppRouter(
        locale: const Locale('en'),
        router: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(
                body: SingleChildScrollView(
                  child: DiveDetailsSection(dive: dive),
                ),
              ),
            ),
            GoRoute(
              path: '/trips/:id',
              builder: (_, state) =>
                  Scaffold(body: Text('trip ${state.pathParameters['id']}')),
            ),
          ],
        ),
        overrides: [
          ...overrides,
          diveTripCostProvider(dive.id).overrideWith((ref) async => line),
          parentTripIdProvider(
            tripId,
          ).overrideWith((ref) async => parentTripId),
        ],
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a paid line gives the cost, its name and the way to it', (
    tester,
  ) async {
    await pump(tester, TripCostStatus.paid);
    expect(find.text(l.diveLog_detail_label_cost), findsOneWidget);
    expect(find.text(share), findsOneWidget);
    expect(find.text(typed), findsNothing);
    await tester.tap(find.text(l.diveLog_detail_costFrom('2-Tank Boat Dive')));
    await tester.pumpAndSettle();
    expect(find.text('trip t1'), findsOneWidget);
  });

  testWidgets('a planned line stands beside the typed cost', (tester) async {
    await pump(tester, TripCostStatus.planned);
    expect(find.text(l.diveLog_detail_label_cost), findsOneWidget);
    expect(find.text(typed), findsOneWidget);
    expect(find.text(l.diveLog_detail_label_plannedCost), findsOneWidget);
    expect(find.text(share), findsOneWidget);
  });

  testWidgets("a line on the larger trip gives a side trip's dive its "
      'cost', (tester) async {
    await pump(tester, TripCostStatus.paid, tripId: 'side', parentTripId: 't1');
    expect(find.text(share), findsOneWidget);
    expect(find.text(typed), findsNothing);
  });

  // The page holds the move; the link is as stored until Save.
  testWidgets('a dive just moved to another trip has its own cost again', (
    tester,
  ) async {
    await pump(tester, TripCostStatus.paid, tripId: 't2');
    expect(find.text(typed), findsOneWidget);
    expect(find.text(share), findsNothing);
  });

  testWidgets('no line leaves the typed cost', (tester) async {
    await pump(tester, null);
    expect(find.text(typed), findsOneWidget);
    expect(find.text(l.diveLog_detail_label_plannedCost), findsNothing);
  });

  group('fills from cards (#6093)', () {
    /// Trimix at 32 euros a fill, nitrox at 9 in [nitroxCurrency].
    Future<void> pumpFills(
      WidgetTester tester, {
      String nitroxCurrency = 'EUR',
      bool priced = true,
      bool linked = true,
      double? cost = 45,
    }) async {
      final trimix = fillCard(
        id: 'tx',
        capacity: 10,
        price: priced ? 320 : null,
      );
      final nitrox = fillCard(
        id: 'nx',
        capacity: 8,
        price: priced ? 72 : null,
        currency: nitroxCurrency,
      );
      final base = createTestDiveWithBottomTime();
      final dive = (cost == null ? base : base.copyWith(cost: cost)).copyWith(
        costCurrency: 'EUR',
        tanks: [
          if (linked) ...const [
            DiveTank(id: 'a', fillCardId: 'tx', fillCardFills: 2),
            DiveTank(id: 'b', fillCardId: 'nx', fillCardFills: 1),
          ],
          const DiveTank(id: 'c'),
        ],
      );
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            ...await getBaseOverrides(),
            for (final card in [trimix, nitrox])
              fillCardProvider(card.id).overrideWith(
                (ref) async =>
                    (card: card, usage: FillCardUsage.of(card, usedOnDives: 3)),
              ),
          ],
          child: SingleChildScrollView(child: DiveDetailsSection(dive: dive)),
        ),
      );
      await tester.pumpAndSettle();
    }

    final label = l.diveLog_detail_label_fillsFromCards;

    testWidgets('stand beside the dive\'s own cost', (tester) async {
      await pumpFills(tester);
      expect(find.text(typed), findsOneWidget);
      expect(find.text(label), findsOneWidget);
      expect(find.text('3 fills · ${formatMoney(73, 'EUR')}'), findsOneWidget);
    });

    testWidgets('keep two currencies apart', (tester) async {
      await pumpFills(tester, nitroxCurrency: 'GBP');
      expect(
        find.text(
          '3 fills · ${formatMoney(64, 'EUR')} · ${formatMoney(9, 'GBP')}',
        ),
        findsOneWidget,
      );
    });

    testWidgets('show without money, or without a cost of the dive', (
      tester,
    ) async {
      await pumpFills(tester, priced: false, cost: null);
      expect(find.text('3 fills'), findsOneWidget);
      expect(find.text(l.diveLog_detail_label_cost), findsNothing);
    });

    testWidgets('are absent when no cylinder has a card', (tester) async {
      await pumpFills(tester, linked: false);
      expect(find.text(label), findsNothing);
    });
  });
}
