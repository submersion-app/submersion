import 'package:drift/drift.dart';

import 'package:submersion/core/database/table_columns.dart';

/// How far, in seconds, a source's `duration` may fall short of its own
/// entry-to-exit span and still be that span: a log rounds its runtime, a
/// download does not.
const sourceDurationSlackSeconds = 60;

/// How far, in seconds, a source's span may run past its dive's runtime and
/// still be trusted. Computers on one dive start and stop minutes apart, and
/// a dive keeps its primary's runtime when another joins it; a clock or time
/// zone slip moves an entry or exit by an hour or more.
const sourceSpanOverRuntimeSeconds = 1800;

/// Gives every source row that holds a bottom time as its `duration` the
/// runtime it recorded instead, and returns how many it rewrote (issue
/// #5325).
///
/// Every reader takes `duration` for the runtime the source recorded (the
/// dive header, the field attribution, the source conflict check and the
/// lone-download check). Until #2448 the importers stored the dive's bottom
/// time there, and no rung rewrote those rows, so a source imported then
/// can read 25 minutes on a 61-minute dive.
///
/// The source's own entry and exit say how long it recorded, and a bottom
/// time is never longer than that, so a duration more than
/// [sourceDurationSlackSeconds] short of the span is the old bottom time and
/// becomes the span. A duration at or above the span is left alone, and so
/// is a row missing its entry, its exit or its duration: nothing says what
/// it recorded. A partial download keeps its short duration, which matches
/// its own span.
///
/// The span is checked against the dive's runtime first: one more than
/// [sourceSpanOverRuntimeSeconds] past it says the entry or exit is wrong,
/// not the duration, and a dive with no runtime gives nothing to check it
/// against. Both are left alone.
///
/// Runs again after each inbound sync apply, before the lone-download
/// repair that reads `duration` (`SyncService._repairLegacyPeerRows`): a
/// peer still on a build from before #2448 can send the old value. The sync
/// stamp (`hlc`) does not move, since every device runs this same rewrite.
/// The column is not declared in `changeLogRewrittenColumns`: nearly every
/// source has a duration, so a revert would refuse every source row deleted
/// before v419. A revert that puts a source back runs this repair on its
/// dive instead (`ChangeLogRevertService`).
///
/// [diveIds] scopes it to those dives' sources.
Future<int> repairSourceBottomTimeDurations(
  DatabaseConnectionUser db, {
  Iterable<String>? diveIds,
}) async {
  final columns = await tableColumnNames(db, 'dive_data_sources');
  if (!columns.containsAll(const {
    'id',
    'dive_id',
    'duration',
    'entry_time',
    'exit_time',
  })) {
    return 0;
  }
  if (!(await tableColumnNames(db, 'dives')).contains('runtime')) return 0;
  if (diveIds == null) return _repair(db, null);
  final ids = diveIds.toSet().toList();
  var repaired = 0;
  // Chunked well below SQLite's bound-variable limit: one payload can carry
  // a whole library.
  for (var i = 0; i < ids.length; i += _idChunk) {
    final end = i + _idChunk < ids.length ? i + _idChunk : ids.length;
    repaired += await _repair(db, ids.sublist(i, end));
  }
  return repaired;
}

const _idChunk = 500;

Future<int> _repair(DatabaseConnectionUser db, List<String>? ids) async {
  final scoped = ids == null
      ? ''
      : 'AND s.dive_id IN (${List.filled(ids.length, '?').join(', ')})';
  final rows = await db
      .customSelect(
        'SELECT s.id, s.duration, s.entry_time, s.exit_time, d.runtime '
        'FROM dive_data_sources s JOIN dives d ON d.id = s.dive_id '
        'WHERE s.duration IS NOT NULL AND s.entry_time IS NOT NULL '
        'AND s.exit_time IS NOT NULL AND d.runtime IS NOT NULL $scoped',
        variables: [
          if (ids != null)
            for (final id in ids) Variable<String>(id),
        ],
      )
      .get();

  var repaired = 0;
  for (final row in rows) {
    final span = row
        .read<DateTime>('exit_time')
        .difference(row.read<DateTime>('entry_time'))
        .inSeconds;
    if (span > row.read<int>('runtime') + sourceSpanOverRuntimeSeconds) {
      continue;
    }
    if (row.read<int>('duration') >= span - sourceDurationSlackSeconds) {
      continue;
    }
    await db.customUpdate(
      'UPDATE dive_data_sources SET duration = ? WHERE id = ?',
      variables: [Variable<int>(span), Variable<String>(row.read('id'))],
    );
    repaired++;
  }
  return repaired;
}
