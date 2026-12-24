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
import 'package:submersion/features/dive_log/presentation/widgets/tank_figure.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';
import 'package:submersion/features/transmitters/presentation/providers/transmitter_providers.dart';

import '../../../../helpers/test_app.dart';
import 'dive_card_scope.dart';

/// Every row of the Cylinders card starts its details at the same x, however
/// big its cylinder and however wide its labels (issue #5805).
const _settings = AppSettings();

DiveTank _tank(
  String id,
  String name, {
  required double volume,
  required double start,
  required double end,
  TankRole role = TankRole.bailout,
}) => DiveTank(
  id: id,
  name: name,
  volume: volume,
  startPressure: start,
  endPressure: end,
  gasMix: const GasMix(o2: 21),
  role: role,
);

/// The CCR dive of the report: AL80 bailouts, one breathed and the rest
/// carried, beside the two 3 L loop cylinders.
final _ccrTanks = [
  _tank('b1', 'Bailout A', volume: 11.1, start: 210, end: 130),
  _tank('b2', 'Bailout B', volume: 11.1, start: 200, end: 200),
  _tank(
    'd',
    'Diluent',
    volume: 3,
    start: 200,
    end: 160,
    role: TankRole.diluent,
  ),
  _tank(
    'o',
    'Oxygen',
    volume: 3,
    start: 190,
    end: 120,
    role: TankRole.oxygenSupply,
  ),
];

Future<void> _pump(
  WidgetTester tester,
  List<DiveTank> tanks, {
  required double width,
  Locale locale = const Locale('en'),
  double textScale = 1,
  List<DiveProfilePoint> profile = const [],
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    testApp(
      locale: locale,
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
        transmittersProvider.overrideWith((ref) async => const <Transmitter>[]),
      ],
      child: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: SingleChildScrollView(
            child: onDivePage(
              CylindersCard(
                dive: Dive(
                  id: 'dive-1',
                  diveNumber: 1,
                  dateTime: DateTime(2026, 6, 1, 10),
                  maxDepth: 40,
                  bottomTime: const Duration(minutes: 60),
                  diveMode: DiveMode.ccr,
                  tanks: tanks,
                  profile: profile,
                ),
                units: const UnitFormatter(_settings),
                settings: _settings,
                display: GasConsumptionDisplay.sac,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Where each row's title starts, in the order of [names].
List<double> _titleStarts(WidgetTester tester, List<String> names) => [
  for (final name in names) tester.getTopLeft(find.text(name)).dx,
];

/// Each figure's width, in row order.
List<double> _figureWidths(WidgetTester tester) => [
  for (final element in find.byType(TankFigure).evaluate()) element.size!.width,
];

void main() {
  const names = ['Bailout A', 'Bailout B', 'Diluent', 'Oxygen'];

  group('CylindersCard details column', () {
    testWidgets('lines up across cylinder sizes on a wide card', (
      tester,
    ) async {
      await _pump(tester, _ccrTanks, width: 900);

      expect(tester.takeException(), isNull);
      final starts = _titleStarts(tester, names);
      expect(starts.toSet(), hasLength(1), reason: '$starts');
    });

    testWidgets('lines up on a narrow card, where the details run below', (
      tester,
    ) async {
      // Narrow enough to stack the details, wide enough that the test font's
      // square glyphs leave every figure under its width cap.
      await _pump(tester, _ccrTanks, width: 500);

      expect(tester.takeException(), isNull);
      final starts = _titleStarts(tester, names);
      expect(starts.toSet(), hasLength(1), reason: '$starts');
    });

    testWidgets('lines up with long German labels', (tester) async {
      await _pump(tester, _ccrTanks, width: 900, locale: const Locale('de'));

      expect(tester.takeException(), isNull);
      final starts = _titleStarts(tester, names);
      expect(starts.toSet(), hasLength(1), reason: '$starts');
    });

    testWidgets('lines up at the width cap with a large text size', (
      tester,
    ) async {
      // On a narrow card at a large text size the widest figure is held to
      // its share of the row: every row is held to the same width.
      await _pump(
        tester,
        _ccrTanks,
        width: 360,
        locale: const Locale('de'),
        textScale: 2,
      );

      expect(tester.takeException(), isNull);
      final starts = _titleStarts(tester, names);
      expect(starts.toSet(), hasLength(1), reason: '$starts');
    });

    testWidgets('a smaller figure keeps its own size and leaves the room', (
      tester,
    ) async {
      await _pump(tester, _ccrTanks, width: 900);

      // The figures are drawn as before; only the column around them is
      // shared, so a 3 L cylinder is still narrower than an AL80.
      // In gas order: the diluent first, the bailouts after the oxygen.
      final widths = _figureWidths(tester);
      expect(widths[0], lessThan(widths[2]), reason: '$widths');
    });

    testWidgets('one cylinder takes only its own figure\'s width', (
      tester,
    ) async {
      await _pump(tester, [_ccrTanks.first], width: 900);

      expect(tester.takeException(), isNull);
      // The figure's column is exactly the figure: a lone row gains no room.
      final column = find
          .ancestor(of: find.byType(TankFigure), matching: find.byType(Align))
          .first;
      expect(
        tester.getSize(column).width,
        tester.getSize(find.byType(TankFigure)).width,
      );
    });

    testWidgets('counts a Hydrotank water label in the shared width', (
      tester,
    ) async {
      // An Avelo Hydrotank with its gas remaining shows its estimated water
      // under the figure (issue #4664); the pony's row lines up with it.
      await _pump(
        tester,
        [
          const DiveTank(
            id: 'hydro',
            volume: 10,
            startPressure: 200,
            endPressure: 185,
            gasMix: GasMix(o2: 21),
            role: TankRole.hydrotank,
          ),
          _tank('p', 'Pony', volume: 3, start: 200, end: 170),
        ],
        width: 900,
        profile: const [
          DiveProfilePoint(timestamp: 0, depth: 0, aveloGasRemaining: 100),
          DiveProfilePoint(timestamp: 600, depth: 10, aveloGasRemaining: 80),
        ],
      );

      expect(tester.takeException(), isNull);
      // In tabular digits, as its reserve and the shared width measure it,
      // so a label at the cursor is never wider than the reserve.
      final water = tester.widget<Text>(
        find.byKey(const Key('tank-water-label-hydro')),
      );
      expect(
        water.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      final starts = _titleStarts(tester, ['Hydrotank', 'Pony']);
      expect(starts.toSet(), hasLength(1), reason: '$starts');
    });
  });
}
