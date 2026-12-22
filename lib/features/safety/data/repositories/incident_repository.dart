import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/safety/domain/entities/incident_changes.dart';

/// Persistence for near-miss incident reports (HLC parent, synced,
/// deliberately untouched by every outbound exporter).
class IncidentRepository {
  db.AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();

  /// Fires on a report's own change and on a check-in's, since whether a
  /// report's check-in link stands follows the check-in (see [_read]).
  Stream<void> watchChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([_db.incidents, _db.equipmentObservations]),
  );

  Future<List<Incident>> getIncidents({String? diverId}) async {
    final query = _db.select(_db.incidents)
      ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]);
    if (diverId != null) {
      query.where((t) => t.diverId.equals(diverId) | t.diverId.isNull());
    }
    return _read(await query.get());
  }

  /// The reports on [diveId]. With [diverId], only that diver's and the
  /// unowned ones, as [getIncidents] scopes them: a shared dive can carry
  /// another profile's private report.
  Future<List<Incident>> getIncidentsForDive(
    String diveId, {
    String? diverId,
  }) async {
    final query = _db.select(_db.incidents)
      ..where((t) => t.diveId.equals(diveId))
      ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]);
    if (diverId != null) {
      query.where((t) => t.diverId.equals(diverId) | t.diverId.isNull());
    }
    return _read(await query.get());
  }

  Future<Incident?> getIncidentById(String id) async {
    final row = await (_db.select(
      _db.incidents,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : (await _read([row])).single;
  }

  /// Files a new report, under [id] when given (the editor's sitting
  /// chooses the id as it opens), else a new one.
  Future<Incident> createIncident({
    String? id,
    required DateTime occurredAt,
    required IncidentCategory category,
    required IncidentSeverity severity,
    required String narrative,
    String? contributingFactors,
    String? lessonsLearned,
    String? diveId,
    String? diverId,
    String? equipmentId,
    String? observationId,
  }) async {
    final incidentId = id ?? _uuid.v4();
    final now = DateTime.now();
    final incident = Incident(
      id: incidentId,
      diverId: diverId,
      diveId: diveId,
      equipmentId: equipmentId,
      observationId: observationId,
      occurredAt: occurredAt,
      category: category,
      severity: severity,
      narrative: narrative,
      contributingFactors: contributingFactors,
      lessonsLearned: lessonsLearned,
      createdAt: now,
      updatedAt: now,
    );
    await _db.into(_db.incidents).insert(_toCompanion(incident));
    await _syncRepository.markRecordPending(
      entityType: 'incidents',
      recordId: incidentId,
      localUpdatedAt: now.millisecondsSinceEpoch,
    );
    SyncEventBus.notifyLocalChange();
    return incident;
  }

  /// Writes only the fields of [changes] given, on the report as stored,
  /// with a new `updatedAt`, staged for sync. What a change leaves alone
  /// keeps its stored value, including a check-in link that does not stand
  /// just now (a read gives it as null; see [_read]). An update by id only:
  /// false, writing nothing, when the report no longer exists, so a report
  /// deleted elsewhere is never brought back.
  ///
  /// With [whileOwnedBy], also false, writing nothing, once the report's
  /// owner is no longer that diver (null: no longer nobody's), checked in
  /// the update itself: a sync can give the report to another diver after
  /// a page read it and checked it was this diver's.
  Future<bool> applyIncidentChanges(
    String id,
    IncidentChanges changes, {
    ({String? diverId})? whileOwnedBy,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final occurredAt = changes.occurredAt;
    final category = changes.category;
    final severity = changes.severity;
    final narrative = changes.narrative;
    final factors = changes.contributingFactors;
    final lessons = changes.lessonsLearned;
    final equipment = changes.equipmentId;
    final dive = changes.diveId;
    final observation = changes.observationId;
    final update = _db.update(_db.incidents)..where((t) => t.id.equals(id));
    if (whileOwnedBy case (:final diverId)) {
      update.where((t) => _ownedBy(t, diverId));
    }
    final written = await update.write(
      db.IncidentsCompanion(
        occurredAt: occurredAt == null
            ? const Value.absent()
            : Value(occurredAt.millisecondsSinceEpoch),
        category: category == null
            ? const Value.absent()
            : Value(category.dbValue),
        severity: severity == null
            ? const Value.absent()
            : Value(severity.dbValue),
        narrative: narrative == null ? const Value.absent() : Value(narrative),
        contributingFactors: factors == null
            ? const Value.absent()
            : Value(factors.value),
        lessonsLearned: lessons == null
            ? const Value.absent()
            : Value(lessons.value),
        equipmentId: equipment == null
            ? const Value.absent()
            : Value(equipment.value),
        diveId: dive == null ? const Value.absent() : Value(dive.value),
        observationId: observation == null
            ? const Value.absent()
            : Value(observation.value),
        updatedAt: Value(now),
      ),
    );
    if (written == 0) return false;
    await _syncRepository.markRecordPending(
      entityType: 'incidents',
      recordId: id,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
    return true;
  }

  /// Every incident that names [equipmentId], newest first (condition
  /// phase 3a; the condition engine's incidentLinked rule reads this).
  Future<List<Incident>> getIncidentsForEquipment(String equipmentId) async {
    final rows =
        await (_db.select(_db.incidents)
              ..where((t) => t.equipmentId.equals(equipmentId))
              ..orderBy([(t) => OrderingTerm.desc(t.occurredAt)]))
            .get();
    return _read(rows);
  }

  /// Clears the gear link on every incident naming [equipmentId] and stages
  /// each. Call it before the item is deleted: ON DELETE SET NULL would clear
  /// the link too, but moves no clock and stages nothing, so a peer would keep
  /// the incident linked to gear that no longer exists. The incident stays.
  /// Its check-in link goes in the same write, since the item's check-ins go
  /// with the item.
  Future<void> unlinkFromDeletedEquipment(
    String equipmentId, {
    DateTime? now,
  }) async {
    final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    await _db.transaction(() async {
      final rows = await (_db.select(
        _db.incidents,
      )..where((t) => t.equipmentId.equals(equipmentId))).get();
      if (rows.isEmpty) return;
      await (_db.update(
        _db.incidents,
      )..where((t) => t.equipmentId.equals(equipmentId))).write(
        db.IncidentsCompanion(
          equipmentId: const Value(null),
          observationId: const Value(null),
          updatedAt: Value(stamp),
        ),
      );
      for (final row in rows) {
        await _syncRepository.markRecordPending(
          entityType: 'incidents',
          recordId: row.id,
          localUpdatedAt: stamp,
        );
      }
    });
  }

  /// Deletes report [id]: its own labelled History entry, as a record
  /// page's Delete is (issue #4527, phase 4), or part of an operation
  /// already running. Answers whether it deleted: false, logging no
  /// tombstone, when there was nothing to delete.
  ///
  /// With [whileOwnedBy], only while the report's owner is still that
  /// diver (null: still nobody's), checked in the delete itself: a sync can
  /// give the report to another diver after a page read it and checked it
  /// was this diver's. A report kept logs no tombstone either.
  Future<bool> deleteIncident(String id, {({String? diverId})? whileOwnedBy}) =>
      ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.deletedRecord,
        body: () async {
          final delete = _db.delete(_db.incidents)
            ..where((t) => t.id.equals(id));
          if (whileOwnedBy case (:final diverId)) {
            delete.where((t) => _ownedBy(t, diverId));
          }
          if (await delete.go() == 0) return false;
          await _syncRepository.logDeletion(
            entityType: 'incidents',
            recordId: id,
          );
          SyncEventBus.notifyLocalChange();
          return true;
        },
      );

  /// Whether a report's stored owner is [diverId] (null: nobody).
  static Expression<bool> _ownedBy(db.$IncidentsTable t, String? diverId) =>
      diverId == null ? t.diverId.isNull() : t.diverId.equals(diverId);

  db.IncidentsCompanion _toCompanion(Incident incident) {
    return db.IncidentsCompanion.insert(
      id: incident.id,
      diverId: Value(incident.diverId),
      diveId: Value(incident.diveId),
      equipmentId: Value(incident.equipmentId),
      observationId: Value(incident.observationId),
      occurredAt: incident.occurredAt.millisecondsSinceEpoch,
      category: incident.category.dbValue,
      severity: incident.severity.dbValue,
      narrative: incident.narrative,
      contributingFactors: Value(incident.contributingFactors),
      lessonsLearned: Value(incident.lessonsLearned),
      createdAt: incident.createdAt.millisecondsSinceEpoch,
      updatedAt: incident.updatedAt.millisecondsSinceEpoch,
    );
  }

  /// [rows] as reports. A report names a check-in only while it is an issue on
  /// the report's item. A device saving such a change clears the link itself,
  /// but a peer below v338 cannot, and two devices can link and resolve at
  /// once. The rule is read here and never written back: a check-in can go OK
  /// and return to an issue between one device's syncs, and a device that had
  /// erased the link would keep it erased while its peers kept it. Read from
  /// the synced rows, every device reaches the same answer (#3062).
  Future<List<Incident>> _read(List<db.Incident> rows) async {
    final standing = rows.any((row) => row.observationId != null)
        ? await _reportsWithStandingLink()
        : const <String>{};
    return [
      for (final row in rows)
        _toDomain(row, linkStands: standing.contains(row.id)),
    ];
  }

  Future<Set<String>> _reportsWithStandingLink() async {
    final rows = await _db.customSelect('''
      SELECT incidents.id AS id FROM incidents
      JOIN equipment_observations
        ON equipment_observations.id = incidents.observation_id
      WHERE equipment_observations.status = 'issue'
        AND equipment_observations.equipment_id = incidents.equipment_id
    ''').get();
    return {for (final row in rows) row.read<String>('id')};
  }

  Incident _toDomain(db.Incident row, {required bool linkStands}) {
    return Incident(
      id: row.id,
      diverId: row.diverId,
      diveId: row.diveId,
      equipmentId: row.equipmentId,
      observationId: linkStands ? row.observationId : null,
      // occurredAt is a timezone-stable wall-clock date (stored as UTC), so it
      // shows the same calendar day on every synced device. Mirror the dive
      // log, which reads its wall-clock timestamps with isUtc: true.
      occurredAt: DateTime.fromMillisecondsSinceEpoch(
        row.occurredAt,
        isUtc: true,
      ),
      category: IncidentCategory.fromDbValue(row.category),
      severity: IncidentSeverity.fromDbValue(row.severity),
      narrative: row.narrative,
      contributingFactors: row.contributingFactors,
      lessonsLearned: row.lessonsLearned,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
    );
  }
}
