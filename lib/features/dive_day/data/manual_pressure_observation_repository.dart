import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_day/domain/manual_pressure_observation.dart';

class ManualPressureObservationRepository {
  static const entityType = 'manualPressureObservations';
  final AppDatabase? _dbOverride;
  final SyncRepository _sync;
  final _uuid = const Uuid();

  ManualPressureObservationRepository({AppDatabase? db, SyncRepository? sync})
    : _dbOverride = db,
      _sync = sync ?? SyncRepository();

  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  Stream<void> watchChanges() => _db
      .tableUpdates(TableUpdateQuery.onTable(_db.manualPressureObservations))
      .map((_) {});

  Future<List<ManualPressureObservation>> getForDay(
    DateTime day, {
    String? diverId,
  }) async {
    final start = DateTime.utc(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    final query = _db.select(_db.manualPressureObservations)
      ..where(
        (t) => t.observedAt.isBetweenValues(
          start.millisecondsSinceEpoch,
          end.millisecondsSinceEpoch - 1,
        ),
      )
      ..orderBy([(t) => OrderingTerm.asc(t.observedAt)]);
    if (diverId != null) query.where((t) => t.diverId.equals(diverId));
    return (await query.get()).map(_toDomain).toList(growable: false);
  }

  Future<ManualPressureObservation> create({
    required double pressureBar,
    required DateTime observedAt,
    String? diverId,
    String? boundary,
    String? cylinderLabel,
    String? cylinderRole,
    String? context,
    DateTime? now,
  }) async {
    final stamp = now ?? DateTime.now().toUtc();
    final item = ManualPressureObservation(
      id: _uuid.v4(),
      diverId: diverId,
      pressureBar: pressureBar,
      observedAt: observedAt,
      boundary: boundary,
      cylinderLabel: cylinderLabel,
      cylinderRole: cylinderRole,
      context: context ?? '',
      createdAt: stamp,
      updatedAt: stamp,
    );
    await _db.transaction(() async {
      await _db.into(_db.manualPressureObservations).insert(_toCompanion(item));
      await _sync.markRecordPending(
        entityType: entityType,
        recordId: item.id,
        localUpdatedAt: stamp.millisecondsSinceEpoch,
      );
    });
    SyncEventBus.notifyLocalChange();
    return item;
  }

  ManualPressureObservationsCompanion _toCompanion(
    ManualPressureObservation item,
  ) => ManualPressureObservationsCompanion.insert(
    id: item.id,
    diverId: Value(item.diverId),
    diveId: Value(item.diveId),
    tankId: Value(item.tankId),
    pressureBar: item.pressureBar,
    observedAt: item.observedAt.millisecondsSinceEpoch,
    boundary: Value(item.boundary),
    cylinderLabel: Value(item.cylinderLabel),
    cylinderRole: Value(item.cylinderRole),
    gasO2: Value(item.gasO2),
    gasHe: Value(item.gasHe),
    context: Value(item.context),
    assignmentConfirmed: Value(item.assignmentConfirmed),
    createdAt: item.createdAt.millisecondsSinceEpoch,
    updatedAt: item.updatedAt.millisecondsSinceEpoch,
  );

  ManualPressureObservation _toDomain(
    ManualPressureObservationRow row,
  ) => ManualPressureObservation(
    id: row.id,
    diverId: row.diverId,
    diveId: row.diveId,
    tankId: row.tankId,
    pressureBar: row.pressureBar,
    observedAt: DateTime.fromMillisecondsSinceEpoch(
      row.observedAt,
      isUtc: true,
    ),
    boundary: row.boundary,
    cylinderLabel: row.cylinderLabel,
    cylinderRole: row.cylinderRole,
    gasO2: row.gasO2,
    gasHe: row.gasHe,
    context: row.context,
    assignmentConfirmed: row.assignmentConfirmed,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt, isUtc: true),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt, isUtc: true),
  );
}
