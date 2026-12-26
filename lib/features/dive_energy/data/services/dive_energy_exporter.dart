import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_energy/domain/entities/dive_energy_record.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Platform seam for writing a workout without making the estimator depend on
/// HealthKit or any other health API.
abstract interface class DiveEnergyExportSink {
  Future<String?> writeDiveEnergyWorkout({
    required DateTime start,
    required DateTime end,
    required double activeKilocalories,
  });

  Future<bool> deleteOwnedDiveEnergyWorkout(String uuid);
}

enum DiveEnergyExportStatus {
  exported,
  alreadyCurrent,
  skippedExternal,
  skippedMissing,
}

class DiveEnergyExportResult {
  const DiveEnergyExportResult(this.status, {this.externalRecordId});

  final DiveEnergyExportStatus status;
  final String? externalRecordId;
}

/// Reconciles Submersion-owned HealthKit workouts.
class DiveEnergyExporter {
  DiveEnergyExporter({
    required DiveEnergyRepository energy,
    required DiveEnergyExportSink sink,
  }) : _energy = energy,
       _sink = sink;

  final DiveEnergyRepository _energy;
  final DiveEnergyExportSink _sink;

  Future<DiveEnergyExportResult> export(Dive dive) async {
    final candidates = await _energy.candidatesForDive(dive.id);
    final resolved = await _energy.resolvedForDive(dive.id);
    if (resolved == null) {
      return const DiveEnergyExportResult(
        DiveEnergyExportStatus.skippedMissing,
      );
    }

    // A dive imported from Apple Health already has an external workout. Do
    // not add a second workout or modify the record owned by that app.
    if (dive.importSource == 'appleWatch' ||
        candidates.any(
          (candidate) =>
              candidate.provenance == DiveEnergyProvenance.imported ||
              candidate.provenance == DiveEnergyProvenance.measured,
        )) {
      return const DiveEnergyExportResult(
        DiveEnergyExportStatus.skippedExternal,
      );
    }

    final fingerprint = _fingerprint(resolved);
    final previous = await _energy.exportedFingerprint(dive.id);
    if (previous == fingerprint) {
      return DiveEnergyExportResult(
        DiveEnergyExportStatus.alreadyCurrent,
        externalRecordId: await _energy.exportedExternalRecordId(dive.id),
      );
    }

    final previousId = await _energy.exportedExternalRecordId(dive.id);
    final start = dive.effectiveEntryTime;
    final duration = dive.effectiveRuntime;
    if (duration == null || duration <= Duration.zero) {
      return const DiveEnergyExportResult(
        DiveEnergyExportStatus.skippedMissing,
      );
    }
    final externalId = await _sink.writeDiveEnergyWorkout(
      start: start,
      end: start.add(duration),
      activeKilocalories: resolved.activeKilocalories,
    );
    if (externalId == null) {
      return const DiveEnergyExportResult(
        DiveEnergyExportStatus.skippedMissing,
      );
    }
    // Write first so a transient HealthKit failure never deletes the last
    // successful export. Only the UUID returned by this app is eligible for
    // cleanup.
    if (previousId != null && previousId != externalId) {
      await _sink.deleteOwnedDiveEnergyWorkout(previousId);
    }
    await _energy.recordExport(
      diveId: dive.id,
      fingerprint: fingerprint,
      activeKilocalories: resolved.activeKilocalories,
      externalRecordId: externalId,
    );
    return DiveEnergyExportResult(
      DiveEnergyExportStatus.exported,
      externalRecordId: externalId,
    );
  }

  String _fingerprint(DiveEnergyRecord record) => [
    record.provenance.name,
    record.method,
    record.algorithmVersion,
    record.activeKilocalories.toStringAsFixed(4),
  ].join('|');
}
