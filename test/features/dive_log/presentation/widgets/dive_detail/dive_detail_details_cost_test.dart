import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_details_section.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cost_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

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

  Future<void> pump(WidgetTester tester, TripCostStatus? status) async {
    final dive = createTestDiveWithBottomTime().copyWith(
      tripId: 't1',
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

  testWidgets('no line leaves the typed cost', (tester) async {
    await pump(tester, null);
    expect(find.text(typed), findsOneWidget);
    expect(find.text(l.diveLog_detail_label_plannedCost), findsNothing);
  });
}
