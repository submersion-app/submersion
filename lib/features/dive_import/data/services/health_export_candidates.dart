import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';

/// A dive the automatic export may save, with its sync version.
typedef HealthExportCandidate = ({String id, int syncVersion});

/// The dives of [diverId] that started at or after [since] (a
/// wall-clock-UTC value, as dives store it) and that Apple Health may hold:
/// not planned, not drafts, not from Apple Health. Oldest first.
///
/// A dive the diver's Apple Watch also recorded is still listed; the runner
/// leaves it out when it reads the dive's sources.
Future<List<HealthExportCandidate>> readHealthExportCandidates(
  AppDatabase db, {
  required String diverId,
  required DateTime since,
}) async {
  final rows = await db
      .customSelect(
        'SELECT id, updated_at FROM dives '
        'WHERE diver_id = ? AND is_planned = 0 AND is_draft = 0 '
        "AND COALESCE(import_source, '') != 'appleWatch' "
        'AND COALESCE(entry_time, dive_date_time) >= ? '
        'ORDER BY COALESCE(entry_time, dive_date_time), id',
        variables: [
          Variable<String>(diverId),
          Variable<int>(since.millisecondsSinceEpoch),
        ],
        readsFrom: {db.dives},
      )
      .get();
  return [
    for (final row in rows)
      (id: row.read<String>('id'), syncVersion: row.read<int>('updated_at')),
  ];
}

/// Which of [diveIds] are still in the log.
Future<Set<String>> readExistingDiveIds(
  AppDatabase db,
  Iterable<String> diveIds,
) async {
  final existing = <String>{};
  for (final chunk in seriesIdChunks(diveIds.toSet().toList())) {
    final marks = List.filled(chunk.length, '?').join(', ');
    final rows = await db
        .customSelect(
          'SELECT id FROM dives WHERE id IN ($marks)',
          variables: [for (final id in chunk) Variable<String>(id)],
          readsFrom: {db.dives},
        )
        .get();
    existing.addAll(rows.map((r) => r.read<String>('id')));
  }
  return existing;
}
