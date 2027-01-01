import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/gas_calculators/domain/blending/top_up.dart';
import 'package:submersion/features/gas_calculators/domain/blending/transfill.dart';
import 'package:submersion/features/gas_calculators/domain/gas_blender.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/gas_blender_providers.dart';

/// State of the nitrox, top-up and transfill calculators.
///
/// Inputs live while the app is open, like most calculators. The gas model
/// and the two temperatures are the Trimix blender's own settings, so the four
/// calculators cannot answer the same question differently.

/// The cylinder a diver picked for a fill, from their gear or the presets.
class FillCylinder {
  const FillCylinder({
    required this.name,
    this.equipmentId,
    this.volumeLiters,
    this.workingPressureBar,
    this.mix,
  });

  /// The gear item it is; null for a preset, which stands for any cylinder
  /// of its kind.
  final String? equipmentId;
  final String name;
  final double? volumeLiters;
  final double? workingPressureBar;

  /// The mix of its last recorded fill, when there is one.
  final GasMix? mix;
}

/// A gauge reading, the gas behind it and, for a transfer, the volume.
class FillCylinderInput {
  const FillCylinderInput({
    required this.pressureBar,
    this.mix = const GasMix(o2: 21),
    this.volumeLiters = 12,
    this.volumeEntered = false,
    this.cylinder,
  });

  final double pressureBar;
  final GasMix mix;
  final double volumeLiters;

  /// Whether the diver gave [volumeLiters], rather than it being the
  /// calculator's default or a chosen cylinder's.
  final bool volumeEntered;
  final FillCylinder? cylinder;

  FillCylinderInput copyWith({
    double? pressureBar,
    GasMix? mix,
    double? volumeLiters,
  }) => FillCylinderInput(
    pressureBar: pressureBar ?? this.pressureBar,
    mix: mix ?? this.mix,
    volumeLiters: volumeLiters ?? this.volumeLiters,
    volumeEntered: volumeLiters != null || volumeEntered,
    cylinder: cylinder,
  );

  /// Takes over what [chosen] knows about itself. The pressure stays: the
  /// last fill says what the cylinder held then, not what is in it now.
  ///
  /// What the previously chosen cylinder filled in goes with it: the mix falls
  /// back to air. The volume falls to none, which the calculator asks for,
  /// unless the diver entered it with no cylinder chosen: a default must not
  /// pass for the volume of a cylinder that has none recorded.
  FillCylinderInput withCylinder(FillCylinder chosen) => FillCylinderInput(
    pressureBar: pressureBar,
    mix: chosen.mix ?? (cylinder?.mix == null ? mix : const GasMix(o2: 21)),
    volumeLiters:
        chosen.volumeLiters ??
        (volumeEntered && cylinder == null ? volumeLiters : 0),
    volumeEntered:
        chosen.volumeLiters == null && volumeEntered && cylinder == null,
    cylinder: chosen,
  );

  FillCylinderInput withoutCylinder() => FillCylinderInput(
    pressureBar: pressureBar,
    mix: mix,
    volumeLiters: volumeLiters,
    volumeEntered: volumeEntered,
  );
}

class NitroxFill {
  const NitroxFill({
    this.start = const FillCylinderInput(pressureBar: 0),
    this.targetPressureBar = 200,
    this.targetO2 = 32,
  });

  /// The form shows only the O2 share. Helium from the last fill of a chosen
  /// cylinder is kept, so the blend is refused rather than mislabelled, until
  /// the diver enters an O2 share of their own.
  final FillCylinderInput start;
  final double targetPressureBar;
  final double targetO2;

  NitroxFill copyWith({
    FillCylinderInput? start,
    double? targetPressureBar,
    double? targetO2,
  }) => NitroxFill(
    start: start ?? this.start,
    targetPressureBar: targetPressureBar ?? this.targetPressureBar,
    targetO2: targetO2 ?? this.targetO2,
  );
}

class TopUpFill {
  const TopUpFill({
    this.start = const FillCylinderInput(pressureBar: 100),
    this.endPressureBar = 200,
    this.fillGas = const GasMix(o2: 21),
  });

  final FillCylinderInput start;
  final double endPressureBar;
  final GasMix fillGas;

  TopUpFill copyWith({
    FillCylinderInput? start,
    double? endPressureBar,
    GasMix? fillGas,
  }) => TopUpFill(
    start: start ?? this.start,
    endPressureBar: endPressureBar ?? this.endPressureBar,
    fillGas: fillGas ?? this.fillGas,
  );
}

class Transfill {
  const Transfill({
    this.storage = const FillCylinderInput(pressureBar: 200, volumeLiters: 50),
    this.receiver = const FillCylinderInput(pressureBar: 50),
    this.equalize = true,
    this.increaseBar = 50,
  });

  final FillCylinderInput storage;
  final FillCylinderInput receiver;

  /// Let the cylinders equalize, rather than stop after [increaseBar].
  final bool equalize;
  final double increaseBar;

  Transfill copyWith({
    FillCylinderInput? storage,
    FillCylinderInput? receiver,
    bool? equalize,
    double? increaseBar,
  }) => Transfill(
    storage: storage ?? this.storage,
    receiver: receiver ?? this.receiver,
    equalize: equalize ?? this.equalize,
    increaseBar: increaseBar ?? this.increaseBar,
  );
}

final nitroxFillProvider = StateProvider<NitroxFill>(
  (ref) => const NitroxFill(),
);
final topUpFillProvider = StateProvider<TopUpFill>((ref) => const TopUpFill());
final transfillProvider = StateProvider<Transfill>((ref) => const Transfill());

/// Bumped whenever a value changes other than by typing, so the forms rebuild
/// their text fields from the state.
final fillCalculatorsEpochProvider = StateProvider<int>((ref) => 0);

final nitroxFillResultProvider = Provider<BlenderOutcome>((ref) {
  final fill = ref.watch(nitroxFillProvider);
  try {
    return BlenderOutcome(
      result: computeBlend(
        GasBlenderInputs(
          startPressureBar: fill.start.pressureBar,
          start: fill.start.mix,
          targetPressureBar: fill.targetPressureBar,
          target: GasMix(o2: fill.targetO2),
          // Oxygen goes in first, while the pressure is low.
          fillGas1: const GasMix(o2: 100),
          fillGas2: const GasMix(o2: 21),
          // Never drawn on: a helium-free target skips the helium source.
          fillGas3: const GasMix(o2: 0, he: 100),
          model: ref.watch(blenderGasModelProvider),
          fillTempC: ref.watch(blenderFillTempProvider),
          settledTempC: ref.watch(blenderSettledTempProvider),
        ),
      ),
    );
  } on BlendException catch (e) {
    return BlenderOutcome(error: e.error, drainToBar: e.drainToBar);
  }
});

final topUpResultProvider =
    Provider<({TopUpResult? result, BlendError? error})>((ref) {
      final fill = ref.watch(topUpFillProvider);
      try {
        return (
          result: computeTopUp(
            TopUpInputs(
              startPressureBar: fill.start.pressureBar,
              start: fill.start.mix,
              endPressureBar: fill.endPressureBar,
              fillGas: fill.fillGas,
              model: ref.watch(blenderGasModelProvider),
              fillTempC: ref.watch(blenderFillTempProvider),
              settledTempC: ref.watch(blenderSettledTempProvider),
            ),
          ),
          error: null,
        );
      } on BlendException catch (e) {
        return (result: null, error: e.error);
      }
    });

final transfillResultProvider =
    Provider<({TransfillResult? result, TransfillError? error})>((ref) {
      final fill = ref.watch(transfillProvider);
      final storageId = fill.storage.cylinder?.equipmentId;
      if (storageId != null &&
          storageId == fill.receiver.cylinder?.equipmentId) {
        return (result: null, error: TransfillError.sameCylinder);
      }
      try {
        return (
          result: computeTransfill(
            TransfillInputs(
              storageLiters: fill.storage.volumeLiters,
              storagePressureBar: fill.storage.pressureBar,
              storageMix: fill.storage.mix,
              receiverLiters: fill.receiver.volumeLiters,
              receiverPressureBar: fill.receiver.pressureBar,
              receiverMix: fill.receiver.mix,
              increaseBar: fill.equalize ? null : fill.increaseBar,
              model: ref.watch(blenderGasModelProvider),
              temperatureC: ref.watch(blenderSettledTempProvider),
            ),
          ),
          error: null,
        );
      } on TransfillException catch (e) {
        return (result: null, error: e.error);
      }
    });

/// Return every calculator of the Gas blender hub to its defaults.
void resetGasBlenderTools(WidgetRef ref) {
  resetGasBlender(ref);
  ref.read(nitroxFillProvider.notifier).state = const NitroxFill();
  ref.read(topUpFillProvider.notifier).state = const TopUpFill();
  ref.read(transfillProvider.notifier).state = const Transfill();
  ref.read(fillCalculatorsEpochProvider.notifier).state++;
}
