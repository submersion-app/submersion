import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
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
