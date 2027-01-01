import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/gas_calculators/domain/blending/equation_of_state.dart';
import 'package:submersion/features/gas_calculators/domain/blending/top_up.dart';
import 'package:submersion/features/gas_calculators/domain/gas_blender.dart';

void main() {
  const air = GasMix(o2: 21);
  const tx1845 = GasMix(o2: 18, he: 45);

  TopUpResult topUp({
    double from = 100,
    GasMix start = tx1845,
    double to = 200,
    GasMix gas = air,
    BlendGasModel model = BlendGasModel.ideal,
    double fillTempC = 20,
    double settledTempC = 20,
  }) => computeTopUp(
    TopUpInputs(
      startPressureBar: from,
      start: start,
      endPressureBar: to,
      fillGas: gas,
      model: model,
      fillTempC: fillTempC,
      settledTempC: settledTempC,
    ),
  );

  Matcher throwsBlend(BlendError error) =>
      throwsA(isA<BlendException>().having((e) => e.error, 'error', error));

  test('averages the two gases by pressure under the ideal gas law', () {
    final result = topUp();
    expect(result.mix.o2, closeTo(19.5, 1e-6));
    expect(result.mix.he, closeTo(22.5, 1e-6));
    expect(result.fillToBar, 200);
  });

  test('an empty cylinder holds just the fill gas', () {
    final result = topUp(from: 0, start: const GasMix(o2: 0));
    expect(result.mix.o2, closeTo(21, 1e-9));
    expect(result.mix.he, closeTo(0, 1e-9));
  });

  // The two directions share one physical model, so a blend solved backwards
  // from a top-up has to need exactly that top-up and nothing else.
  for (final model in BlendGasModel.values) {
    test('agrees with the blender (${model.name})', () {
      final mix = topUp(model: model).mix;
      final blend = computeBlend(
        GasBlenderInputs(
          startPressureBar: 100,
          start: tx1845,
          targetPressureBar: 200,
          target: mix,
          fillGas1: const GasMix(o2: 100),
          fillGas2: const GasMix(o2: 0, he: 100),
          fillGas3: air,
          model: model,
        ),
      );
      expect(blend.steps, hasLength(2));
      expect(blend.steps.last.fillGas, air);
    });
  }

  // Worked from the equation itself: past its singularity the pressure turns
  // negative, and the search used to run away to 50.9% O2.
  test('van der Waals stays on the physical side of its singularity', () {
    final result = topUp(
      from: 534,
      start: const GasMix(o2: 100),
      to: 535,
      gas: const GasMix(o2: 10),
      model: BlendGasModel.vanDerWaals,
      fillTempC: 0,
      settledTempC: 0,
    );
    expect(result.mix.o2, inInclusiveRange(99, 100));
  });

  test('the cylinder reads the end pressure, whatever the gases', () {
    const gases = [
      air,
      tx1845,
      GasMix(o2: 100),
      GasMix(o2: 10),
      GasMix(o2: 0, he: 100),
    ];
    for (final model in BlendGasModel.values) {
      for (final tempC in [0.0, 20.0, 50.0]) {
        for (final start in gases) {
          for (final gas in gases) {
            for (final (from, to) in [
              (0.0, 50.0),
              (199.0, 200.0),
              (534.0, 535.0),
            ]) {
              final mix = topUp(
                from: from,
                start: start,
                to: to,
                gas: gas,
                model: model,
                fillTempC: tempC,
                settledTempC: tempC,
              ).mix;
              // Conserving each gas, the mix alone says how much went in.
              final kelvin = celsiusToKelvin(tempC);
              final before = molarDensity(model, from, start, kelvin);
              final after = molarDensity(model, to, mix, kelvin);
              final reason = '${model.name} $tempC C $start + $gas to $to';
              expect(after, greaterThan(before), reason: reason);
              expect(
                mix.o2 * after,
                closeTo(start.o2 * before + gas.o2 * (after - before), 0.01),
                reason: reason,
              );
              expect(
                mix.he * after,
                closeTo(start.he * before + gas.he * (after - before), 0.01),
                reason: reason,
              );
            }
          }
        }
      }
    }
  });

  test('a warm cylinder is filled past the settled pressure', () {
    final result = topUp(fillTempC: 40, settledTempC: 15);
    expect(result.fillToBar, closeTo(200 * 313.15 / 288.15, 1e-6));
  });

  test('a warm cylinder already at the end pressure still takes gas', () {
    final result = topUp(from: 200, fillTempC: 40, settledTempC: 15);
    expect(result.mix.he, lessThan(45));
  });

  test('refuses input that describes no top-up', () {
    expect(
      () => topUp(to: 100),
      throwsBlend(BlendError.targetPressureNotHigher),
    );
    expect(
      () => topUp(from: 0, to: 0),
      throwsBlend(BlendError.targetPressureNotHigher),
    );
    expect(
      () => topUp(start: const GasMix(o2: 60, he: 60)),
      throwsBlend(BlendError.invalidMix),
    );
    expect(
      () => topUp(gas: const GasMix(o2: 60, he: 60)),
      throwsBlend(BlendError.invalidMix),
    );
    expect(
      () => topUp(start: const GasMix(o2: 0)),
      throwsBlend(BlendError.implausibleStartMix),
    );
    expect(
      () => topUp(gas: const GasMix(o2: 0)),
      throwsBlend(BlendError.implausibleStartMix),
    );
  });

  test('rejects a pressure no gauge can show', () {
    for (final bar in [-1.0, double.nan, double.infinity]) {
      expect(() => topUp(from: bar), throwsArgumentError);
      expect(() => topUp(to: bar), throwsArgumentError);
    }
  });
}
