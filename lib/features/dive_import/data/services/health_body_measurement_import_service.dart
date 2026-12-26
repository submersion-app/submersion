import 'package:submersion/features/dive_import/data/services/healthkit_service.dart';
import 'package:submersion/features/dive_import/domain/services/health_import_service.dart';
import 'package:submersion/features/divers/data/repositories/diver_health_measurement_repository.dart';

/// Result of one historical Health body-measurement reconciliation.
class HealthBodyMeasurementImportResult {
  const HealthBodyMeasurementImportResult({
    required this.measurementCount,
    required this.authoritative,
    required this.permissionAmbiguous,
  });

  final int measurementCount;
  final bool authoritative;
  final bool permissionAmbiguous;
}

/// Reads Apple Health body measurements into the platform-independent diver
/// history. It never writes manual weight entries and never treats an empty
/// undetermined read as proof that previously imported rows were deleted.
class HealthBodyMeasurementImportService {
  const HealthBodyMeasurementImportService({
    required HealthImportService health,
    required DiverHealthMeasurementRepository measurements,
  }) : _health = health,
       _measurements = measurements;

  final HealthImportService _health;
  final DiverHealthMeasurementRepository _measurements;

  Future<HealthBodyMeasurementImportResult> run({
    required String diverId,
    required DateTime start,
    required DateTime end,
  }) async {
    final permission = await _health.permissionStatus();
    if (!permission.canAttemptRead) {
      return const HealthBodyMeasurementImportResult(
        measurementCount: 0,
        authoritative: false,
        permissionAmbiguous: false,
      );
    }

    final measurements = await _health.fetchBodyMeasurements(
      start: start,
      end: end,
    );
    final authoritative =
        measurements.isNotEmpty || permission == HealthPermissionStatus.granted;
    if (measurements.isNotEmpty) {
      await _measurements.upsertFromHealth(
        diverId: diverId,
        measurements: measurements,
      );
    }
    if (authoritative) {
      await _measurements.removeMissingSourceRows(
        diverId: diverId,
        start: start,
        end: end,
        retainedIds: {
          for (final measurement in measurements) '$diverId:${measurement.id}',
        },
      );
    }
    return HealthBodyMeasurementImportResult(
      measurementCount: measurements.length,
      authoritative: authoritative,
      permissionAmbiguous:
          measurements.isEmpty &&
          permission == HealthPermissionStatus.undetermined,
    );
  }
}

/// The concrete import service is intentionally kept constructible in one
/// place for callers that only have a HealthKit service.
HealthBodyMeasurementImportService healthBodyMeasurementImporter(
  HealthKitService health,
  DiverHealthMeasurementRepository measurements,
) => HealthBodyMeasurementImportService(
  health: health,
  measurements: measurements,
);
