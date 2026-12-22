import 'package:drift/drift.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/rtf_plain_text.dart';

const _log = LoggerService('RtfNotesRepair');

/// A text column the Diving Log importer filled from an RTF comment before
/// it read RTF (issue #5754), the sync entity type its table syncs as, and
/// which rows of it the repair may touch.
typedef RtfNoteColumn = ({
  String table,
  String entityType,
  String column,
  String? filter,
});

/// Every column a Diving Log comment reached: a dive's notes, a site's
/// description, and the notes of a buddy, trip, item of equipment and dive
/// centre (a Diving Log shop). A site from a shared library is the
/// library's, not the diver's, and is left to it.
const List<RtfNoteColumn> rtfNoteColumns = [
  (table: 'dives', entityType: 'dives', column: 'notes', filter: null),
  (
    table: 'dive_sites',
    entityType: 'diveSites',
    column: 'description',
    filter: 'shared_library_id IS NULL',
  ),
  (table: 'buddies', entityType: 'buddies', column: 'notes', filter: null),
  (table: 'trips', entityType: 'trips', column: 'notes', filter: null),
  (table: 'equipment', entityType: 'equipment', column: 'notes', filter: null),
  (
    table: 'dive_centers',
    entityType: 'diveCenters',
    column: 'notes',
    filter: null,
  ),
];

/// [value] with every RTF document in it replaced by its plain text and the
/// result trimmed, or [value] itself when it is not a String holding RTF.
/// Applying it twice changes nothing more.
Object? repairRtfNoteValue(Object? value) {
  if (value is! String || !containsRtf(value)) return value;
  return replaceEmbeddedRtf(value).trim();
}

/// Rewrites every stored note in [columns] that holds an RTF document to its
/// plain text (v445, issue #5754) and returns how many rows it rewrote.
///
/// Each rewrite is an edit the next sync publishes: `updated_at` moves to
/// [nowMs] (now by default), `hlc` is cleared and the row is marked pending
/// in `sync_records`, so `backfillMissingHlc` stamps it and a peer takes it
/// by its clock. The pending mark is what tells the backfill this row from
/// one that has had no stamp since before the HLC rollout, which it leaves
/// to the merge's `updated_at` fallback. Without `sync_records` (a migration
/// fixture that builds part of the schema) [markPending] is false.
///
/// Nothing rewrites a note as it arrives or as a revert puts it back: a
/// device below v445 can still import a Diving Log comment as RTF, and every
/// device should read what it sends the same way until it is repaired where
/// it was made.
Future<int> repairRtfNotes(
  DatabaseConnectionUser db, {
  List<RtfNoteColumn> columns = rtfNoteColumns,
  int? nowMs,
  bool markPending = true,
}) async {
  final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  var rewritten = 0;
  for (final (:table, :entityType, :column, :filter) in columns) {
    final scope = filter == null ? '' : ' AND $filter';
    // LIKE narrows the scan; containsRtf decides, since LIKE ignores case.
    final rows = await db
        .customSelect(
          'SELECT id, "$column" AS note FROM "$table" '
          "WHERE \"$column\" LIKE '%{\\rtf%'$scope",
        )
        .get();
    for (final row in rows) {
      final note = row.read<String>('note');
      final Object? next;
      try {
        next = repairRtfNoteValue(note);
      } catch (e, stackTrace) {
        // One note this reader cannot follow stays as it is, rather than
        // stopping the upgrade and with it the whole library.
        _log.warning(
          'RTF note left as stored in $table',
          error: e,
          stackTrace: stackTrace,
        );
        continue;
      }
      if (identical(next, note)) continue;
      await db.customUpdate(
        'UPDATE "$table" SET "$column" = ?, updated_at = ?, hlc = NULL '
        'WHERE id = ?',
        variables: [
          Variable<String>(next! as String),
          Variable<int>(now),
          Variable<String>(row.read<String>('id')),
        ],
      );
      if (markPending) {
        await _markPending(db, entityType, row.read<String>('id'), now);
      }
      rewritten++;
    }
  }
  return rewritten;
}

/// The `sync_records` half of a pending mark, as
/// `SyncRepository.markRecordPending` writes it, without the clock stamp a
/// migration cannot issue.
Future<void> _markPending(
  DatabaseConnectionUser db,
  String entityType,
  String recordId,
  int nowMs,
) async {
  await db.customStatement(
    'INSERT INTO sync_records (id, entity_type, record_id, local_updated_at, '
    "sync_status, created_at, updated_at) VALUES (?, ?, ?, ?, 'pending', ?, ?) "
    'ON CONFLICT(id) DO UPDATE SET local_updated_at = excluded.local_updated_at, '
    "sync_status = 'pending', updated_at = excluded.updated_at",
    ['${entityType}_$recordId', entityType, recordId, nowMs, nowMs, nowMs],
  );
}
