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

  /// The workout's own reading of a dive's start and length, so calories
  /// cover exactly the interval they are saved in.
  static const _mapper = DiveWorkoutMapper();

  /// Recalculates only the estimator's candidate. Imported, measured and
  /// manual candidates remain intact and still win resolution.
  ///
  /// When no estimate can be made, an earlier one is deleted: it would keep
  /// standing for a weight or a runtime the dive no longer has.
  Future<DiveEnergyRecord?> recalculate(Dive dive) async {
    final duration = _mapper.measuredLength(dive);
    if (duration == null || dive.diverId == null) return _clear(dive);
    final weight = await _weights.entryAtOrBefore(
      dive.diverId!,
      _mapper.instantReader(dive.entryLocation ?? dive.site?.location)(
        dive.effectiveEntryTime,
      ),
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
    if (!result.isSuccess) return _clear(dive);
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

  Future<DiveEnergyRecord?> _clear(Dive dive) async {
    await _energy.clearEstimate(dive.id, method: _estimator.method);
    return null;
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
