import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/courses/data/repositories/course_requirement_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';

/// A dive plan's or a saved dive series' link to a dive, as it stood when
/// read: `dive_plans.source_dive_id` and `linked_dive_id`, and
/// `dive_plan_series.followed_dive_id`.
typedef PlanDiveLink = ({
  String table,
  String entityType,
  String id,
  String column,
  String diveId,
});

/// Keeps the course requirement credits and the plan links of the dives a
/// combine or consolidation folds with the dive it leaves standing, and
/// puts them back on undo.
///
/// A credit (`course_requirement_dives`) cascades with its dive and leaves
/// no tombstone, and the plan links are cleared by the delete
/// (`clearPlanLinksToDives`), so a folded dive's credits and plans were
/// lost where its courses, routes and other links follow it (#3918).
class DiveFoldCredits {
  DiveFoldCredits(this._db, this._sync);

  final AppDatabase _db;
  final SyncRepository _sync;

  static const _planColumns = [
    ('dive_plans', 'divePlans', 'source_dive_id'),
    ('dive_plans', 'divePlans', 'linked_dive_id'),
    ('dive_plan_series', 'divePlanSeries', 'followed_dive_id'),
  ];

  TableInfo _planTable(String table) =>
      table == 'dive_plans' ? _db.divePlans : _db.divePlanSeries;

  /// Every course requirement credit of [diveIds].
  Future<List<CourseRequirementDiveRow>> readCredits(
    List<String> diveIds,
  ) async => [
    for (final chunk in seriesIdChunks(diveIds.toSet().toList()))
      ...await (_db.select(
        _db.courseRequirementDives,
      )..where((t) => t.diveId.isIn(chunk))).get(),
  ];

  /// Every plan link to [diveIds].
  Future<List<PlanDiveLink>> readPlanLinks(List<String> diveIds) async {
    final links = <PlanDiveLink>[];
    for (final (table, entityType, column) in _planColumns) {
      for (final chunk in seriesIdChunks(diveIds.toSet().toList())) {
        final rows = await _db
            .customSelect(
              'SELECT id, $column AS dive_id FROM $table WHERE $column IN '
              '(${List.filled(chunk.length, '?').join(', ')})',
              variables: [for (final id in chunk) Variable.withString(id)],
              readsFrom: {_planTable(table)},
            )
            .get();
        links.addAll([
          for (final r in rows)
            (
              table: table,
              entityType: entityType,
              id: r.read<String>('id'),
              column: column,
              diveId: r.read<String>('dive_id'),
            ),
        ]);
      }
    }
    return links;
  }

  /// Moves the credits and plan links of [fromDiveIds] onto [toDiveId].
  /// Call this before those dives are deleted. [fromDiveIds] is in order of
  /// precedence: a dive credits one requirement of a course, so the first
  /// credit for a course [toDiveId] does not credit yet moves and the rest
  /// go.
  Future<void> move({
    required List<String> fromDiveIds,
    required String toDiveId,
    required int now,
  }) async {
    final from = [
      for (final id in fromDiveIds)
        if (id != toDiveId) id,
    ];
    if (from.isEmpty) return;
    await _moveCredits(from, toDiveId, now);
    await _movePlanLinks(from, toDiveId, now);
  }

  /// The ids of [rows], the credits of the dives [from] folds, that a fold
  /// moves onto a dive holding [kept]: in [from]'s order of precedence, then
  /// oldest first, the first credit for a course the dive does not credit
  /// yet. The rest go. [move] writes this, and [restore] reads it again to
  /// tell a credit the fold moved from one it dropped.
  static Set<String> _plannedMoves(
    List<CourseRequirementDiveRow> rows,
    List<CourseRequirementDiveRow> kept,
    List<String> from,
    Map<String, String> courseOf,
  ) {
    final ordered = [...rows]
      ..sort((a, b) {
        final byDive = from.indexOf(a.diveId).compareTo(from.indexOf(b.diveId));
        return byDive != 0 ? byDive : a.createdAt.compareTo(b.createdAt);
      });
    final credited = {for (final r in kept) courseOf[r.requirementId]};
    return {
      for (final row in ordered)
        if (credited.add(courseOf[row.requirementId])) row.id,
    };
  }

  Future<void> _moveCredits(List<String> from, String toDiveId, int now) async {
    final rows = await readCredits(from);
    if (rows.isEmpty) return;
    final kept = await readCredits([toDiveId]);
    final courseOf = await coursesOf({
      for (final r in [...rows, ...kept]) r.requirementId,
    });
    final moved = _plannedMoves(rows, kept, from, courseOf);
    for (final row in rows) {
      if (moved.contains(row.id)) {
        final id = CourseRequirementRepository.linkIdFor(
          row.requirementId,
          toDiveId,
        );
        await _db
            .into(_db.courseRequirementDives)
            .insert(
              row
                  .toCompanion(false)
                  .copyWith(id: Value(id), diveId: Value(toDiveId)),
              mode: InsertMode.insertOrReplace,
            );
        // Ids are deterministic: an earlier undo may have tombstoned this
        // one, and the tombstone would ride along and delete it on peers.
        await _sync.removeDeletion(
          entityType: 'courseRequirementDives',
          recordId: id,
        );
        await _sync.markRecordPending(
          entityType: 'courseRequirementDives',
          recordId: id,
          localUpdatedAt: now,
        );
      }
      // Removed with a tombstone: the dive delete's cascade logs none.
      await (_db.delete(
        _db.courseRequirementDives,
      )..where((t) => t.id.equals(row.id))).go();
      await _sync.logDeletion(
        entityType: 'courseRequirementDives',
        recordId: row.id,
      );
    }
  }

  /// The course of each of [requirementIds] that still exists. A fold's
  /// snapshot records it for its credits, so its undo tells the credits the
  /// fold moved from those it dropped by the courses they had then.
  Future<Map<String, String>> coursesOf(Set<String> requirementIds) async {
    final out = <String, String>{};
    for (final chunk in seriesIdChunks(requirementIds.toList())) {
      for (final r in await (_db.select(
        _db.courseRequirements,
      )..where((t) => t.id.isIn(chunk))).get()) {
        out[r.id] = r.courseId;
      }
    }
    return out;
  }

  Future<void> _movePlanLinks(
    List<String> from,
    String toDiveId,
    int now,
  ) async {
    final marked = <(String, String)>{};
    for (final link in await readPlanLinks(from)) {
      await _db.customUpdate(
        'UPDATE ${link.table} SET ${link.column} = ?, updated_at = ? '
        'WHERE id = ?',
        variables: [
          Variable.withString(toDiveId),
          Variable.withInt(now),
          Variable.withString(link.id),
        ],
        updates: {_planTable(link.table)},
      );
      if (marked.add((link.entityType, link.id))) {
        await _sync.markRecordPending(
          entityType: link.entityType,
          recordId: link.id,
          localUpdatedAt: now,
        );
      }
    }
  }

  /// Puts [credits] and [planLinks], read before a fold onto [keptDiveId],
  /// back on their own dives, which must exist again. [foldOrder] is the
  /// order of precedence the fold moved the credits in, and [creditCourses]
  /// the course of each of [credits]' requirements when the fold ran: a
  /// requirement deleted or moved since must not change which credits the
  /// fold is taken to have moved, or one it dropped would not come back.
  ///
  /// A credit the fold moved goes back only while the one it made on
  /// [keptDiveId] still stands in [keptCreditsBefore], the kept dive's
  /// credits as they were before the undo touched it: one the diver removed
  /// since, or pointed at another dive, stays as they left it. A credit the
  /// fold dropped, its course already credited, comes back. When the kept
  /// dive survives the undo ([keptDiveSurvives], a consolidation's target,
  /// whose REPLACE cascades its credits away), its credits come back as
  /// they were before the undo, less the fold's. A plan link the diver has
  /// pointed at another dive since stays where it is, and one already back
  /// is not written again.
  Future<void> restore({
    required List<CourseRequirementDiveRow> credits,
    required List<PlanDiveLink> planLinks,
    required String keptDiveId,
    required List<String> foldOrder,
    required List<CourseRequirementDiveRow> keptCreditsBefore,
    required bool keptDiveSurvives,
    required int now,
    Map<String, String> creditCourses = const {},
  }) async {
    final folded = [
      for (final r in credits)
        if (r.diveId != keptDiveId) r,
    ];
    final keptAtFold = [
      for (final r in credits)
        if (r.diveId == keptDiveId) r,
    ];
    final courseOf = {
      ...await coursesOf({for (final r in credits) r.requirementId}),
      ...creditCourses,
    };
    final moved = _plannedMoves(folded, keptAtFold, [
      for (final id in foldOrder)
        if (id != keptDiveId) id,
    ], courseOf);
    final standing = {for (final r in keptCreditsBefore) r.id};
    final foldMade = <String>{};
    final back = <CourseRequirementDiveRow>[];
    for (final row in folded) {
      if (!moved.contains(row.id)) {
        back.add(row);
        continue;
      }
      final movedId = CourseRequirementRepository.linkIdFor(
        row.requirementId,
        keptDiveId,
      );
      if (!standing.contains(movedId)) continue;
      foldMade.add(movedId);
      back.add(row);
    }
    if (keptDiveSurvives) {
      back.addAll([
        for (final r in keptCreditsBefore)
          if (!foldMade.contains(r.id)) r,
      ]);
    }
    for (final id in foldMade) {
      // Tombstoned even when already gone: an undo's dive delete or REPLACE
      // cascades it away locally without telling peers.
      await (_db.delete(
        _db.courseRequirementDives,
      )..where((t) => t.id.equals(id))).go();
      await _sync.logDeletion(
        entityType: 'courseRequirementDives',
        recordId: id,
      );
    }
    for (final row in back) {
      if (!await _exists(_db.dives, row.diveId) ||
          !await _exists(_db.courseRequirements, row.requirementId)) {
        continue;
      }
      await _db
          .into(_db.courseRequirementDives)
          .insert(row.toCompanion(false), mode: InsertMode.insertOrReplace);
      // The fold tombstoned it when it moved the credit.
      await _sync.removeDeletion(
        entityType: 'courseRequirementDives',
        recordId: row.id,
      );
      await _sync.markRecordPending(
        entityType: 'courseRequirementDives',
        recordId: row.id,
        localUpdatedAt: now,
      );
    }

    final marked = <(String, String)>{};
    for (final link in planLinks) {
      if (!await _exists(_db.dives, link.diveId)) continue;
      final changed = await _db.customUpdate(
        'UPDATE ${link.table} SET ${link.column} = ?, updated_at = ? '
        'WHERE id = ? AND (${link.column} IS NULL OR ${link.column} = ?) '
        'AND (${link.column} IS NULL OR ${link.column} <> ?)',
        variables: [
          Variable.withString(link.diveId),
          Variable.withInt(now),
          Variable.withString(link.id),
          Variable.withString(keptDiveId),
          Variable.withString(link.diveId),
        ],
        updates: {_planTable(link.table)},
      );
      if (changed > 0 && marked.add((link.entityType, link.id))) {
        await _sync.markRecordPending(
          entityType: link.entityType,
          recordId: link.id,
          localUpdatedAt: now,
        );
      }
    }
  }

  Future<bool> _exists(TableInfo table, String id) async =>
      (await _db
              .customSelect(
                'SELECT 1 FROM ${table.actualTableName} WHERE id = ? LIMIT 1',
                variables: [Variable.withString(id)],
                readsFrom: {table},
              )
              .get())
          .isNotEmpty;
}
