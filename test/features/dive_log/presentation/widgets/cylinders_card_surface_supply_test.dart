import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/icons/submersion_icons.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/cylinder_sac.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_analysis_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/cylinders_card.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_colors.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_figure.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_fill_levels.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';
import 'package:submersion/features/transmitters/presentation/providers/transmitter_providers.dart';

import '../../../../helpers/test_app.dart';
import 'dive_card_scope.dart';

/// The Tanks card lists a surface supply hose (issue #5753) with its role,
/// gas, MOD and MND, no cylinder figure, and a note saying why it has no
/// gas used figure.
const _settings = AppSettings();

const _hose = DiveTank(
  id: 'hose',
  gasMix: GasMix(o2: 21),
  role: TankRole.surfaceSupply,
);
const _bailout = DiveTank(
  id: 'bail',
  volume: 5.7,
  startPressure: 200,
  endPressure: 195,
  gasMix: GasMix(o2: 21),
  role: TankRole.bailout,
);

Widget _card(
  List<DiveTank> tanks, {
  List<CylinderSac> rows = const <CylinderSac>[],
}) => testApp(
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
          dateTime: DateTime(2026, 12, 19, 9),
          maxDepth: 12,
          bottomTime: const Duration(minutes: 50),
          tanks: tanks,
        ),
        units: const UnitFormatter(_settings),
        settings: _settings,
        display: GasConsumptionDisplay.sac,
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'a hose row has no cylinder figure, shows MOD, MND and the note',
    (tester) async {
      // A stale consumption row for the hose, as the provider can retain from
      // before the row became one.
      await tester.pumpWidget(
        _card(
          const [_hose, _bailout],
          rows: const [
            CylinderSac(
              tankId: 'hose',
              gasMix: GasMix(o2: 21),
              role: TankRole.backGas,
              tankVolume: 12,
              sacRate: 0.3,
              startPressure: 200,
              endPressure: 150,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Only the bailout is drawn as a cylinder.
      expect(find.byType(TankFigure), findsOneWidget);
      // The hose's glyph twice: by its title, and in the figure column.
      expect(find.byIcon(SubmersionIcons.tankSurfaceSupply), findsNWidgets(2));
      expect(find.text('Surface Supply'), findsOneWidget);
      expect(
        find.byKey(const Key('tank-surface-supply-note-hose')),
        findsOneWidget,
      );
      expect(
        find.text('Fed from the surface, so it has no gas used figure.'),
        findsOneWidget,
      );
      // Both rows have a MOD and an MND; the third MOD is the card's note of
      // the ppO2 it is taken at.
      expect(find.textContaining('MOD '), findsNWidgets(3));
      expect(find.textContaining('MND '), findsNWidgets(2));
      expect(find.textContaining('Gas used'), findsNothing);
      expect(find.textContaining('SAC'), findsNothing);
    },
  );

  testWidgets('a hose row draws the hose glyph as its figure, in its gas '
      'colour', (tester) async {
    const nitroxHose = DiveTank(
      id: 'hose',
      gasMix: GasMix(o2: 32),
      role: TankRole.surfaceSupply,
    );
    await tester.pumpWidget(_card(const [nitroxHose, _bailout]));
    await tester.pumpAndSettle();

    final glyph = tester.widget<Icon>(
      find.byKey(const Key('tank-hose-figure-hose')),
    );
    expect(glyph.icon, SubmersionIcons.tankSurfaceSupply);
    expect(glyph.size, tankFigureMinHeight);
    expect(glyph.color, GasColors.forGasMix(const GasMix(o2: 32)));
    // A figure, not a cylinder: still no tank drawn for the hose.
    expect(find.byType(TankFigure), findsOneWidget);
  });

  testWidgets('a cylinder has no hose note', (tester) async {
    await tester.pumpWidget(_card(const [_bailout]));
    await tester.pumpAndSettle();

    expect(find.textContaining('Fed from the surface'), findsNothing);
  });
}
