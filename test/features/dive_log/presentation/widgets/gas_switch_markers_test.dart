import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_colors.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_switch_dot_painter.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_line_builders.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

// Issue #5500: on an all-Air sidemount dive the switch markers were orange
// dots beside orange pressure lines, under a green legend dot, and the
// cylinder the dive began on had no marker at all.

const _units = UnitFormatter(AppSettings());
const _backdrop = Color(0xFF101418);

const _right = DiveTank(id: 'right', role: TankRole.sidemountRight, order: 0);
const _left = DiveTank(id: 'left', role: TankRole.sidemountLeft, order: 1);
const _ean50 = DiveTank(
  id: 'deco',
  gasMix: GasMix(o2: 50),
  role: TankRole.deco,
  order: 2,
);

GasSwitchWithTank _switchTo(DiveTank tank, int timestamp) => GasSwitchWithTank(
  gasSwitch: GasSwitch(
    id: 'gs-${tank.id}-$timestamp',
    diveId: 'd1',
    timestamp: timestamp,
    tankId: tank.id,
    depth: 20,
    createdAt: DateTime.utc(2026),
  ),
  tankName: tank.id,
  gasMix: tank.gasMix.name,
  o2Fraction: tank.gasMix.o2 / 100,
  heFraction: tank.gasMix.he / 100,
);

List<LineChartBarData> _markers(
  List<GasSwitchWithTank>? switches, {
  List<DiveTank>? tanks,
  int diveStart = 0,
  int axisStart = 0,
  bool onLoop = false,
  Map<String, bool> visible = const {},
}) => buildGasSwitchMarkers(
  _units,
  switches,
  visible,
  (_) => 1.5,
  ringColor: _backdrop,
  tanks: tanks,
  diveStart: diveStart,
  axisStart: axisStart,
  onLoop: onLoop,
);

GasSwitchDotPainter _painter(LineChartBarData bar) =>
    bar.dotData.getDotPainter(bar.spots.single, 0, bar, 0)
        as GasSwitchDotPainter;

void main() {
  group('gas switch marker look', () {
    test('a marker keeps its gas colour inside a green switch ring', () {
      final bars = _markers([_switchTo(_left, 960), _switchTo(_ean50, 2400)]);

      expect(bars, hasLength(2));
      final air = _painter(bars[0]);
      expect(air.gasColor, GasColors.air);
      expect(air.ringColor, GasColors.switchMarker);
      expect(air.backdropColor, _backdrop);
      expect(_painter(bars[1]).gasColor, GasColors.nitrox);
    });

    test('the switch ring is the colour the legend shows', () {
      expect(GasColors.switchMarker, GasColors.nitrox);
    });

    test('the ring and punch-out widen the dot past its gas fill', () {
      final painter = _painter(_markers([_switchTo(_left, 960)]).single);
      final size = painter.getSize(const FlSpot(960, -20));
      expect(size.width, greaterThan(painter.fillRadius * 2));
      expect(size.width, size.height);
    });
  });

  group('starting cylinder marker', () {
    test('marks the cylinder a dive starts on when no row names it', () {
      final bars = _markers(
        [_switchTo(_left, 962), _switchTo(_right, 3182)],
        tanks: const [_right, _left],
      );

      expect(bars, hasLength(3));
      expect(bars.first.spots.single.x, 0);
      expect(_painter(bars.first).gasColor, GasColors.air);
    });

    test('starts at the first sample, not at second zero', () {
      final bars = _markers(
        [_switchTo(_left, 962)],
        tanks: const [_right, _left],
        diveStart: 4,
      );

      expect(bars.first.spots.single.x, 4);
    });

    test('adds nothing when a row already names the starting gas', () {
      final bars = _markers(
        [_switchTo(_left, 0), _switchTo(_right, 710)],
        tanks: const [_right, _left],
      );

      expect(bars.map((b) => b.spots.single.x), [0, 710]);
    });

    test('a starting row logged before the time axis shows at its start', () {
      // A second computer switched on 27 s early logged the starting gas
      // (#5500): on an axis from 0 the marker would sit off the left edge.
      final bars = _markers(
        [_switchTo(_left, -27), _switchTo(_right, 756)],
        tanks: const [_right, _left],
      );

      expect(bars.map((b) => b.spots.single.x), [0, 756]);
    });

    test('a row before the first sample keeps its time on a wider axis', () {
      final bars = _markers(
        [_switchTo(_left, -27), _switchTo(_right, 756)],
        tanks: const [_right, _left],
        axisStart: -60,
      );

      expect(bars.map((b) => b.spots.single.x), [-27, 756]);
    });

    test('an argon suit inflation row does not name the starting gas', () {
      // No breathing cylinder carries argon, so the dive still starts on
      // the back gas and that start gets its marker (Copilot on #5505).
      const back = DiveTank(id: 'back');
      const argon = DiveTank(
        id: 'argon',
        gasMix: GasMix(o2: 0),
        role: TankRole.suitInflation,
        order: 1,
      );
      final bars = _markers(
        [_switchTo(argon, 20), _switchTo(_ean50, 2400)],
        tanks: const [back, argon, _ean50],
      );

      expect(bars.map((b) => b.spots.single.x), [0, 20, 2400]);
      expect(_painter(bars.first).gasColor, GasColors.air);
    });

    test('an air suit inflation row counts as the back gas start', () {
      const back = DiveTank(id: 'back');
      const suitAir = DiveTank(
        id: 'suit',
        role: TankRole.suitInflation,
        order: 1,
      );
      final bars = _markers(
        [_switchTo(suitAir, 20), _switchTo(_ean50, 2400)],
        tanks: const [back, suitAir, _ean50],
      );

      expect(bars.map((b) => b.spots.single.x), [20, 2400]);
    });

    test('adds nothing when a row sits within the starting grace', () {
      final bars = _markers(
        [_switchTo(_left, 30), _switchTo(_right, 710)],
        tanks: const [_right, _left],
      );

      expect(bars, hasLength(2));
    });

    test('adds nothing on a dive with no switches', () {
      expect(_markers(const [], tanks: const [_right, _left]), isEmpty);
      expect(_markers(null, tanks: const [_right, _left]), isEmpty);
    });

    test('adds nothing without the cylinders to choose from', () {
      expect(_markers([_switchTo(_left, 962)]), hasLength(1));
    });

    test('adds nothing when every switch names a cylinder not on the dive', () {
      expect(
        _markers([_switchTo(_ean50, 962)], tanks: const [_right, _left]),
        hasLength(1),
      );
    });

    test('hides with its cylinder when that cylinder is toggled off', () {
      final bars = _markers(
        [_switchTo(_left, 962), _switchTo(_right, 3182)],
        tanks: const [_right, _left],
        visible: const {'right': false},
      );

      expect(bars.map((b) => b.spots.single.x), [962]);
    });

    test('a rebreather dive starts on its diluent', () {
      const bailout = DiveTank(id: 'bailout', role: TankRole.bailout);
      const diluent = DiveTank(
        id: 'dil',
        gasMix: GasMix(o2: 18, he: 45),
        role: TankRole.diluent,
        order: 1,
      );
      final bars = _markers(
        [_switchTo(bailout, 3000)],
        tanks: const [bailout, diluent],
        onLoop: true,
      );

      expect(bars.first.spots.single.x, 0);
      expect(_painter(bars.first).gasColor, GasColors.trimix);
    });
  });
}
