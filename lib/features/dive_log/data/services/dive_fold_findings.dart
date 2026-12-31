import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart'
    show QualityStatus;
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';

/// The combined dive's `removed_cylinders`: every segment's record in
/// [records] unioned, as sync merges two copies of the column (issue
/// #5520), with each accounted-for source renamed to its copy on the
/// combined dive through [sourceIdMap]. Null when no segment has one.
///
/// An entry naming no computer matches every computer by order
/// ([RemovedCylinder.isParsedTank]), which on its own dive means that
/// dive's one recording. On the combined dive it would also hide another
/// segment's cylinder at that order, so it takes its segment's
/// `computerId`, and is dropped from a segment with none: such a segment
/// has no computer whose re-parse could add it back.
String? combinedRemovedCylinders(
  Iterable<({String? record, String? computerId})> records,
  Map<String, String> sourceIdMap,
) {
  String? union;
  for (final (:record, :computerId) in records) {
    if (record == null) continue;
    final decoded = RemovedCylinders.decode(record);
    final owned = RemovedCylinders(
      reconciled: decoded.reconciled,
      removed: [
        for (final c in decoded.removed)
          if (c.computerId != null)
            c
          else if (computerId != null)
            RemovedCylinder(
              tankOrder: c.tankOrder,
              sourceTankIndex: c.sourceTankIndex,
              computerId: computerId,
              transmitterSerial: c.transmitterSerial,
              startPressure: c.startPressure,
              o2Percent: c.o2Percent,
              hePercent: c.hePercent,
            ),
      ],
    );
    union = RemovedCylinders.union(union, owned.encode());
  }
  if (union == null) return null;
  final decoded = RemovedCylinders.decode(union);
  return RemovedCylinders(
    reconciled: {for (final key in decoded.reconciled) sourceIdMap[key] ?? key},
    removed: decoded.removed,
  ).encode();
}

/// The safety review and quality findings of the dives a combine or
/// consolidation folds, read before it, so its undo brings the dives back
/// with the diver's dismissals. Both tables cascade with the dive, so
/// without this every finding returned open and synced that way.
class DiveFoldFindings {
  const DiveFoldFindings({
    this.safetyFindings = const [],
    this.safetyReviews = const [],
    this.qualityFindings = const [],
    this.foldedDiveIds = const {},
  });

  final List<DiveSafetyFinding> safetyFindings;
  final List<DiveSafetyReview> safetyReviews;

  /// The quality findings on the dives, and those of other dives that name
  /// one of them as the related dive (a duplicate or split pair), whose link
  /// the delete's SET NULL clears.
  final List<QualityFindingRow> qualityFindings;

  /// The dives the fold took, whose rows the dive delete cascaded away.
  final Set<String> foldedDiveIds;

  static Future<DiveFoldFindings> read(
    AppDatabase db,
    List<String> diveIds,
  ) async {
    final safety = <DiveSafetyFinding>[];
    final reviews = <DiveSafetyReview>[];
    final quality = <String, QualityFindingRow>{};
    for (final chunk in seriesIdChunks(diveIds.toSet().toList())) {
      safety.addAll(
        await (db.select(
          db.diveSafetyFindings,
        )..where((t) => t.diveId.isIn(chunk))).get(),
      );
      reviews.addAll(
        await (db.select(
          db.diveSafetyReviews,
        )..where((t) => t.diveId.isIn(chunk))).get(),
      );
      for (final r
          in await (db.select(db.qualityFindings)..where(
                (t) => t.diveId.isIn(chunk) | t.relatedDiveId.isIn(chunk),
              ))
              .get()) {
        quality[r.id] = r;
      }
    }
    return DiveFoldFindings(
      safetyFindings: safety,
      safetyReviews: reviews,
      qualityFindings: quality.values.toList(),
      foldedDiveIds: diveIds.toSet(),
    );
  }

  /// Puts every captured row back as it was, dismissals included, once the
  /// dives exist again. Ids are deterministic, so a later rescan matches
  /// these rows and keeps their state (SafetyFindingsRepository.saveReview,
  /// QualityFindingsRepository.applyScanResults). A row whose dive is gone
  /// stays gone; a link to a dive or computer gone since is left empty.
  ///
  /// [since] are the findings of the dive the fold kept, read before the
  /// undo touched it. A consolidation's target keeps its findings through
  /// the fold, under the same ids a rescan writes, so a dismissal the diver
  /// made or took back there since is theirs and stays. A rescan keeps a
  /// finding's dismissal, so only the diver changes it; it can reopen a
  /// resolved finding, which comes back resolved.
  Future<void> restore(
    AppDatabase db,
    SyncRepository sync, {
    required int now,
    DiveFoldFindings since = const DiveFoldFindings(),
  }) async {
    final safetyNow = {for (final r in since.safetyFindings) r.id: r};
    final qualityNow = {for (final r in since.qualityFindings) r.id: r};
    String statusOf(QualityFindingRow captured) {
      final current = qualityNow[captured.id]?.status;
      final dismissed = QualityStatus.dismissed.name;
      return current != null &&
              (current == dismissed || captured.status == dismissed)
          ? current
          : captured.status;
    }

    Future<bool> exists(TableInfo table, String? id) async =>
        id != null &&
        (await db
                .customSelect(
                  'SELECT 1 FROM ${table.actualTableName} WHERE id = ? '
                  'LIMIT 1',
                  variables: [Variable.withString(id)],
                  readsFrom: {table},
                )
                .get())
            .isNotEmpty;

    Future<void> stage(String entityType, String recordId) async {
      // A rescan since may have tombstoned it, and the tombstone would ride
      // along and delete the restored row on peers.
      await sync.removeDeletion(entityType: entityType, recordId: recordId);
      await sync.markRecordPending(
        entityType: entityType,
        recordId: recordId,
        localUpdatedAt: now,
      );
    }

    for (final r in safetyReviews) {
      if (!await exists(db.dives, r.diveId)) continue;
      await db
          .into(db.diveSafetyReviews)
          .insert(r.toCompanion(false), mode: InsertMode.insertOrReplace);
      await stage('diveSafetyReviews', r.diveId);
    }
    for (final r in safetyFindings) {
      if (!await exists(db.dives, r.diveId)) continue;
      final current = safetyNow[r.id];
      await db
          .into(db.diveSafetyFindings)
          .insert(
            (current == null
                    ? r
                    : r.copyWith(dismissedAt: Value(current.dismissedAt)))
                .toCompanion(false),
            mode: InsertMode.insertOrReplace,
          );
      await stage('diveSafetyFindings', r.id);
    }
    for (final r in qualityFindings) {
      if (!foldedDiveIds.contains(r.diveId)) {
        await _restoreRelatedLink(db, r, stage: stage);
        continue;
      }
      if (!await exists(db.dives, r.diveId)) continue;
      await db
          .into(db.qualityFindings)
          .insert(
            r
                .toCompanion(false)
                .copyWith(
                  status: Value(statusOf(r)),
                  relatedDiveId: Value(
                    await exists(db.dives, r.relatedDiveId)
                        ? r.relatedDiveId
                        : null,
                  ),
                  computerId: Value(
                    await exists(db.diveComputers, r.computerId)
                        ? r.computerId
                        : null,
                  ),
                ),
            mode: InsertMode.insertOrReplace,
          );
      await stage('qualityFindings', r.id);
    }
  }

  /// Another dive's finding that named a folded dive as its related one:
  /// the delete only cleared that link (SET NULL), so only the link comes
  /// back, and only while it is still empty and the dive exists again. The
  /// rest of the row is the diver's since (a dismissal, a reopen) or a
  /// rescan's (a deletion), which the undo has no business reverting.
  static Future<void> _restoreRelatedLink(
    AppDatabase db,
    QualityFindingRow r, {
    required Future<void> Function(String entityType, String recordId) stage,
  }) async {
    final related = r.relatedDiveId;
    if (related == null) return;
    final current = await (db.select(
      db.qualityFindings,
    )..where((t) => t.id.equals(r.id))).getSingleOrNull();
    if (current == null || current.relatedDiveId != null) return;
    final relatedBack = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(related))).getSingleOrNull();
    if (relatedBack == null) return;
    await (db.update(db.qualityFindings)..where((t) => t.id.equals(r.id)))
        .write(QualityFindingsCompanion(relatedDiveId: Value(related)));
    await stage('qualityFindings', r.id);
  }
}
