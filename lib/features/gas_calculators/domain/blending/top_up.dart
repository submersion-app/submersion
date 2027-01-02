import 'dart:math' as math;

import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/gas_calculators/domain/blending/equation_of_state.dart';
import 'package:submersion/features/gas_calculators/domain/gas_blender.dart';

/// Topping up a cylinder with one gas, and what that leaves in it.
///
/// The reverse question to [computeBlend]: there the diver names the mix and
/// gets the fills, here they name the fill and get the mix.
class TopUpInputs {
  const TopUpInputs({
    required this.startPressureBar,
    required this.start,
    required this.endPressureBar,
    required this.fillGas,
    this.model = BlendGasModel.zFactor,
    this.fillTempC = kReferenceTempC,
    this.settledTempC = kReferenceTempC,
  });

  /// Pressure already in the cylinder, as read at [fillTempC].
  final double startPressureBar;
  final GasMix start;

  /// What the cylinder reads once it has settled at [settledTempC], as in
  /// [GasBlenderInputs.targetPressureBar].
  final double endPressureBar;
  final GasMix fillGas;

  final BlendGasModel model;
  final double fillTempC;
  final double settledTempC;
}

class TopUpResult {
  const TopUpResult({required this.mix, required this.fillToBar});

  final GasMix mix;

  /// The gauge reading to stop at, while the cylinder is at the fill
  /// temperature. Equal to the requested end pressure when the two
  /// temperatures are the same.
  final double fillToBar;
}

/// The mix in the cylinder after topping it up. Throws [BlendException] for
/// the same input errors as [computeBlend], and [ArgumentError] for a pressure
/// no gauge can show.
TopUpResult computeTopUp(TopUpInputs inputs) {
  final pi = inputs.startPressureBar;
  final pf = inputs.endPressureBar;
  final start = inputs.start;
  final gas = inputs.fillGas;
  final model = inputs.model;

  checkPressure(pi, 'startPressureBar');
  checkPressure(pf, 'endPressureBar');
  if (!isValidGasMix(start) || !isValidGasMix(gas)) {
    throw const BlendException(BlendError.invalidMix);
  }
  // Pure nitrogen is a half-finished entry, not a gas; see [computeBlend].
  if ((pi > 0 && isPureNitrogen(start)) || isPureNitrogen(gas)) {
    throw const BlendException(BlendError.implausibleStartMix);
  }

  final fillK = celsiusToKelvin(inputs.fillTempC);
  final settledK = celsiusToKelvin(inputs.settledTempC);
  final startMol = molarDensity(model, pi, start, fillK);
  // A thousandth of a bar covers the rounding of the trip through moles.
  if (pf <= 0 || pressureAt(model, startMol, start, settledK) + 0.001 >= pf) {
    throw const BlendException(BlendError.targetPressureNotHigher);
  }

  GasMix mixWith(double added) => blendMixes(start, startMol, gas, added);

  // Real-gas pressure depends on the mix, and the mix on the amount added, so
  // search for the amount. The bracket stops a little above the density either
  // gas has at the end pressure, which keeps every equation of state inside
  // the range it was made for.
  var lo = 0.0;
  var hi =
      1.2 *
      math.max(
        molarDensity(model, pf, start, settledK),
        molarDensity(model, pf, gas, settledK),
      );
  for (var i = 0; i < 60; i++) {
    final mid = (lo + hi) / 2;
    if (pressureAt(model, startMol + mid, mixWith(mid), settledK) < pf) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final added = (lo + hi) / 2;
  final mix = mixWith(added);
  return TopUpResult(
    mix: mix,
    fillToBar: inputs.fillTempC == inputs.settledTempC
        ? pf
        : pressureAt(model, startMol + added, mix, fillK),
  );
}

/// Throws unless [bar] is finite and not negative. The forms never pass on
/// anything else, so it is a caller's mistake rather than a diver's entry.
void checkPressure(double bar, String name) {
  if (!bar.isFinite || bar < 0) {
    throw ArgumentError.value(bar, name, 'must be finite and not negative');
  }
}

/// Whether [mix] holds neither oxygen nor helium. No fill station stocks it.
bool isPureNitrogen(GasMix mix) => mix.o2 <= 0 && mix.he <= 0;
