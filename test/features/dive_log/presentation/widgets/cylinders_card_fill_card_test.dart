import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_analysis_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/cylinders_card.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/transmitters/presentation/providers/transmitter_providers.dart';

import '../../../../helpers/fill_cards.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import 'dive_card_scope.dart';

/// The fill card a cylinder was filled from, on the dive's page (issue
/// #6093).
void main() {
  const settings = AppSettings();

  Future<void> pump(WidgetTester tester, List<DiveTank> tanks) async {
    final dive = Dive(
      id: 'dive-1',
      dateTime: DateTime.utc(2026, 12, 14, 10),
      maxDepth: 52,
      tanks: tanks,
    );
    final card = fillCard(name: 'Trimix card');
    await tester.pumpWidget(
      testAppRouter(
        locale: const Locale('en'),
        router: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Scaffold(
                body: SingleChildScrollView(
                  child: onDivePage(
                    CylindersCard(
                      dive: dive,
                      units: const UnitFormatter(settings),
                      settings: settings,
                      display: GasConsumptionDisplay.sac,
                    ),
                  ),
                ),
              ),
            ),
            GoRoute(
              path: '/equipment/:id',
              builder: (_, state) =>
                  Scaffold(body: Text('gear ${state.pathParameters['id']}')),
            ),
          ],
        ),
        overrides: [
          ...await getBaseOverrides(),
          cylinderSacProvider.overrideWith((ref, id) async => []),
          tankPressuresProvider.overrideWith((ref, id) async => {}),
          diveDataSourcesProvider.overrideWith((ref, id) async => []),
          transmittersProvider.overrideWith((ref) async => []),
          gasSwitchesProvider.overrideWith((ref, id) async => []),
          fillCardProvider('c1').overrideWith(
            (ref) async =>
                (card: card, usage: FillCardUsage.of(card, usedOnDives: 3)),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a cylinder names its card and the fills, and opens it', (
    tester,
  ) async {
    await pump(tester, const [
      DiveTank(
        id: 'a',
        role: TankRole.twinSet,
        fillCardId: 'c1',
        fillCardFills: 2,
      ),
      DiveTank(id: 'b', order: 1, fillCardId: 'c1', fillCardFills: 1),
      DiveTank(id: 'c', order: 2),
    ]);
    expect(find.text('Fill card: Trimix card · 2 fills'), findsOneWidget);
    // One fill goes without saying.
    expect(find.text('Fill card: Trimix card'), findsOneWidget);
    expect(find.byKey(const Key('tank-fill-card-c')), findsNothing);

    await tester.tap(find.text('Fill card: Trimix card · 2 fills'));
    await tester.pumpAndSettle();
    expect(find.text('gear c1'), findsOneWidget);
  });

  testWidgets('a cylinder made a hose in the edit names no card', (
    tester,
  ) async {
    await pump(tester, const [
      DiveTank(
        id: 'a',
        role: TankRole.surfaceSupply,
        fillCardId: 'c1',
        fillCardFills: 1,
      ),
    ]);
    expect(find.textContaining('Trimix card'), findsNothing);
  });
}
