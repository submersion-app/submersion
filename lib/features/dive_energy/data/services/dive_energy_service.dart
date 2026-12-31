import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_energy/domain/entities/dive_energy_record.dart';
import 'package:submersion/features/dive_energy/domain/services/dive_energy_estimator.dart';
import 'package:submersion/features/divers/data/repositories/diver_weight_entry_repository.dart';
import 'package:submersion/features/dive_import/domain/services/dive_workout_mapper.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Coordinates estimation with the diver's dated weight history.
class DiveEnergyService {
  DiveEnergyService({
    required DiveEnergyRepository energy,
    DiverWeightEntryRepository? weights,
    DiveEnergyEstimator estimator = const MetEnergyEstimator(),
  }) : _energy = energy,
       _weights = weights ?? DiverWeightEntryRepository(),
       _estimator = estimator;

  final DiveEnergyRepository _energy;
  final DiverWeightEntryRepository _weights;
  final DiveEnergyEstimator _estimator;

  /// Recalculates only the estimator's candidate. Imported, measured and
  /// manual candidates remain intact and still win resolution.
  Future<DiveEnergyRecord?> recalculate(Dive dive) async {
    final duration = dive.measuredRuntime;
    if (duration == null || dive.diverId == null) return null;
    final weight = await _weights.entryAtOrBefore(
      dive.diverId!,
      const DiveWorkoutMapper().instantReader(
        dive.entryLocation ?? dive.site?.location,
      )(dive.effectiveEntryTime),
    );
    final configuredMet = _estimator is MetEnergyEstimator
        ? _estimator.met
        : MetEnergyEstimator.defaultMet;
    final result = _estimator.estimate(
      EnergyEstimationInput(
        duration: duration,
        bodyWeightKg: weight?.weightKg,
        met: configuredMet,
      ),
    );
    if (!result.isSuccess) return null;
    await _energy.upsertEstimate(
      diveId: dive.id,
      activeKilocalories: result.activeKilocalories!,
      method: _estimator.method,
      algorithmVersion: _estimator.algorithmVersion,
      inputs: {
        ...result.inputs,
        'weightMeasuredAt': weight?.measuredAt.toIso8601String(),
      },
      parameters: result.parameters,
    );
    return _energy.resolvedForDive(dive.id);
  }

  /// Historical backfill entry point. A missing historical weight is skipped;
  /// a later weight is never used for an earlier dive.
  Future<int> recalculateAll(Iterable<Dive> dives) async {
    var written = 0;
    for (final dive in dives) {
      if (await recalculate(dive) != null) written++;
    }
    return written;
  }
}
