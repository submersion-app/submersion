import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/cylinder_sac.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_analysis_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/cylinders_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';
import 'package:submersion/features/transmitters/presentation/providers/transmitter_providers.dart';

import '../../../../helpers/test_app.dart';
import 'dive_card_scope.dart';

/// A sidemount pair breathed in turns over one shared time: each cylinder's
/// RMV is its share of the diver's, and the Cylinders card says so (issue
/// #5810).
const _settings = AppSettings();

DiveTank _side(String id, TankRole role, double end) => DiveTank(
  id: id,
  volume: 11.1,
  startPressure: 205,
  endPressure: end,
  gasMix: const GasMix(o2: 33),
  role: role,
);

CylinderSac _row(
  String id,
  TankRole role,
  double sac, {
  List<TankUsageWindow> windows = const [(start: 0, end: 5100)],
}) => CylinderSac(
  tankId: id,
  gasMix: const GasMix(o2: 33),
  role: role,
  tankVolume: 11.1,
  sacRate: sac,
  usageWindows: windows,
);

/// English, pinned so the asserted text never rests on the test
/// machine's locale.
Widget _card(List<DiveTank> tanks, List<CylinderSac> rows) => testApp(
  locale: const Locale('en'),
  overrides: [
    cylinderSacProvider.overrideWith((ref, id) async => rows),
    tankPressuresProvider.overrideWith(
      (ref, id) async => const <String, List<TankPressurePoint>>{},
    ),
    diveDataSourcesProvider.overrideWith(
      (ref, id) async => const <DiveDataSource>[],
    ),
    transmittersProvider.overrideWith((ref) async => const <Transmitter>[]),
  ],
  child: SingleChildScrollView(
    child: onDivePage(
      CylindersCard(
        dive: Dive(
          id: 'dive-1',
          diveNumber: 1,
          dateTime: DateTime(2026, 12, 14, 12, 49),
          maxDepth: 13.4,
          bottomTime: const Duration(minutes: 85),
          tanks: tanks,
        ),
        units: const UnitFormatter(_settings),
        settings: _settings,
        display: GasConsumptionDisplay.rmv,
      ),
    ),
  ),
);

void main() {
  final tanks = [
    _side('right', TankRole.sidemountRight, 74),
    _side('left', TankRole.sidemountLeft, 95),
  ];

  testWidgets('each side of a pair on one window reads as a share', (
    tester,
  ) async {
    // 0.73 and 0.6 bar/min of 11.1 L: 8.1 and 6.7 of 14.8 L/min.
    await tester.pumpWidget(
      _card(tanks, [
        _row('right', TankRole.sidemountRight, 0.73),
        _row('left', TankRole.sidemountLeft, 0.6),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text('RMV 8.1 of 14.8 L/min'), findsOneWidget);
    expect(find.text('RMV 6.7 of 14.8 L/min'), findsOneWidget);
  });

  testWidgets('cylinders breathed in turns that switches tell apart read '
      'their own rates', (tester) async {
    await tester.pumpWidget(
      _card(tanks, [
        _row(
          'right',
          TankRole.sidemountRight,
          0.73,
          windows: const [(start: 0, end: 2500)],
        ),
        _row(
          'left',
          TankRole.sidemountLeft,
          0.6,
          windows: const [(start: 2500, end: 5100)],
        ),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text('RMV 8.1 L/min'), findsOneWidget);
    expect(find.text('RMV 6.7 L/min'), findsOneWidget);
    expect(find.textContaining(' of '), findsNothing);
  });
}
