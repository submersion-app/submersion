import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_import/domain/entities/health_body_measurement.dart';
import 'package:submersion/features/divers/domain/entities/diver_health_measurement.dart';

class DiverHealthMeasurementRepository {
  DiverHealthMeasurementRepository([AppDatabase? db]) : _dbOverride = db;

  final AppDatabase? _dbOverride;
  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;
  final SyncRepository _sync = SyncRepository();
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
    HealthBodyMeasurementType type,
  ) async {
    final rows =
        await (_db.select(_db.diverHealthMeasurements)
              ..where(
                (t) =>
                    t.diverId.equals(diverId) &
                    t.measurementType.equals(type.name),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.measuredAt)])
              ..limit(1))
            .get();
    return rows.isEmpty ? null : _map(rows.single);
  }

  Future<void> upsertFromHealth({
    required String diverId,
    required Iterable<HealthBodyMeasurement> measurements,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final entries = measurements
        .map(
          (measurement) => DiverHealthMeasurementsCompanion.insert(
            id: '$diverId:${measurement.id}',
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
            createdAt: now,
            updatedAt: now,
          ),
        )
        .toList();
    if (entries.isEmpty) return;
    try {
      await _db.batch((batch) {
        batch.insertAllOnConflictUpdate(_db.diverHealthMeasurements, entries);
      });
      for (final entry in entries) {
        await _sync.markRecordPending(
          entityType: 'diverHealthMeasurements',
          recordId: entry.id.value,
          localUpdatedAt: now,
        );
      }
      SyncEventBus.notifyLocalChange();
    } catch (error, stackTrace) {
      _log.error(
        'Failed to save Apple Health body measurements',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Reconciles one source window only after the caller knows the read was
  /// authoritative. Empty or permission-ambiguous reads must not delete local
  /// history.
  Future<void> removeMissingSourceRows({
    required String diverId,
    required DateTime start,
    required DateTime end,
    required Set<String> retainedIds,
  }) async {
    final rows =
        await (_db.select(_db.diverHealthMeasurements)..where(
              (t) =>
                  t.diverId.equals(diverId) &
                  t.sourceKind.equals('appleHealth') &
                  t.measuredAt.isBiggerOrEqualValue(
                    start.millisecondsSinceEpoch,
                  ) &
                  t.measuredAt.isSmallerOrEqualValue(
                    end.millisecondsSinceEpoch,
                  ),
            ))
            .get();
    for (final row in rows) {
      if (retainedIds.contains(row.id)) continue;
      await (_db.delete(
        _db.diverHealthMeasurements,
      )..where((t) => t.id.equals(row.id))).go();
      await _sync.logDeletion(
        entityType: 'diverHealthMeasurements',
        recordId: row.id,
      );
    }
    if (rows.any((row) => !retainedIds.contains(row.id))) {
      SyncEventBus.notifyLocalChange();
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
}
