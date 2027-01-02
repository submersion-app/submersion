import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_import/domain/entities/health_body_measurement.dart';
import 'package:submersion/features/divers/domain/entities/diver_health_measurement.dart';

class DiverHealthMeasurementRepository {
  DiverHealthMeasurementRepository([AppDatabase? db])
    : _dbOverride = db,
      _sync = SyncRepository(database: db);

  final AppDatabase? _dbOverride;
  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;
  final SyncRepository _sync;
  final _log = LoggerService.forClass(DiverHealthMeasurementRepository);

  Stream<void> watchChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.diverHealthMeasurements));

  Future<List<DiverHealthMeasurement>> getForDiver(String diverId) async {
    final rows =
        await (_db.select(_db.diverHealthMeasurements)
              ..where((t) => t.diverId.equals(diverId))
              ..orderBy([(t) => OrderingTerm.desc(t.measuredAt)]))
            .get();
    return rows.map(_map).toList();
  }

  Future<DiverHealthMeasurement?> latest(
    String diverId,
    HealthBodyMeasurementType type, {
    bool Function(double value)? isPlausible,
  }) async {
    final rows =
        await (_db.select(_db.diverHealthMeasurements)
              ..where(
                (t) =>
                    t.diverId.equals(diverId) &
                    t.measurementType.equals(type.name),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.measuredAt)]))
            .get();
    for (final row in rows) {
      final measurement = _map(row);
      if (isPlausible == null || isPlausible(measurement.value)) {
        return measurement;
      }
    }
    return null;
  }

  Future<void> upsertFromHealth({
    required String diverId,
    required Iterable<HealthBodyMeasurement> measurements,
  }) async {
    final incoming = measurements.toList();
    if (incoming.isEmpty) return;
    try {
      var changed = false;
      await _db.transaction(() async {
        final ids = incoming.map((m) => '$diverId:${m.id}').toSet().toList();
        final existing = await (_db.select(
          _db.diverHealthMeasurements,
        )..where((t) => t.id.isIn(ids))).get();
        final byId = {for (final row in existing) row.id: row};
        final now = DateTime.now().millisecondsSinceEpoch;
        final entries = <DiverHealthMeasurementsCompanion>[];
        final changedIds = <String>[];
        for (final measurement in incoming) {
          final id = '$diverId:${measurement.id}';
          final prior = byId[id];
          if (prior != null && _samePayload(prior, measurement)) continue;
          changed = true;
          entries.add(
            DiverHealthMeasurementsCompanion.insert(
              id: id,
              diverId: diverId,
              measurementType: measurement.type.name,
              value: measurement.value,
              canonicalUnit: measurement.canonicalUnit,
              sourceUnit: measurement.sourceUnit,
              measuredAt: measurement.measuredAt.millisecondsSinceEpoch,
              endedAt: measurement.endedAt.millisecondsSinceEpoch,
              sourceId: measurement.sourceId,
              sourceName: measurement.sourceName,
              sourceDeviceId: measurement.sourceDeviceId,
              deviceModel: Value(measurement.deviceModel),
              sourceKind: Value(measurement.sourceKind),
              createdAt: prior?.createdAt ?? now,
              updatedAt: now,
            ),
          );
          changedIds.add(id);
        }
        if (entries.isEmpty) return;
        await _db.batch((batch) {
          batch.insertAllOnConflictUpdate(_db.diverHealthMeasurements, entries);
        });
        await _sync.markRecordsPending(
          entityType: 'diverHealthMeasurements',
          recordIds: changedIds,
          localUpdatedAt: now,
        );
      });
      if (changed) SyncEventBus.notifyLocalChange();
    } catch (error, stackTrace) {
      _log.error(
        'Failed to save Apple Health body measurements',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  DiverHealthMeasurement _map(DiverHealthMeasurementRow row) =>
      DiverHealthMeasurement(
        id: row.id,
        diverId: row.diverId,
        type: HealthBodyMeasurementType.values.firstWhere(
          (type) => type.name == row.measurementType,
          orElse: () => HealthBodyMeasurementType.bodyMass,
        ),
        value: row.value,
        canonicalUnit: row.canonicalUnit,
        sourceUnit: row.sourceUnit,
        measuredAt: DateTime.fromMillisecondsSinceEpoch(row.measuredAt),
        endedAt: DateTime.fromMillisecondsSinceEpoch(row.endedAt),
        sourceId: row.sourceId,
        sourceName: row.sourceName,
        sourceDeviceId: row.sourceDeviceId,
        deviceModel: row.deviceModel,
        sourceKind: row.sourceKind,
        createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
      );

  bool _samePayload(
    DiverHealthMeasurementRow row,
    HealthBodyMeasurement measurement,
  ) =>
      row.measurementType == measurement.type.name &&
      row.value == measurement.value &&
      row.canonicalUnit == measurement.canonicalUnit &&
      row.sourceUnit == measurement.sourceUnit &&
      row.measuredAt == measurement.measuredAt.millisecondsSinceEpoch &&
      row.endedAt == measurement.endedAt.millisecondsSinceEpoch &&
      row.sourceId == measurement.sourceId &&
      row.sourceName == measurement.sourceName &&
      row.sourceDeviceId == measurement.sourceDeviceId &&
      row.deviceModel == measurement.deviceModel &&
      row.sourceKind == measurement.sourceKind;
}
