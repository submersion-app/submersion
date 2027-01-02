import 'dart:async';

import 'package:submersion/features/dive_import/data/services/healthkit_service.dart';
import 'package:submersion/features/dive_import/domain/services/health_import_service.dart';
import 'package:submersion/features/divers/data/repositories/diver_health_measurement_repository.dart';

/// Result of one historical Health body-measurement import.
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
/// history. It never writes manual weight entries or deletes omitted rows:
/// [HealthImportService] does not provide positive evidence that an absent
/// sample was deleted rather than unreadable, partial, or on another device.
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
  }) => _HealthBodyMeasurementImportCoordinator.run(diverId, () async {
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
    return HealthBodyMeasurementImportResult(
      measurementCount: measurements.length,
      authoritative: authoritative,
      permissionAmbiguous:
          measurements.isEmpty &&
          permission == HealthPermissionStatus.undetermined,
    );
  });
}

/// Serializes body-measurement reads and writes per diver. Settings
/// history and automatic imports create separate service instances, so the
/// lock must be shared outside the service instance itself.
class _HealthBodyMeasurementImportCoordinator {
  static final Map<String, Future<void>> _tails = {};

  static Future<T> run<T>(String diverId, Future<T> Function() operation) {
    final previous = _tails[diverId] ?? Future<void>.value();
    final current = previous.then((_) => operation());
    final gate = current.then<void>((_) {}, onError: (error, stackTrace) {});
    _tails[diverId] = gate;
    unawaited(
      gate.whenComplete(() {
        if (identical(_tails[diverId], gate)) _tails.remove(diverId);
      }),
    );
    return current;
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
