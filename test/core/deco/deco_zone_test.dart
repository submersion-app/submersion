import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/buhlmann_algorithm.dart';
import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/core/deco/deco_zone.dart';
import 'package:submersion/core/deco/entities/breathing_config.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/vpm_b.dart';
import 'package:submersion/core/deco/vpm_b_algorithm.dart';

const _trimix = OpenCircuit(fO2: 0.18, fHe: 0.45);

TissueState _dive(DecoModel model, {BreathingConfig breathing = _trimix}) {
  final descended = model.applySegment(
    model.initial(),
    const DecoSegment(startDepth: 0, endDepth: 60, durationSeconds: 200),
    breathing,
  );
  return model.applySegment(
    descended,
    const DecoSegment(startDepth: 60, endDepth: 60, durationSeconds: 1300),
    breathing,
  );
}

void main() {
  test('the zone is where the most loaded compartment meets ambient', () {
    // 5.0 bar plus 102 mmHg (0.13599 bar), at 1 bar surface and 10 m/bar.
    expect(
      decoZoneMetersFor([1.0, 5.0, 3.0], DiveEnvironment.standard),
      closeTo(41.36, 0.01),
    );
  });

  test('the other gases are 102 mmHg, as in the VPM-B port', () {
    const settings = VpmBSettings(
      criticalRadiusN2Microns: 1,
      criticalRadiusHeMicrons: 1,
    );
    expect(
      decoZoneOtherGasesBar,
      closeTo(settings.pressureOtherGasesMmHg / 760 * 1.01325, 1e-12),
    );
  });

  test('surface equilibrium is above the surface', () {
    final model = BuhlmannGf(gfLow: 0.3, gfHigh: 0.7);
    expect(model.decoZoneMeters(model.initial()), lessThan(0));
  });

  test('altitude and water density convert the depth', () {
    const lake = DiveEnvironment(
      surfacePressureBar: 0.8,
      waterDensityKgM3: 1000,
    );
    expect(
      decoZoneMetersFor([5.0], lake),
      closeTo(
        (5.0 + decoZoneOtherGasesBar - 0.8) / (1000 * 9.80665 / 100000),
        1e-9,
      ),
    );
  });

  test('helium and nitrogen both count', () {
    final model = BuhlmannGf();
    final state = _dive(model) as BuhlmannState;
    final leading = state.compartments
        .map((c) => c.currentPN2 + c.currentPHe)
        .reduce((a, b) => a > b ? a : b);
    expect(
      model.decoZoneMeters(state),
      closeTo((leading + decoZoneOtherGasesBar - 1.0) * 10, 1e-9),
    );
  });

  test('gradient factors do not move the zone', () {
    final low = BuhlmannGf(gfLow: 0.2, gfHigh: 0.5);
    final high = BuhlmannGf(gfLow: 0.9, gfHigh: 0.95);
    expect(
      low.decoZoneMeters(_dive(low)),
      closeTo(high.decoZoneMeters(_dive(high)), 1e-9),
    );
  });

  test('VpmB reads its own tensions', () {
    final model = VpmB();
    final state = _dive(model) as VpmBState;
    var leading = 0.0;
    for (var i = 0; i < state.heliumPressure.length; i++) {
      final sum = state.heliumPressure[i] + state.nitrogenPressure[i];
      if (sum > leading) leading = sum;
    }
    expect(
      model.decoZoneMeters(state),
      closeTo(leading + decoZoneOtherGasesBar * 10 - 10, 1e-9),
    );
  });

  test('the ascent crosses the zone within 1 m of the VPM-B port', () {
    final algorithm = VpmBAlgorithm(VpmBSettings.forConservatism(3))
      ..initializeToSurface();
    const mix = VpmGasMix(fN2: 0.37, fHe: 0.45);
    algorithm
      ..applyDepthChange(0, 60, 18, mix)
      ..applyConstantDepth(60, 25, mix)
      ..runAscent(
        const [mix],
        const [
          VpmAscentChange(
            startingDepth: 60,
            mixNumber: 1,
            rate: -9,
            stepSize: 3,
          ),
        ],
      );

    final model = BuhlmannGf();
    var state = _dive(model);
    var depth = 60.0;
    while (depth >= model.decoZoneMeters(state)) {
      state = model.applySegment(
        state,
        DecoSegment(
          startDepth: depth,
          endDepth: depth - 0.15,
          durationSeconds: 1,
        ),
        _trimix,
      );
      depth -= 0.15;
    }
    expect(depth, closeTo(algorithm.depthStartOfDecoZone, 1));
  });
}
