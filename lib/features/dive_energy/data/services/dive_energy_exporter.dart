import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_energy/data/services/dive_energy_service.dart';
import 'package:submersion/features/dive_energy/domain/entities/dive_energy_record.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Supplies energy to the normal workout export, never a second workout.
class DiveEnergyExporter {
  DiveEnergyExporter(this.repository);
  final DiveEnergyRepository repository;

  Future<double?> resolve(Dive dive, String? revision) async {
    final candidate = revision?.startsWith('weight:') == true
        ? await DiveEnergyService(energy: repository).recalculate(dive)
        : await repository.resolvedForDive(dive.id);
    if (candidate == null ||
        candidate.provenance == DiveEnergyProvenance.imported ||
        candidate.provenance == DiveEnergyProvenance.measured) {
      return null;
    }
    // A historical weight may have been removed since the last estimate.
    if (revision?.startsWith('estimate:') == true &&
        candidate.inputs.containsKey('weightMeasuredAt')) {
      await repository.clearEstimate(dive.id);
      return null;
    }
    return candidate.activeKilocalories;
  }
}
