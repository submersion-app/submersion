import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/data/services/estimated_tank_pressure_synthesizer.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';

DiveTank _tank({
  required String id,
  double? start,
  double? end,
  int order = 0,
  TankRole role = TankRole.backGas,
  GasMix gasMix = const GasMix(o2: 21),
}) => DiveTank(
  id: id,
  gasMix: gasMix,
  order: order,
  role: role,
  startPressure: start,
  endPressure: end,
);

GasSwitchWithTank _switch({
  required String tankId,
  required int timestamp,
  double o2Fraction = 0.21,
}) => GasSwitchWithTank(
  gasSwitch: GasSwitch(
    id: 'gs-$timestamp',
    diveId: 'd1',
    timestamp: timestamp,
    tankId: tankId,
    createdAt: DateTime(2026, 1, 1),
  ),
  tankName: '',
  gasMix: '',
  o2Fraction: o2Fraction,
);

void main() {
  group('synthesizeEstimatedTankPressures', () {
    test('a measured series under an old tank id is not estimated over', () {
      // A reparse gave the tank a fresh id; its transmitter series kept the
      // old one (#276). That series is the tank's, so no estimate joins it.
      final measured = [
        const TankPressurePoint(tankId: 'old', timestamp: 0, pressure: 200),
        const TankPressurePoint(tankId: 'old', timestamp: 600, pressure: 50),
      ];
      final result = synthesizeEstimatedTankPressures(
        existing: {'old': measured},
        tanks: [_tank(id: 'new', start: 200, end: 50)],
        gasSwitches: const [],
        diveDurationSeconds: 600,
      );

      expect(result.estimatedTankIds, isEmpty);
      expect(result.pressures.keys, ['old']);
    });

    test('single tank, no switches -> straight two-point line', () {
      final result = synthesizeEstimatedTankPressures(
        existing: const {},
        tanks: [_tank(id: 't1', start: 200, end: 65)],
        gasSwitches: const [],
        diveDurationSeconds: 2400,
      );
      expect(result.estimatedTankIds, {'t1'});
      final pts = result.pressures['t1']!;
      expect(pts.map((p) => (p.timestamp, p.pressure)), [
        (0, 200.0),
        (2400, 65.0),
      ]);
    });

    test('a deco bottle listed first holds until its switch', () {
      final result = synthesizeEstimatedTankPressures(
        existing: const {},
        tanks: [
          _tank(id: 'deco', start: 200, end: 150, role: TankRole.deco),
          _tank(id: 'back', start: 200, end: 100, order: 1),
        ],
        gasSwitches: [_switch(tankId: 'deco', timestamp: 1800)],
        diveDurationSeconds: 2400,
      );

      expect(result.pressures['deco']!.map((p) => (p.timestamp, p.pressure)), [
        (0, 200.0),
        (1800, 200.0),
        (2400, 150.0),
      ]);
      expect(result.pressures['back']!.map((p) => (p.timestamp, p.pressure)), [
        (0, 200.0),
        (1800, 100.0),
        (2400, 100.0),
      ]);
    });

    test('deco bottle -> flat, drop, flat', () {
      final result = synthesizeEstimatedTankPressures(
        existing: const {},
        tanks: [
          _tank(id: 'back', start: 200, end: 90),
          _tank(id: 'deco', start: 190, end: 130, order: 1),
        ],
        gasSwitches: [
          _switch(tankId: 'deco', timestamp: 1200),
          _switch(tankId: 'back', timestamp: 1800),
        ],
        diveDurationSeconds: 2400,
      );
      final deco = result.pressures['deco']!.map(
        (p) => (p.timestamp, p.pressure),
      );
      expect(deco, [(0, 190.0), (1200, 190.0), (1800, 130.0), (2400, 130.0)]);
    });

    test('back gas returned to -> drop split across windows by duration', () {
      final result = synthesizeEstimatedTankPressures(
        existing: const {},
        tanks: [
          _tank(id: 'back', start: 200, end: 65),
          _tank(id: 'deco', start: 190, end: 130, order: 1),
        ],
        gasSwitches: [
          _switch(tankId: 'deco', timestamp: 1200),
          _switch(tankId: 'back', timestamp: 1800),
        ],
        diveDurationSeconds: 2400,
      );
      // active [0,1200]+[1800,2400] = 1800s, drop 135 -> 0.075 bar/s.
      final back = result.pressures['back']!.map(
        (p) => (p.timestamp, p.pressure),
      );
      expect(back, [(0, 200.0), (1200, 110.0), (1800, 110.0), (2400, 65.0)]);
    });

    test('real data passes through untouched and is not marked estimated', () {
      final real = {
        't1': const [
          TankPressurePoint(tankId: 't1', timestamp: 0, pressure: 205),
          TankPressurePoint(tankId: 't1', timestamp: 600, pressure: 150),
        ],
      };
      final result = synthesizeEstimatedTankPressures(
        existing: real,
        tanks: [_tank(id: 't1', start: 200, end: 65)],
        gasSwitches: const [],
        diveDurationSeconds: 2400,
      );
      expect(result.estimatedTankIds, isEmpty);
      expect(result.pressures['t1'], same(real['t1']));
    });

    test('skips when a pressure is missing, equal, or inverted', () {
      for (final tank in [
        _tank(id: 'x', start: 200), // no end
        _tank(id: 'x', end: 100), // no start
        _tank(id: 'x', start: 100, end: 100), // equal
        _tank(id: 'x', start: 90, end: 120), // inverted
      ]) {
        final result = synthesizeEstimatedTankPressures(
          existing: const {},
          tanks: [tank],
          gasSwitches: const [],
          diveDurationSeconds: 2400,
        );
        expect(result.estimatedTankIds, isEmpty);
        expect(result.pressures.containsKey('x'), isFalse);
      }
    });

    test('trailing flat is perfectly flat despite float drift', () {
      // deco: 210 -> 100 over a single 300s window ([700,1000]) on a 1400s dive.
      // 210 - (110/300)*300 == 100.00000000000001 in IEEE-754, so the computed
      // window-end vertex lands one ULP off 100; the tail after last use must be
      // clamped to endPressure so it stays perfectly flat. (Verified drifting
      // parameters, not a hypothetical.)
      final result = synthesizeEstimatedTankPressures(
        existing: const {},
        tanks: [
          _tank(id: 'back', start: 220, end: 120),
          _tank(id: 'deco', start: 210, end: 100, order: 1),
        ],
        gasSwitches: [
          _switch(tankId: 'deco', timestamp: 700),
          _switch(tankId: 'back', timestamp: 1000),
        ],
        diveDurationSeconds: 1400,
      );
      final deco = result.pressures['deco']!;
      final atLastUse = deco.firstWhere((p) => p.timestamp == 1000);
      final atDiveEnd = deco.firstWhere((p) => p.timestamp == 1400);
      // Both vertices are exactly endPressure -> the tail is perfectly flat.
      expect(atLastUse.pressure, 100.0);
      expect(atDiveEnd.pressure, 100.0);
    });

    test('no profile duration -> nothing synthesized', () {
      final result = synthesizeEstimatedTankPressures(
        existing: const {},
        tanks: [_tank(id: 't1', start: 200, end: 65)],
        gasSwitches: const [],
        diveDurationSeconds: 0,
      );
      expect(result.estimatedTankIds, isEmpty);
    });

    group('a cylinder without a switch of its own (issue #6419)', () {
      const ean50 = GasMix(o2: 50);

      List<(int, double)> line(
        EstimatedTankPressures result,
        String tankId,
      ) => [
        for (final p in result.pressures[tankId]!) (p.timestamp, p.pressure),
      ];

      // 100 minutes on doubles and a bottom stage with air, EAN50 from
      // minute 60.
      EstimatedTankPressures bottomStage({
        required bool onLoop,
        GasMix stageMix = const GasMix(o2: 21),
      }) => synthesizeEstimatedTankPressures(
        existing: const {},
        tanks: [
          _tank(id: 'doubles', start: 200, end: 100),
          _tank(
            id: 'stage',
            start: 200,
            end: 50,
            order: 1,
            role: TankRole.stage,
            gasMix: stageMix,
          ),
          _tank(
            id: 'deco',
            start: 200,
            end: 120,
            order: 2,
            role: TankRole.deco,
            gasMix: ean50,
          ),
        ],
        gasSwitches: [_switch(tankId: 'deco', timestamp: 3600)],
        diveDurationSeconds: 6000,
        onLoop: onLoop,
      );

      test('a bottom stage holds while the deco gas is breathed', () {
        final result = bottomStage(onLoop: false);

        expect(line(result, 'stage'), [(0, 200.0), (3600, 50.0), (6000, 50.0)]);
        // The cylinders with windows of their own draw as before.
        expect(line(result, 'doubles'), [
          (0, 200.0),
          (3600, 100.0),
          (6000, 100.0),
        ]);
        expect(line(result, 'deco'), [
          (0, 200.0),
          (3600, 200.0),
          (6000, 120.0),
        ]);
      });

      test('a mix within the same-gas tolerance counts as the same gas', () {
        final result = bottomStage(
          onLoop: false,
          stageMix: const GasMix(o2: 20.9),
        );

        expect(line(result, 'stage'), [(0, 200.0), (3600, 50.0), (6000, 50.0)]);
      });

      test('a gas that is never breathed keeps the whole dive', () {
        final result = bottomStage(
          onLoop: false,
          stageMix: const GasMix(o2: 18, he: 45),
        );

        expect(line(result, 'stage'), [(0, 200.0), (6000, 50.0)]);
      });

      test('a rebreather dive keeps the whole dive', () {
        final result = bottomStage(onLoop: true);

        expect(line(result, 'stage'), [(0, 200.0), (6000, 50.0)]);
      });

      test('a second deco cylinder falls only in the windows of its gas', () {
        final result = synthesizeEstimatedTankPressures(
          existing: const {},
          tanks: [
            _tank(id: 'back', start: 200, end: 100),
            _tank(
              id: 'deco1',
              start: 200,
              end: 120,
              order: 1,
              role: TankRole.deco,
              gasMix: ean50,
            ),
            _tank(
              id: 'deco2',
              start: 200,
              end: 140,
              order: 2,
              role: TankRole.deco,
              gasMix: ean50,
            ),
          ],
          gasSwitches: [
            _switch(tankId: 'deco1', timestamp: 1200),
            _switch(tankId: 'back', timestamp: 1800),
            _switch(tankId: 'deco1', timestamp: 2400),
          ],
          diveDurationSeconds: 3000,
          onLoop: false,
        );

        // Two windows of 600 s share the drop of 60 bar.
        expect(line(result, 'deco2'), [
          (0, 200.0),
          (1200, 200.0),
          (1800, 170.0),
          (2400, 170.0),
          (3000, 140.0),
        ]);
      });

      test('the windows of several cylinders on its gas add up', () {
        final result = synthesizeEstimatedTankPressures(
          existing: const {},
          tanks: [
            _tank(id: 'left', start: 200, end: 100),
            _tank(id: 'right', start: 200, end: 100, order: 1),
            _tank(id: 'stage', start: 200, end: 80, order: 2),
            _tank(
              id: 'deco',
              start: 200,
              end: 150,
              order: 3,
              role: TankRole.deco,
              gasMix: ean50,
            ),
          ],
          gasSwitches: [
            _switch(tankId: 'left', timestamp: 0),
            _switch(tankId: 'deco', timestamp: 600),
            _switch(tankId: 'right', timestamp: 1200),
          ],
          diveDurationSeconds: 1800,
          onLoop: false,
        );

        expect(line(result, 'stage'), [
          (0, 200.0),
          (600, 140.0),
          (1200, 140.0),
          (1800, 80.0),
        ]);
      });

      test('a start gas logged late does not empty the cylinder at once', () {
        // The computer logs the start gas 30 s in. The guessed half minute on
        // air before it is no evidence that air was breathed.
        final result = synthesizeEstimatedTankPressures(
          existing: const {},
          tanks: [
            _tank(id: 'air', start: 200, end: 190),
            _tank(id: 'stage', start: 200, end: 50, order: 1),
            _tank(id: 'ean', start: 200, end: 80, order: 2, gasMix: ean50),
          ],
          gasSwitches: [_switch(tankId: 'ean', timestamp: 30)],
          diveDurationSeconds: 3000,
          onLoop: false,
        );

        expect(line(result, 'stage'), [(0, 200.0), (3000, 50.0)]);
      });

      test('the start window runs from the first sample', () {
        EstimatedTankPressures switchedAt(int timestamp) =>
            synthesizeEstimatedTankPressures(
              existing: const {},
              tanks: [
                _tank(id: 'air', start: 200, end: 190),
                _tank(id: 'stage', start: 200, end: 50, order: 1),
                _tank(id: 'ean', start: 200, end: 80, order: 2, gasMix: ean50),
              ],
              gasSwitches: [_switch(tankId: 'ean', timestamp: timestamp)],
              diveDurationSeconds: 3000,
              firstSampleSeconds: 10,
              onLoop: false,
            );

        expect(line(switchedAt(70), 'stage'), [(0, 200.0), (3000, 50.0)]);
        expect(line(switchedAt(71), 'stage'), [
          (0, 200.0),
          (71, 50.0),
          (3000, 50.0),
        ]);
      });

      test('a switch of its own at the very end keeps the whole dive', () {
        // The switch leaves no window, but the cylinder is not without one.
        final result = synthesizeEstimatedTankPressures(
          existing: const {},
          tanks: [
            _tank(id: 'air', start: 200, end: 100),
            _tank(id: 'stage', start: 200, end: 50, order: 1),
            _tank(id: 'ean', start: 200, end: 80, order: 2, gasMix: ean50),
          ],
          gasSwitches: [
            _switch(tankId: 'ean', timestamp: 1800),
            _switch(tankId: 'stage', timestamp: 3000),
          ],
          diveDurationSeconds: 3000,
          onLoop: false,
        );

        expect(line(result, 'stage'), [(0, 200.0), (3000, 50.0)]);
      });

      test('a switch outside the dive does not count as its own', () {
        for (final outside in [-10, 9000]) {
          final result = synthesizeEstimatedTankPressures(
            existing: const {},
            tanks: [
              _tank(id: 'air', start: 200, end: 100),
              _tank(id: 'stage', start: 200, end: 50, order: 1),
              _tank(id: 'ean', start: 200, end: 80, order: 2, gasMix: ean50),
            ],
            gasSwitches: [
              _switch(tankId: 'stage', timestamp: outside),
              _switch(tankId: 'ean', timestamp: 1800),
            ],
            diveDurationSeconds: 3000,
            onLoop: false,
          );

          expect(line(result, 'stage'), [
            (0, 200.0),
            (1800, 50.0),
            (3000, 50.0),
          ]);
        }
      });

      test('a dive with a loop cylinder keeps the whole dive', () {
        // A rebreather dive saved as open circuit: the role still says what
        // the cylinder fed, and the gas breathed from it came off the loop.
        for (final role in [TankRole.diluent, TankRole.oxygenSupply]) {
          final result = synthesizeEstimatedTankPressures(
            existing: const {},
            tanks: [
              _tank(id: 'spare', start: 200, end: 100),
              _tank(id: 'loop', start: 200, end: 150, order: 1, role: role),
              _tank(
                id: 'bailout',
                start: 200,
                end: 120,
                order: 2,
                role: TankRole.bailout,
              ),
              _tank(
                id: 'spare2',
                start: 200,
                end: 100,
                order: 3,
                role: TankRole.bailout,
              ),
            ],
            gasSwitches: [_switch(tankId: 'bailout', timestamp: 3000)],
            diveDurationSeconds: 6000,
            onLoop: false,
          );

          expect(line(result, 'loop'), [(0, 200.0), (6000, 150.0)]);
          expect(line(result, 'spare2'), [(0, 200.0), (6000, 100.0)]);
        }
      });

      test('a switch to a cylinder the dive does not hold is no evidence', () {
        final result = synthesizeEstimatedTankPressures(
          existing: const {},
          tanks: [
            _tank(id: 'back', start: 200, end: 100),
            _tank(id: 'stage', start: 200, end: 50, order: 1, gasMix: ean50),
          ],
          // On the gas of the stage, so only the missing cylinder rules it out.
          gasSwitches: [
            _switch(tankId: 'gone', timestamp: 600, o2Fraction: 0.5),
          ],
          diveDurationSeconds: 1200,
          onLoop: false,
        );

        expect(line(result, 'stage'), [(0, 200.0), (1200, 50.0)]);
      });
    });
  });
}
