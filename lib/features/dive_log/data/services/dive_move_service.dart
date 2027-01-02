import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/domain/entities/tank_extra_regulators.dart';
import 'package:submersion/features/equipment/data/repositories/tank_regulator_sql.dart';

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
          'UNION SELECT dive_id, equipment_id FROM dive_tanks WHERE dive_id IN ($marks) '
          'UNION SELECT dive_id, regulator_equipment_id FROM dive_tanks WHERE dive_id IN ($marks) '
          'UNION SELECT dive_id, equipment_id FROM ('
          'SELECT dive_id, regulator_id AS equipment_id FROM ($tankExtraRegulatorRowsSql) '
          'WHERE dive_id IN ($marks)'
          ')) l '
          'ON l.equipment_id=e.id '
          'WHERE e.diver_id=? AND NOT EXISTS '
          '(SELECT 1 FROM equipment_shares s WHERE s.equipment_id=e.id AND s.diver_id=?)',
          variables: [
            ...vars,
            ...vars,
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
              await _transferOrClone(
                'dive_sites',
                conflict.id,
                from,
                assessment.toDiverId,
                now,
                'site_id',
                'dives',
                assessment.diveIds,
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
              await _transferOrClone(
                'trips',
                conflict.id,
                from,
                assessment.toDiverId,
                now,
                'trip_id',
                'dives',
                assessment.diveIds,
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
              await _transferOrClone(
                'buddies',
                conflict.id,
                from,
                assessment.toDiverId,
                now,
                'buddy_id',
                'dive_buddies',
                assessment.diveIds,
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
              await _transferOrClone(
                'tags',
                conflict.id,
                from,
                assessment.toDiverId,
                now,
                'tag_id',
                'dive_tags',
                assessment.diveIds,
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
              await _transferOrClone(
                'dive_types',
                conflict.id,
                from,
                assessment.toDiverId,
                now,
                'dive_type_id',
                'dive_dive_types',
                assessment.diveIds,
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
              await _removeEquipmentLinks(
                'dive_equipment',
                'equipment_id',
                conflict.id,
                assessment.diveIds,
              );
              await _removeTankEquipmentLinks(
                conflict.id,
                assessment.diveIds,
                now,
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

  Future<void> _transferOrClone(
    String table,
    String id,
    String from,
    String to,
    int now,
    String linkColumn,
    String linkTable,
    List<String> dives,
  ) async {
    final marks = List.filled(dives.length, '?').join(', ');
    final external = await _db
        .customSelect(
          linkTable == 'dives'
              ? 'SELECT 1 FROM $linkTable WHERE $linkColumn=? AND id NOT IN ($marks) LIMIT 1'
              : 'SELECT 1 FROM $linkTable WHERE $linkColumn=? AND dive_id NOT IN ($marks) LIMIT 1',
          variables: [
            Variable.withString(id),
            ...dives.map(Variable.withString),
          ],
        )
        .get();
    if (external.isEmpty) {
      await _transfer(table, id, from, to, now);
      return;
    }

    final copyId = _uuid.v4();
    await _cloneRow(table, id, copyId, ownerId: to, now: now);
    if (linkTable == 'dives') {
      await _db.customStatement(
        'UPDATE dives SET $linkColumn=? WHERE $linkColumn=? AND id IN ($marks)',
        [copyId, id, ...dives],
      );
      return;
    }
    final rows = await _db
        .customSelect(
          'SELECT id FROM $linkTable WHERE $linkColumn=? AND dive_id IN ($marks)',
          variables: [
            Variable.withString(id),
            ...dives.map(Variable.withString),
          ],
        )
        .get();
    for (final row in rows) {
      final oldLinkId = row.read<String>('id');
      final newLinkId = _uuid.v4();
      final old = await _db
          .customSelect(
            'SELECT * FROM $linkTable WHERE id=?',
            variables: [Variable.withString(oldLinkId)],
          )
          .getSingle();
      await _db.customStatement('DELETE FROM $linkTable WHERE id=?', [
        oldLinkId,
      ]);
      switch (linkTable) {
        case 'dive_buddies':
          await _db.customStatement(
            'INSERT INTO dive_buddies (id, dive_id, buddy_id, role, created_at, hlc) VALUES (?, ?, ?, ?, ?, ?)',
            [
              newLinkId,
              old.read<String>('dive_id'),
              copyId,
              old.read<String>('role'),
              old.read<int>('created_at'),
              old.readNullable<String>('hlc'),
            ],
          );
        case 'dive_tags':
          await _db.customStatement(
            'INSERT INTO dive_tags (id, dive_id, tag_id, created_at, hlc) VALUES (?, ?, ?, ?, ?)',
            [
              newLinkId,
              old.read<String>('dive_id'),
              copyId,
              old.read<int>('created_at'),
              old.readNullable<String>('hlc'),
            ],
          );
        case 'dive_dive_types':
          await _db.customStatement(
            'INSERT INTO dive_dive_types (id, dive_id, dive_type_id, created_at, hlc) VALUES (?, ?, ?, ?, ?)',
            [
              newLinkId,
              old.read<String>('dive_id'),
              copyId,
              old.read<int>('created_at'),
              old.readNullable<String>('hlc'),
            ],
          );
      }
      await _sync.logDeletion(
        entityType: _entityType(linkTable),
        recordId: oldLinkId,
      );
      await _sync.markRecordPending(
        entityType: _entityType(linkTable),
        recordId: newLinkId,
        localUpdatedAt: now,
      );
    }
    await _sync.markRecordPending(
      entityType: _entityType(table),
      recordId: copyId,
      localUpdatedAt: now,
    );
  }

  Future<void> _cloneRow(
    String table,
    String sourceId,
    String newId, {
    String? ownerId,
    int? now,
  }) async {
    final columns = await _db.customSelect('PRAGMA table_info($table)').get();
    final names = columns.map((r) => r.read<String>('name')).toList();
    final expressions = [
      for (final name in names)
        name == 'id'
            ? '?'
            : name == 'diver_id' && ownerId != null
            ? '?'
            : name == 'updated_at' && now != null
            ? '?'
            : name,
    ];
    final vars = <Object?>[newId];
    if (ownerId != null) vars.add(ownerId);
    if (now != null) vars.add(now);
    vars.add(sourceId);
    await _db.customStatement(
      'INSERT INTO $table (${names.join(', ')}) SELECT ${expressions.join(', ')} FROM $table WHERE id=?',
      vars,
    );
  }

  String _entityType(String table) => switch (table) {
    'dive_buddies' => 'diveBuddies',
    'dive_tags' => 'diveTags',
    'dive_dive_types' => 'diveDiveTypes',
    'dive_equipment' => 'diveEquipment',
    _ => table,
  };

  Future<void> _removeEquipmentLinks(
    String table,
    String column,
    String id,
    List<String> dives,
  ) async {
    final marks = List.filled(dives.length, '?').join(', ');
    final rows = await _db
        .customSelect(
          'SELECT dive_id, equipment_id FROM $table WHERE $column=? AND dive_id IN ($marks)',
          variables: [
            Variable.withString(id),
            ...dives.map(Variable.withString),
          ],
        )
        .get();
    await _db.customStatement(
      'DELETE FROM $table WHERE $column=? AND dive_id IN ($marks)',
      [id, ...dives],
    );
    for (final row in rows) {
      await _sync.logDeletion(
        entityType: 'diveEquipment',
        recordId:
            '${row.read<String>('dive_id')}|${row.read<String>('equipment_id')}',
      );
    }
  }

  Future<void> _removeTankEquipmentLinks(
    String equipmentId,
    List<String> dives,
    int now,
  ) async {
    final marks = List.filled(dives.length, '?').join(', ');
    final rows = await _db
        .customSelect(
          'SELECT id, equipment_id, regulator_equipment_id, extra_regulator_ids FROM dive_tanks '
          'WHERE dive_id IN ($marks) AND (equipment_id=? OR regulator_equipment_id=? OR '
          'EXISTS (SELECT 1 FROM json_each(CASE WHEN json_valid(extra_regulator_ids) AND '
          "json_type(extra_regulator_ids)='array' THEN extra_regulator_ids END) WHERE value=?))",
          variables: [
            ...dives.map(Variable.withString),
            Variable.withString(equipmentId),
            Variable.withString(equipmentId),
            Variable.withString(equipmentId),
          ],
        )
        .get();
    for (final row in rows) {
      final extras = decodeExtraRegulatorIds(
        row.readNullable<String>('extra_regulator_ids'),
      );
      final regs = normalizeTankRegulators(
        row.readNullable<String>('regulator_equipment_id') == equipmentId
            ? null
            : row.readNullable<String>('regulator_equipment_id'),
        extras.where((id) => id != equipmentId),
      );
      final clock = await _sync.issueRowClock();
      await _db.customStatement(
        'UPDATE dive_tanks SET equipment_id=CASE WHEN equipment_id=? THEN NULL ELSE equipment_id END, '
        'regulator_equipment_id=?, extra_regulator_ids=?, hlc=? WHERE id=?',
        [
          equipmentId,
          regs.first,
          encodeExtraRegulatorIds(regs.extras),
          clock,
          row.read<String>('id'),
        ],
      );
      await _sync.markRecordPending(
        entityType: 'diveTanks',
        recordId: row.read<String>('id'),
        localUpdatedAt: now,
      );
    }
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
