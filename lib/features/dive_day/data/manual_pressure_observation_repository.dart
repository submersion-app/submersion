import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_day/domain/manual_pressure_observation.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_child_row_repository.dart';

class ManualPressureObservationRepository {
  static const entityType = 'manualPressureObservations';
  final AppDatabase? _dbOverride;
  final SyncRepository _sync;
  final _uuid = const Uuid();

  ManualPressureObservationRepository({AppDatabase? db, SyncRepository? sync})
    : _dbOverride = db,
      _sync = sync ?? SyncRepository(database: db);

  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  Stream<void> watchChanges() => _db
      .tableUpdates(TableUpdateQuery.onTable(_db.manualPressureObservations))
      .map((_) {});

  Future<List<ManualPressureObservation>> getForDay(
    DateTime day, {
    String? diverId,
  }) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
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
    String? draftId,
    String? tankId,
    String? cylinderLabel,
    String? cylinderRole,
    double? expectedOxygen,
    double? expectedHelium,
    String? context,
    DateTime? now,
  }) async {
    if (!pressureBar.isFinite || pressureBar < 0) {
      throw ArgumentError.value(pressureBar, 'pressureBar');
    }
    // Keep the returned identity equal to a later SQLite/sync read.
    DateTime stored(DateTime t) => DateTime.fromMillisecondsSinceEpoch(
      t.millisecondsSinceEpoch,
      isUtc: true,
    );
    final stamp = stored(now ?? DateTime.now());
    if ((draftId == null) != (tankId == null)) {
      throw ArgumentError('Select a draft and its cylinder together');
    }
    final item = await _db.transaction(() async {
      final tank = tankId == null
          ? null
          : await (_db.select(_db.diveTanks)..where(
                  (t) => t.id.equals(tankId) & t.diveId.equals(draftId!),
                ))
                .getSingleOrNull();
      if (draftId != null) {
        if (tank == null ||
            tank.tankRole == TankRole.surfaceSupply.name ||
            (expectedOxygen != null && tank.o2Percent != expectedOxygen) ||
            (expectedHelium != null && tank.hePercent != expectedHelium) ||
            (cylinderRole != null && tank.tankRole != cylinderRole) ||
            diverId == null ||
            (boundary != 'start' && boundary != 'end') ||
            await (_db.select(_db.dives)..where(
                      (d) =>
                          d.id.equals(draftId) &
                          d.diverId.equals(diverId) &
                          d.isDraft,
                    ))
                    .getSingleOrNull() ==
                null) {
          throw StateError('Draft cylinder is no longer available');
        }
      }
      final item = ManualPressureObservation(
        diveId: draftId,
        tankId: tankId,
        gasO2: tank?.o2Percent,
        gasHe: tank?.hePercent,
        id: _uuid.v4(),
        diverId: diverId,
        pressureBar: pressureBar,
        observedAt: stored(observedAt),
        boundary: boundary,
        cylinderLabel: tank?.tankName ?? cylinderLabel,
        cylinderRole: tank?.tankRole ?? cylinderRole,
        context: context ?? '',
        createdAt: stamp,
        updatedAt: stamp,
      );
      await _db.into(_db.manualPressureObservations).insert(_toCompanion(item));
      await _sync.markRecordPending(
        entityType: entityType,
        recordId: item.id,
        localUpdatedAt: stamp.millisecondsSinceEpoch,
      );
      return item;
    });
    SyncEventBus.notifyLocalChange();
    return item;
  }

  /// Recheck the displayed observation and cylinder in the write transaction.
  /// A download, another device, or an edit can win while review is open.
  Future<bool> confirm({
    required ManualPressureObservation reading,
    required String diverId,
    required String diveId,
    required String tankId,
    required String endpoint,
  }) async {
    final start = endpoint == 'start';
    final saved = await _db.transaction(() async {
      final observations = _db.manualPressureObservations;
      final row = await (_db.select(
        observations,
      )..where((o) => o.id.equals(reading.id))).getSingleOrNull();
      if (row == null ||
          row.diverId != diverId ||
          row.assignmentConfirmed ||
          _toDomain(row) != reading ||
          (row.diveId != null && row.diveId != diveId) ||
          (row.tankId != null && row.tankId != tankId) ||
          (row.boundary != null && row.boundary != endpoint) ||
          (!start && endpoint != 'end')) {
        return false;
      }
      final dive =
          await (_db.select(_db.dives)
                ..where((d) => d.id.equals(diveId) & d.diverId.equals(diverId)))
              .getSingleOrNull();
      if (dive == null) return false;
      final tank =
          await (_db.select(_db.diveTanks)
                ..where((t) => t.id.equals(tankId) & t.diveId.equals(diveId)))
              .getSingleOrNull();
      if (tank == null ||
          (row.tankId != null &&
              (row.gasO2 != tank.o2Percent ||
                  row.gasHe != tank.hePercent ||
                  row.cylinderRole != tank.tankRole)) ||
          tank.tankRole == TankRole.surfaceSupply.name ||
          (start ? tank.startPressure : tank.endPressure) != null ||
          (start && (tank.endPressure ?? 0) > row.pressureBar) ||
          (!start &&
              (tank.startPressure ?? double.infinity) < row.pressureBar)) {
        return false;
      }
      final series =
          await (_db.select(_db.tankPressureSeries)
                ..where((t) => t.tankId.equals(tankId))
                ..limit(1))
              .getSingleOrNull();
      if (series != null) return false;
      final changed = await DiveChildRowRepository(database: _db).updateTank(
        tankId,
        start
            ? DiveTanksCompanion(startPressure: Value(row.pressureBar))
            : DiveTanksCompanion(endPressure: Value(row.pressureBar)),
        byDiver: true,
      );
      if (!changed) return false;
      final stamp = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(observations)..where((o) => o.id.equals(row.id))).write(
        ManualPressureObservationsCompanion(
          diveId: Value(diveId),
          tankId: Value(tankId),
          boundary: Value(endpoint),
          assignmentConfirmed: const Value(true),
          updatedAt: Value(stamp),
          cylinderLabel: Value(tank.tankName),
          cylinderRole: Value(tank.tankRole),
          gasO2: Value(tank.o2Percent),
          gasHe: Value(tank.hePercent),
        ),
      );
      await _sync.markRecordPending(
        entityType: entityType,
        recordId: row.id,
        localUpdatedAt: stamp,
      );
      return true;
    });
    if (saved) SyncEventBus.notifyLocalChange();
    return saved;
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
