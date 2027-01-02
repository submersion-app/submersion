/// Input to a platform-independent dive energy estimator.
class EnergyEstimationInput {
  const EnergyEstimationInput({
    required this.duration,
    required this.bodyWeightKg,
    this.met = MetEnergyEstimator.defaultMet,
  });

  final Duration duration;
  final double? bodyWeightKg;
  final double met;
}

enum EnergyEstimationFailure {
  missingDuration,
  missingBodyWeight,
  invalidInput,
}

class EnergyEstimationResult {
  const EnergyEstimationResult.success({
    required this.activeKilocalories,
    required this.inputs,
    required this.parameters,
  }) : failure = null;

  const EnergyEstimationResult.failure(this.failure)
    : activeKilocalories = null,
      inputs = const {},
      parameters = const {};

  final double? activeKilocalories;
  final EnergyEstimationFailure? failure;
  final Map<String, Object?> inputs;
  final Map<String, Object?> parameters;

  bool get isSuccess => activeKilocalories != null;
}

/// An extensible contract for dive energy methods.
abstract interface class DiveEnergyEstimator {
  String get method;
  String get algorithmVersion;

  EnergyEstimationResult estimate(EnergyEstimationInput input);
}

/// MET-based active-energy estimate.
///
/// Total energy is `MET * 3.5 * kg / 200 * minutes` kcal. Active energy
/// excludes the resting 1-MET component, so the stored value is
/// `(MET - 1) * 3.5 * kg / 200 * minutes` kcal.
class MetEnergyEstimator implements DiveEnergyEstimator {
  const MetEnergyEstimator({this.met = defaultMet});

  /// Within the 5 ± 1 MET that air consumption gave over 959 recreational
  /// dives. See docs/developer/dive-energy.md.
  static const double defaultMet = 5.5;

  final double met;

  @override
  String get method => 'met';

  @override
  String get algorithmVersion => 'met-v1';

  @override
  EnergyEstimationResult estimate(EnergyEstimationInput input) {
    final durationMinutes = input.duration.inSeconds / 60;
    final weight = input.bodyWeightKg;
    final selectedMet = input.met;
    if (durationMinutes <= 0) {
      return const EnergyEstimationResult.failure(
        EnergyEstimationFailure.missingDuration,
      );
    }
    if (weight == null) {
      return const EnergyEstimationResult.failure(
        EnergyEstimationFailure.missingBodyWeight,
      );
    }
    if (!weight.isFinite ||
        !selectedMet.isFinite ||
        weight <= 0 ||
        selectedMet <= 1) {
      return const EnergyEstimationResult.failure(
        EnergyEstimationFailure.invalidInput,
      );
    }

    final activeKilocalories =
        (selectedMet - 1) * 3.5 * weight / 200 * durationMinutes;
    return EnergyEstimationResult.success(
      activeKilocalories: activeKilocalories,
      inputs: {
        'durationSeconds': input.duration.inSeconds,
        'bodyWeightKg': weight,
      },
      parameters: {
        'met': selectedMet,
        'restingMet': 1.0,
        'oxygenMlPerKgPerMinute': 3.5,
        'kcalPerLiterOxygen': 5.0,
      },
    );
  }
}
