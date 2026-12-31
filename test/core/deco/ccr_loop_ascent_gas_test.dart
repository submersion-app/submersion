import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/ascent/ccr_loop_ascent_gas.dart';
import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/constants/buhlmann_coefficients.dart';
import 'package:submersion/core/deco/entities/breathing_config.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';

CcrLoopAscentGas _loop({
  double setpointLow = 0.7,
  double switchDepth = 10.0,
  List<SetpointStage> ascentStages = const [],
}) => CcrLoopAscentGas(
  environment: DiveEnvironment.standard,
  setpointLow: setpointLow,
  setpointHigh: 1.3,
  switchDepth: switchDepth,
  diluentFO2: 0.18,
  diluentFHe: 0.45,
  ascentStages: ascentStages,
);

const _staged = [
  SetpointStage(depthMeters: 6, setpointBar: 1.5),
  SetpointStage(depthMeters: 21, setpointBar: 1.4),
];

void main() {
  test('effective fractions at 40 m match the python vector', () {
    // python3 (Task 1): inert = (5.0-0.0627) - 1.3, split 37:45,
    // divided by alveolar pressure.
    final gas = _loop().gasForDepth(40.0);
    expect(gas.fN2, closeTo(0.3324126003498506, 1e-9));
    expect(gas.fHe, closeTo(0.40428559502008854, 1e-9));
  });

  test('shallow clamp: high setpoint above alveolar pressure => pure O2', () {
    // With the HIGH setpoint in force at 3 m (switchDepth 0), SP 1.3 exceeds
    // the alveolar pressure (1.2373 bar) and the loop clamps to pure O2.
    final gas = _loop(switchDepth: 0.0).gasForDepth(3.0);
    expect(gas.fN2, 0.0);
    expect(gas.fHe, 0.0);

    // On the LOW setpoint (0.7 bar) at 3 m the loop still carries inert gas.
    final lowSp = _loop().gasForDepth(3.0);
    expect(lowSp.fN2, greaterThan(0));
  });

  test('setpointAt honors the switch depth on both sides', () {
    final loop = _loop();
    expect(loop.setpointAt(40.0), 1.3);
    expect(loop.setpointAt(10.0), 0.7); // at the boundary: low
    expect(loop.setpointAt(3.0), 0.7);
  });

  test('inspiredPpO2At is the setpoint in force, at any depth', () {
    final loop = _loop();
    expect(loop.inspiredPpO2At(40.0), 1.3);
    expect(loop.inspiredPpO2At(6.0), 0.7);
    expect(loop.inspiredPpO2At(3.0), 0.7);
  });

  test('inspiredPpO2At clamps to alveolar pressure in the shallows', () {
    // With the HIGH setpoint in force at 1 m the loop cannot reach 1.3 bar:
    // 1.1 bar ambient less the 0.0627 bar water-vapour term.
    expect(
      _loop(switchDepth: 0.0).inspiredPpO2At(1.0),
      closeTo(DiveEnvironment.standard.pressureAtDepth(1.0) - 0.0627, 1e-9),
    );
  });

  test('switchDepthsBetween reports the setpoint switch when crossed', () {
    final loop = _loop();
    expect(loop.switchDepthsBetween(21.0, 3.0), [10.0]);
    expect(loop.switchDepthsBetween(9.0, 3.0), isEmpty);
    expect(loop.switchDepthsBetween(40.0, 12.0), isEmpty);
  });

  test(
    'switchDepthsBetween splits nothing at a switch that changes nothing',
    () {
      expect(_loop(setpointLow: 1.3).switchDepthsBetween(40.0, 0.0), isEmpty);
    },
  );

  group('ascent setpoint stages (#5923)', () {
    test('setpointAt takes each stage from its depth up', () {
      final loop = _loop(ascentStages: _staged);
      expect(loop.setpointAt(40.0), 1.3);
      expect(loop.setpointAt(21.0), 1.4);
      expect(loop.setpointAt(12.0), 1.4);
      // Shallower than a stage, the stages win over the low setpoint.
      expect(loop.setpointAt(9.0), 1.4);
      expect(loop.setpointAt(6.0), 1.5);
      expect(loop.setpointAt(3.0), 1.5);
    });

    test('the switch still applies deeper than the first stage', () {
      final loop = _loop(switchDepth: 30, ascentStages: _staged);
      expect(loop.setpointAt(40.0), 1.3);
      expect(loop.setpointAt(25.0), 0.7);
      expect(loop.setpointAt(21.0), 1.4);
    });

    test('switchDepthsBetween splits at every change crossed, deep first', () {
      final loop = _loop(switchDepth: 30, ascentStages: _staged);
      expect(loop.switchDepthsBetween(40.0, 0.0), [30.0, 21.0, 6.0]);
      expect(loop.switchDepthsBetween(21.0, 6.0), isEmpty);
      expect(loop.switchDepthsBetween(24.0, 3.0), [21.0, 6.0]);
    });

    test('a switch shallower than the first stage splits nothing', () {
      // From 21 m up the stages decide, so the 10 m switch changes nothing.
      final loop = _loop(ascentStages: _staged);
      expect(loop.switchDepthsBetween(40.0, 0.0), [21.0, 6.0]);
    });

    test('a leg starting on a stage does not cross it', () {
      // 33 ft exactly, against the same depth on the millimeter grid.
      final loop = _loop(
        ascentStages: const [
          SetpointStage(depthMeters: 10.058, setpointBar: 1.5),
        ],
      );
      expect(loop.setpointAt(33 * 0.3048), 1.5);
      expect(loop.switchDepthsBetween(33 * 0.3048, 0.0), isEmpty);
      expect(loop.switchDepthsBetween(40.0, 0.0), [10.058]);
    });

    test('inspiredPpO2At follows the stages', () {
      final loop = _loop(ascentStages: _staged);
      expect(loop.inspiredPpO2At(15.0), 1.4);
      expect(loop.inspiredPpO2At(6.0), 1.5);
    });

    test('a stage below the diluent loads the tissues with the diluent', () {
      // 0.7 bar at 40 m, where 18% alone gives about 0.89 bar.
      final loop = _loop(
        ascentStages: const [SetpointStage(depthMeters: 40, setpointBar: 0.7)],
      );
      final ambient = DiveEnvironment.standard.pressureAtDepth(40);
      expect(
        loop.inspiredPpO2At(40.0),
        closeTo((ambient - waterVaporPressure) * 0.18, 1e-12),
      );
      final gas = loop.gasForDepth(40.0);
      expect(gas.fN2, closeTo(0.37, 1e-12));
      expect(gas.fHe, closeTo(0.45, 1e-12));
      // Shallow enough for the loop to hold it.
      expect(loop.inspiredPpO2At(21.0), 0.7);
    });
  });

  test('no break gas: air breaks never apply to the loop', () {
    expect(_loop().breakGasForDepth(6.0), isNull);
  });

  test('effective fractions reproduce constant-ppO2 loading exactly', () {
    // The design's load-bearing equivalence: loading a constant-depth
    // segment on the effective fractions equals loading it via the
    // ClosedCircuit breathing config.
    final viaFractions = BuhlmannAlgorithm(gfLow: 0.5, gfHigh: 0.8);
    final viaBreathing = BuhlmannAlgorithm(gfLow: 0.5, gfHigh: 0.8);
    final gas = _loop().gasForDepth(40.0);

    viaFractions.calculateSegment(
      depthMeters: 40,
      durationSeconds: 20 * 60,
      fN2: gas.fN2,
      fHe: gas.fHe,
    );
    viaBreathing.calculateSegment(
      depthMeters: 40,
      durationSeconds: 20 * 60,
      breathing: const ClosedCircuit(
        setpoint: 1.3,
        diluentFO2: 0.18,
        diluentFHe: 0.45,
      ),
    );

    for (var i = 0; i < 16; i++) {
      expect(
        viaFractions.compartments[i].currentPN2,
        closeTo(viaBreathing.compartments[i].currentPN2, 1e-12),
      );
      expect(
        viaFractions.compartments[i].currentPHe,
        closeTo(viaBreathing.compartments[i].currentPHe, 1e-12),
      );
    }
  });
}
