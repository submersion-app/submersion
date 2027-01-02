import 'dart:math' as math;

import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/gas_calculators/domain/blending/top_up.dart'
    show checkPressure, isPureNitrogen;
import 'package:submersion/features/gas_calculators/domain/blending/equation_of_state.dart';
import 'package:submersion/features/gas_calculators/domain/gas_blender.dart';

/// Letting gas flow from a storage cylinder into another one.
///
/// Gas only flows from the higher pressure to the lower one, so the storage
/// cylinder keeps its mix and the receiving one ends up with a blend of both.
///
/// Every pressure is read at one temperature: the calculation describes both
/// cylinders after they have settled, not the warm receiver during the fill.
class TransfillInputs {
  const TransfillInputs({
    required this.storageLiters,
    required this.storagePressureBar,
    required this.storageMix,
    required this.receiverLiters,
    required this.receiverPressureBar,
    required this.receiverMix,
    this.increaseBar,
    this.model = BlendGasModel.zFactor,
    this.temperatureC = kReferenceTempC,
  });

  /// Water volumes.
  final double storageLiters;
  final double receiverLiters;

  final double storagePressureBar;
  final GasMix storageMix;
  final double receiverPressureBar;
  final GasMix receiverMix;

  /// How far to raise the receiving cylinder's pressure; null lets the two
  /// cylinders equalize.
  final double? increaseBar;

  final BlendGasModel model;
  final double temperatureC;
}

enum TransfillError {
  invalidMix,

  /// A cylinder is said to hold pressure but neither oxygen nor helium.
  implausibleMix,
  volumeRequired,
  increaseRequired,

  /// Nothing flows: the storage pressure is not above the receiver's.
  storageNotHigher,

  /// Both sides are the same cylinder of the diver's gear.
  sameCylinder,
}

class TransfillException implements Exception {
  const TransfillException(this.error);
  final TransfillError error;
}

class TransfillResult {
  const TransfillResult({
    required this.storageEndBar,
    required this.receiverEndBar,
    required this.receiverMix,
    required this.increaseReached,
  });

  final double storageEndBar;
  final double receiverEndBar;
  final GasMix receiverMix;

  /// False when the storage pressure is too low for the requested increase.
  /// The result is then the equalized state, the highest pressure there is.
  final bool increaseReached;
}

/// The state after the transfer. Throws [TransfillException] for input that
/// describes none, and [ArgumentError] for a pressure no gauge can show.
TransfillResult computeTransfill(TransfillInputs inputs) {
  final model = inputs.model;
  final storageMix = inputs.storageMix;
  final receiverMix = inputs.receiverMix;
  final pStorage = inputs.storagePressureBar;
  final pReceiver = inputs.receiverPressureBar;
  final vStorage = inputs.storageLiters;
  final vReceiver = inputs.receiverLiters;
  final increase = inputs.increaseBar;

  checkPressure(pStorage, 'storagePressureBar');
  checkPressure(pReceiver, 'receiverPressureBar');
  if (!isValidGasMix(storageMix) || !isValidGasMix(receiverMix)) {
    throw const TransfillException(TransfillError.invalidMix);
  }
  if ((pStorage > 0 && isPureNitrogen(storageMix)) ||
      (pReceiver > 0 && isPureNitrogen(receiverMix))) {
    throw const TransfillException(TransfillError.implausibleMix);
  }
  if (vStorage <= 0 || vReceiver <= 0) {
    throw const TransfillException(TransfillError.volumeRequired);
  }
  if (pStorage <= pReceiver) {
    throw const TransfillException(TransfillError.storageNotHigher);
  }
  if (increase != null && increase <= 0) {
    throw const TransfillException(TransfillError.increaseRequired);
  }

  final kelvin = celsiusToKelvin(inputs.temperatureC);
  final storageMol =
      vStorage * molarDensity(model, pStorage, storageMix, kelvin);
  final receiverMol =
      vReceiver * molarDensity(model, pReceiver, receiverMix, kelvin);

  GasMix mixAfter(double moved) =>
      blendMixes(receiverMix, receiverMol, storageMix, moved);
  double receiverAfter(double moved) => pressureAt(
    model,
    (receiverMol + moved) / vReceiver,
    mixAfter(moved),
    kelvin,
  );
  double storageAfter(double moved) =>
      pressureAt(model, (storageMol - moved) / vStorage, storageMix, kelvin);

  // The receiver never ends above the storage pressure, so its density at that
  // pressure, with some room, bounds the search. Without the bound a large
  // storage cylinder would push a small receiver to densities no equation of
  // state describes.
  final mostMoved = math.min(
    storageMol,
    1.2 *
        vReceiver *
        math.max(
          molarDensity(model, pStorage, storageMix, kelvin),
          molarDensity(model, pStorage, receiverMix, kelvin),
        ),
  );

  /// The largest amount for which [flows] still holds.
  double search(bool Function(double moved) flows, double most) {
    var lo = 0.0;
    var hi = most;
    for (var i = 0; i < 60; i++) {
      final mid = (lo + hi) / 2;
      if (flows(mid)) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return (lo + hi) / 2;
  }

  final equalized = search(
    (moved) => receiverAfter(moved) < storageAfter(moved),
    mostMoved,
  );
  final wanted = increase == null ? null : pReceiver + increase;
  // A hundredth of a bar is below what any gauge shows.
  final reached = wanted == null || wanted <= receiverAfter(equalized) + 0.01;
  final moved = wanted != null && reached
      ? search((moved) => receiverAfter(moved) < wanted, equalized)
      : equalized;

  return TransfillResult(
    storageEndBar: storageAfter(moved),
    receiverEndBar: receiverAfter(moved),
    receiverMix: mixAfter(moved),
    increaseReached: reached,
  );
}
