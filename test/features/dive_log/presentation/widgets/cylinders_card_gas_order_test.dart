import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/cylinder_sac.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_analysis_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/cylinders_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';
import 'package:submersion/features/transmitters/presentation/providers/transmitter_providers.dart';

import '../../../../helpers/test_app.dart';
import 'dive_card_scope.dart';

/// The Cylinders card lists a dive's cylinders in gas order, whatever order
/// they are stored in (issue #5806).
void main() {
  DiveTank tank(String name, double o2, double he, int order, TankRole role) =>
      DiveTank(
        id: name,
        name: name,
        gasMix: GasMix(o2: o2, he: he),
        order: order,
        role: role,
      );

  Future<List<String>> shown(
    WidgetTester tester,
    List<DiveTank> tanks, {
    required DiveMode mode,
    required Size size,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          cylinderSacProvider.overrideWith(
            (ref, id) async => const <CylinderSac>[],
          ),
          tankPressuresProvider.overrideWith(
            (ref, id) async => const <String, List<TankPressurePoint>>{},
          ),
          diveDataSourcesProvider.overrideWith(
            (ref, id) async => const <DiveDataSource>[],
          ),
          transmittersProvider.overrideWith(
            (ref) async => const <Transmitter>[],
          ),
        ],
        child: SingleChildScrollView(
          child: onDivePage(
            CylindersCard(
              dive: Dive(
                id: 'dive-1',
                dateTime: DateTime.utc(2026, 12, 16, 9),
                diveMode: mode,
                tanks: tanks,
              ),
              units: const UnitFormatter(AppSettings()),
              settings: const AppSettings(),
              display: GasConsumptionDisplay.sac,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final byTop = {
      for (final t in tanks) t.id: tester.getTopLeft(find.text(t.name!)).dy,
    };
    return byTop.keys.toList()..sort((a, b) => byTop[a]!.compareTo(byTop[b]!));
  }

  for (final (label, size) in const [
    ('phone', Size(390, 2400)),
    ('desktop', Size(1200, 2400)),
  ]) {
    testWidgets('a CCR dive shows the diluent, the O2 supply, then the '
        'bailouts by O2, at $label width', (tester) async {
      expect(
        await shown(
          tester,
          [
            tank('Deco oxygen', 100, 0, 0, TankRole.bailout),
            tank('Deco 50', 50, 0, 1, TankRole.bailout),
            tank('Middle', 18, 42, 2, TankRole.bailout),
            tank('Deep', 9, 71, 3, TankRole.bailout),
            tank('Loop dil', 8, 75, 4, TankRole.diluent),
            tank('Loop oxygen', 100, 0, 5, TankRole.oxygenSupply),
          ],
          mode: DiveMode.ccr,
          size: size,
        ),
        ['Loop dil', 'Loop oxygen', 'Deep', 'Middle', 'Deco 50', 'Deco oxygen'],
      );
    });
  }

  testWidgets('an open circuit dive shows the bottom gas first', (
    tester,
  ) async {
    expect(
      await shown(
        tester,
        [
          tank('Rich', 100, 0, 0, TankRole.deco),
          tank('Lean', 50, 0, 1, TankRole.deco),
          tank('Doubles', 18, 45, 2, TankRole.backGas),
        ],
        mode: DiveMode.oc,
        size: const Size(800, 1600),
      ),
      ['Doubles', 'Lean', 'Rich'],
    );
  });
}
