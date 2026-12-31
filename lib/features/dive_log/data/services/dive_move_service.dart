import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';

/// A linked record which is private to the dive's former owner and therefore
/// needs an explicit decision before a dive can change profiles.
enum DiveMoveConflictKind { site, trip, buddy, tag, diveType, equipment }

enum DiveMoveResolution { keep, remove }

class DiveMoveConflict {
  const DiveMoveConflict({
    required this.kind,
    required this.id,
    required this.name,
  });

  final DiveMoveConflictKind kind;
  final String id;
  final String name;

  String get key => '${kind.name}:$id';
}

class DiveMoveAssessment {
  const DiveMoveAssessment({
    required this.diveIds,
    required this.fromDiverId,
    required this.toDiverId,
    required this.conflicts,
  });

  final List<String> diveIds;
  final String? fromDiverId;
  final String toDiverId;
  final List<DiveMoveConflict> conflicts;

  bool get canMove => fromDiverId != null && fromDiverId != toDiverId;
}

class DiveMoveResult {
  const DiveMoveResult({required this.movedDiveCount});

  final int movedDiveCount;
}

/// Preflights and moves one or more dives between diver profiles.
///
/// The move deliberately changes only the dive owner. Raw sources, profile
/// samples, attachments and other dive-owned history retain their IDs and
/// therefore remain part of the same dive and sync history. Links which are
/// private to the former owner are never guessed: the caller must resolve each
/// one as [DiveMoveResolution.keep] or [DiveMoveResolution.remove].
class DiveMoveService {
  DiveMoveService({AppDatabase? database})
    : _db = database ?? DatabaseService.instance.database;

  final AppDatabase _db;
  final SyncRepository _sync = SyncRepository();
  static const _uuid = Uuid();

  Future<DiveMoveAssessment> assess({
    required List<String> diveIds,
    required String toDiverId,
  }) async {
    final ids = diveIds.toSet().toList(growable: false);
    if (ids.isEmpty) {
      return DiveMoveAssessment(
        diveIds: ids,
        fromDiverId: null,
        toDiverId: toDiverId,
        conflicts: const [],
      );
    }
    final marks = List.filled(ids.length, '?').join(', ');
    final vars = [for (final id in ids) Variable.withString(id)];
    final rows = await _db
        .customSelect(
          'SELECT id, diver_id FROM dives WHERE id IN ($marks)',
          variables: vars,
        )
        .get();
    final owners = rows.map((r) => r.readNullable<String>('diver_id')).toSet();
    if (owners.length != 1 || owners.first == null) {
      return DiveMoveAssessment(
        diveIds: ids,
        fromDiverId: owners.length == 1 ? owners.first : null,
        toDiverId: toDiverId,
        conflicts: const [],
      );
    }
    final from = owners.first!;
    final conflicts = <DiveMoveConflict>[];

    Future<void> add(String sql, DiveMoveConflictKind kind) async {
      final result = await _db
          .customSelect(sql, variables: [...vars, Variable.withString(from)])
          .get();
      for (final row in result) {
        conflicts.add(
          DiveMoveConflict(
            kind: kind,
            id: row.read<String>('id'),
            name: row.read<String>('name'),
          ),
        );
      }
    }

    await add(
      'SELECT DISTINCT s.id, s.name FROM dive_sites s JOIN dives d ON d.site_id=s.id '
      'WHERE d.id IN ($marks) AND s.diver_id=? AND s.is_shared=0',
      DiveMoveConflictKind.site,
    );
    await add(
      'SELECT DISTINCT t.id, t.name FROM trips t JOIN dives d ON d.trip_id=t.id '
      'WHERE d.id IN ($marks) AND t.diver_id=? AND t.is_shared=0',
      DiveMoveConflictKind.trip,
    );
    await add(
      'SELECT DISTINCT b.id, b.name FROM buddies b JOIN dive_buddies l ON l.buddy_id=b.id '
      'WHERE l.dive_id IN ($marks) AND b.diver_id=?',
      DiveMoveConflictKind.buddy,
    );
    await add(
      'SELECT DISTINCT t.id, t.name FROM tags t JOIN dive_tags l ON l.tag_id=t.id '
      'WHERE l.dive_id IN ($marks) AND t.diver_id=?',
      DiveMoveConflictKind.tag,
    );
    await add(
      'SELECT DISTINCT t.id, t.name FROM dive_types t JOIN dive_dive_types l ON l.dive_type_id=t.id '
      'WHERE l.dive_id IN ($marks) AND t.diver_id=? AND t.is_built_in=0',
      DiveMoveConflictKind.diveType,
    );
    final equipment = await _db
        .customSelect(
          'SELECT DISTINCT e.id, e.name FROM equipment e '
          'JOIN (SELECT dive_id, equipment_id FROM dive_equipment WHERE dive_id IN ($marks) '
          'UNION SELECT dive_id, equipment_id FROM dive_tanks WHERE dive_id IN ($marks)) l '
          'ON l.equipment_id=e.id '
          'WHERE e.diver_id=? AND NOT EXISTS '
          '(SELECT 1 FROM equipment_shares s WHERE s.equipment_id=e.id AND s.diver_id=?)',
          variables: [
            ...vars,
            ...vars,
            Variable.withString(from),
            Variable.withString(toDiverId),
          ],
        )
        .get();
    for (final row in equipment) {
      conflicts.add(
        DiveMoveConflict(
          kind: DiveMoveConflictKind.equipment,
          id: row.read<String>('id'),
          name: row.read<String>('name'),
        ),
      );
    }
    return DiveMoveAssessment(
      diveIds: ids,
      fromDiverId: from,
      toDiverId: toDiverId,
      conflicts: conflicts,
    );
  }

  Future<DiveMoveResult> move({
    required DiveMoveAssessment assessment,
    required Map<String, DiveMoveResolution> resolutions,
  }) => ChangeLogScope.bulk(
    _db,
    label: ChangeLogLabels.bulkEdit,
    body: () => _move(assessment, resolutions),
  );

  Future<DiveMoveResult> _move(
    DiveMoveAssessment assessment,
    Map<String, DiveMoveResolution> resolutions,
  ) async {
    final from = assessment.fromDiverId;
    if (!assessment.canMove || from == null) {
      return const DiveMoveResult(movedDiveCount: 0);
    }
    for (final conflict in assessment.conflicts) {
      if (!resolutions.containsKey(conflict.key)) {
        throw ArgumentError('Missing resolution for ${conflict.key}');
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      final marks = List.filled(assessment.diveIds.length, '?').join(', ');
      final diveVars = [
        for (final id in assessment.diveIds) Variable.withString(id),
        Variable.withString(from),
      ];
      final current = await _db
          .customSelect(
            'SELECT COUNT(*) AS n FROM dives WHERE id IN ($marks) AND diver_id=?',
            variables: diveVars,
          )
          .getSingle();
      if (current.read<int>('n') != assessment.diveIds.length) {
        throw StateError(
          'The selected dives changed owner while they were being moved',
        );
      }
      for (final conflict in assessment.conflicts) {
        final keep = resolutions[conflict.key] == DiveMoveResolution.keep;
        switch (conflict.kind) {
          case DiveMoveConflictKind.site:
            if (keep) {
              await _transfer(
                'dive_sites',
                conflict.id,
                from,
                assessment.toDiverId,
                now,
              );
            } else {
              await _clearLink(
                'dives',
                'site_id',
                conflict.id,
                assessment.diveIds,
              );
            }
          case DiveMoveConflictKind.trip:
            if (keep) {
              await _transfer(
                'trips',
                conflict.id,
                from,
                assessment.toDiverId,
                now,
              );
            } else {
              await _clearLink(
                'dives',
                'trip_id',
                conflict.id,
                assessment.diveIds,
              );
            }
          case DiveMoveConflictKind.buddy:
            if (keep) {
              await _transfer(
                'buddies',
                conflict.id,
                from,
                assessment.toDiverId,
                now,
              );
            } else {
              await _deleteLink(
                'dive_buddies',
                'buddy_id',
                conflict.id,
                assessment.diveIds,
              );
            }
          case DiveMoveConflictKind.tag:
            if (keep) {
              await _transfer(
                'tags',
                conflict.id,
                from,
                assessment.toDiverId,
                now,
              );
            } else {
              await _deleteLink(
                'dive_tags',
                'tag_id',
                conflict.id,
                assessment.diveIds,
              );
            }
          case DiveMoveConflictKind.diveType:
            if (keep) {
              await _transfer(
                'dive_types',
                conflict.id,
                from,
                assessment.toDiverId,
                now,
              );
            } else {
              await _deleteLink(
                'dive_dive_types',
                'dive_type_id',
                conflict.id,
                assessment.diveIds,
              );
            }
          case DiveMoveConflictKind.equipment:
            if (keep) {
              final shareId = _uuid.v4();
              await _db.customStatement(
                'INSERT INTO equipment_shares (id, equipment_id, diver_id, created_at) '
                'SELECT ?, ?, ?, ? WHERE NOT EXISTS '
                '(SELECT 1 FROM equipment_shares WHERE equipment_id=? AND diver_id=?)',
                [
                  shareId,
                  conflict.id,
                  assessment.toDiverId,
                  now,
                  conflict.id,
                  assessment.toDiverId,
                ],
              );
              await _sync.markRecordPending(
                entityType: 'equipmentShares',
                recordId: shareId,
                localUpdatedAt: now,
              );
            } else {
              await _deleteLink(
                'dive_equipment',
                'equipment_id',
                conflict.id,
                assessment.diveIds,
              );
              final hlc = await _sync.issueRowClock();
              await _db.customStatement(
                'UPDATE dive_tanks SET equipment_id=NULL, '
                'regulator_equipment_id=NULL, hlc=? '
                'WHERE equipment_id=? AND dive_id IN ($marks)',
                [hlc, conflict.id, ...assessment.diveIds],
              );
            }
        }
      }
      await _db.customStatement(
        'UPDATE dives SET diver_id=?, updated_at=? WHERE id IN ($marks)',
        [assessment.toDiverId, now, ...assessment.diveIds],
      );
      for (final id in assessment.diveIds) {
        await _sync.markRecordPending(
          entityType: 'dives',
          recordId: id,
          localUpdatedAt: now,
        );
      }
      await _renumber(from, now);
      await _renumber(assessment.toDiverId, now);
    });
    SyncEventBus.notifyLocalChange();
    return DiveMoveResult(movedDiveCount: assessment.diveIds.length);
  }

  Future<void> _transfer(
    String table,
    String id,
    String from,
    String to,
    int now,
  ) async {
    final changed = await _db.customUpdate(
      'UPDATE $table SET diver_id=?, updated_at=? WHERE id=? AND diver_id=?',
      variables: [
        Variable.withString(to),
        Variable.withInt(now),
        Variable.withString(id),
        Variable.withString(from),
      ],
    );
    if (changed != 1) {
      throw StateError('Owned $table record disappeared during move');
    }
    final entityType = switch (table) {
      'dive_sites' => 'diveSites',
      'dive_types' => 'diveTypes',
      _ => table,
    };
    await _sync.markRecordPending(
      entityType: entityType,
      recordId: id,
      localUpdatedAt: now,
    );
  }

  Future<void> _clearLink(
    String table,
    String column,
    String id,
    List<String> dives,
  ) async {
    final marks = List.filled(dives.length, '?').join(', ');
    await _db.customStatement(
      'UPDATE $table SET $column=NULL WHERE $column=? AND id IN ($marks)',
      [id, ...dives],
    );
  }

  Future<void> _deleteLink(
    String table,
    String column,
    String id,
    List<String> dives,
  ) async {
    final marks = List.filled(dives.length, '?').join(', ');
    await _db.customStatement(
      'DELETE FROM $table WHERE $column=? AND dive_id IN ($marks)',
      [id, ...dives],
    );
  }

  Future<void> _renumber(String diverId, int now) async {
    final rows = await _db
        .customSelect(
          'SELECT id FROM dives WHERE diver_id=? AND is_planned=0 AND is_draft=0 '
          'ORDER BY entry_time ASC, dive_date_time ASC, id ASC',
          variables: [Variable.withString(diverId)],
        )
        .get();
    var number = 1;
    for (final row in rows) {
      final id = row.read<String>('id');
      await _db.customStatement(
        'UPDATE dives SET dive_number=?, updated_at=? WHERE id=?',
        [number++, now, id],
      );
      await _sync.markRecordPending(
        entityType: 'dives',
        recordId: id,
        localUpdatedAt: now,
      );
    }
  }
}
