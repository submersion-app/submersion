import 'package:drift/drift.dart';

import 'package:submersion/core/database/table_columns.dart';

/// Starts each logged dive at its entry time where the two disagree on the
/// same day (v443, issue #5702), and returns how many dives it rewrote.
///
/// A dive holds its start twice: `dive_date_time`, the zero of its timeline,
/// which the dive list, the date sort and the dive numbering read, and
/// `entry_time`, which the dive's page reads. Filling a planned dive or a
/// draft from a dive computer download put the computer's start in
/// `entry_time` only, so the list kept showing the planned guess or the
/// moment the diver tapped at the site, while the download's samples, at no
/// offset, claimed to start at that guess.
///
/// Only a dive that shape fits is touched:
///
/// - Its two starts fall on the same calendar day. A fill on another day
///   already moved both, and a gap of a day or more is not the shape a fill
///   left, so it stays for the diver to look at.
/// - No data source of it sits at an offset from the zero. Set as primary
///   keeps the zero where it was on purpose, with the new primary at its
///   offset and its start as the entry time; moving the zero there would
///   move every other strand off its moment.
/// - The gap is not a whole number of quarter hours. That is a time an older
///   import read in the wrong zone, where the start is the right one, while
///   a computer's start carries its seconds.
/// - It is neither a plan nor a draft, since neither has been dived yet.
///
/// Runs again wherever a dive can come back in that shape: after an inbound
/// sync apply, which is how a dive filled on a peer below v443, or held in a
/// sync store written before it, gets the same repair; after an import of
/// any format, which can restore a backup taken before it; after a resync
/// from such a backup; after a change log revert that puts back a dive
/// logged before it; and after a data source leaves a dive by removal,
/// split or separation, which can take away the offset that kept the rung
/// off it. [diveIds] limits it to the dives named, and null sweeps the whole
/// library, as the rung and a base file adoption do. The sync stamp
/// (`updated_at`, `hlc`) does not move: every device runs this same rewrite,
/// so they agree without a sync round.
///
/// `dives.dive_date_time` is not declared in `changeLogRewrittenColumns`:
/// every dive has a start, so a revert would refuse every dive event logged
/// before v443. A revert that puts a dive back runs this repair on it
/// instead (`ChangeLogRevertService`).
///
/// Raw SQL, as the other ladder helpers, so it keeps compiling against any
/// later shape of the generated classes. Guarded on the columns it reads, for
/// migration fixtures that build only part of the schema.
Future<int> repairDiveStartTimes(
  DatabaseConnectionUser db, {
  Iterable<String>? diveIds,
}) async {
  if (diveIds != null && diveIds.isEmpty) return 0;
  final columns = await tableColumnNames(db, 'dives');
  final sourceColumns = await tableColumnNames(db, 'dive_data_sources');
  if (!columns.containsAll(const {
        'id',
        'dive_date_time',
        'entry_time',
        'is_planned',
        'is_draft',
      }) ||
      !sourceColumns.containsAll(const {'dive_id', 'time_offset_seconds'})) {
    return 0;
  }

  if (diveIds == null) return _repairDives(db, null);
  final ids = diveIds.toSet().toList();
  var rewritten = 0;
  // Chunked well below SQLite's bound-variable limit: one payload can carry
  // a whole library.
  for (var i = 0; i < ids.length; i += _idChunk) {
    final end = i + _idChunk < ids.length ? i + _idChunk : ids.length;
    rewritten += await _repairDives(db, ids.sublist(i, end));
  }
  return rewritten;
}

const _idChunk = 500;

/// The step every zone offset is a multiple of, a quarter hour.
const _zoneStepMs = 15 * 60 * 1000;

/// The start [repairDiveStartTimes] leaves a dive whose two starts are
/// [diveDateTime] and [entryTime], both UTC milliseconds: [entryTime] where
/// the two fall on the same day apart by other than whole quarter hours,
/// [diveDateTime] otherwise. Reads only the two times, so the caller rules
/// out what else keeps the zero: a plan, a draft, a source at an offset.
///
/// For a writer that compares what it would write with what is stored: a
/// value the repair would move straight back is no change.
int repairedDiveStart(int diveDateTime, int? entryTime) {
  if (entryTime == null || entryTime == diveDateTime) return diveDateTime;
  // As the SQL's date(ms / 1000, 'unixepoch'), which truncates the seconds.
  DateTime day(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms ~/ 1000 * 1000, isUtc: true);
  final a = day(diveDateTime);
  final b = day(entryTime);
  if (a.year != b.year || a.month != b.month || a.day != b.day) {
    return diveDateTime;
  }
  return (entryTime - diveDateTime) % _zoneStepMs == 0
      ? diveDateTime
      : entryTime;
}

/// Repairs the qualifying dives among [ids], or every one when null.
///
/// Both columns hold the wall clock as UTC milliseconds, so their UTC
/// calendar dates are the dive's own dates.
Future<int> _repairDives(DatabaseConnectionUser db, List<String>? ids) {
  final scope = ids == null
      ? ''
      : ' AND id IN (${List.filled(ids.length, '?').join(', ')})';
  return db.customUpdate(
    'UPDATE dives SET dive_date_time = entry_time '
    'WHERE entry_time IS NOT NULL AND entry_time <> dive_date_time '
    'AND is_planned = 0 AND is_draft = 0 '
    "AND date(entry_time / 1000, 'unixepoch') = "
    "date(dive_date_time / 1000, 'unixepoch') "
    'AND (entry_time - dive_date_time) % $_zoneStepMs <> 0 '
    'AND NOT EXISTS (SELECT 1 FROM dive_data_sources s '
    'WHERE s.dive_id = dives.id '
    'AND COALESCE(s.time_offset_seconds, 0) <> 0)$scope',
    variables: [
      if (ids != null)
        for (final id in ids) Variable<String>(id),
    ],
  );
}
