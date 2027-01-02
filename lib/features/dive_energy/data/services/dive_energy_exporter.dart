import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_energy/data/services/dive_energy_service.dart';
import 'package:submersion/features/dive_energy/domain/entities/dive_energy_record.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Supplies energy to the normal workout export, never a second workout.
class DiveEnergyExporter {
  DiveEnergyExporter(this.repository);
  final DiveEnergyRepository repository;

  /// The calories to save with [dive], whose energy is at [revision].
  ///
  /// Only Submersion's own values: a dive whose energy Health already has is
  /// not exported at all, so an imported one here came with a recording the
  /// dive no longer has.
  Future<double?> resolve(Dive dive, String? revision) async {
    if (revision?.startsWith('weight:') == true) {
      await DiveEnergyService(energy: repository).recalculate(dive);
    }
    final candidate = (await repository.candidatesForDive(dive.id))
        .where(
          (c) =>
              c.provenance == DiveEnergyProvenance.manual ||
              c.provenance == DiveEnergyProvenance.estimated,
        )
        .firstOrNull;
    if (candidate == null) return null;
    // A historical weight may have been removed since the last estimate.
    if (revision?.startsWith('estimate:') == true &&
        candidate.inputs.containsKey('weightMeasuredAt')) {
      await repository.clearEstimate(dive.id);
      return null;
    }
    return candidate.activeKilocalories;
  }
}
