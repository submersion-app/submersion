import 'package:drift/drift.dart';

import 'package:submersion/core/database/table_columns.dart';

/// Starts each logged dive at its entry time where the two disagree on the
/// same day (v442, issue #5702), and returns how many dives it rewrote.
///
/// A dive holds its start twice: `dive_date_time`, which the dive list, the
/// date sort and the dive numbering read, and `entry_time`, which the dive's
/// page reads. Every write moves them together, but filling a planned dive or
/// a draft from a dive computer download put the computer's start in
/// `entry_time` only, so the list kept showing the planned guess or the
/// moment the diver tapped at the site. Choosing another computer as a dive's
/// primary source did the same with that computer's start.
///
/// Only a dive whose two starts fall on the same calendar day is touched: a
/// fill on another day already moved both, and a gap of a day or more is not
/// the shape either write left, so it stays for the diver to look at. Nor is
/// a gap of whole quarter hours: that is a time an older import read in the
/// wrong zone, where the start is the right one, while a computer's start
/// carries its seconds. Plans and drafts keep theirs, since neither has been
/// dived yet.
///
/// Runs again after an inbound sync apply, which is how a dive filled on a
/// peer below v442, or held in a sync store written before it, gets the same
/// repair. [diveIds] limits it to the dives a payload touched, and null
/// sweeps the whole library, as the rung and a base file adoption do. The
/// sync stamp (`updated_at`, `hlc`) does not move: every device runs this
/// same rewrite, so they agree without a sync round.
///
/// Raw SQL, as the other ladder helpers, so it keeps compiling against any
/// later shape of the generated classes. Guarded on the columns it reads, for
/// migration fixtures that build only part of the schema.
Future<int> repairDiveStartTimes(
  DatabaseConnectionUser db, {
  Iterable<String>? diveIds,
}) async {
  final columns = await tableColumnNames(db, 'dives');
  if (!columns.containsAll(const {
    'id',
    'dive_date_time',
    'entry_time',
    'is_planned',
    'is_draft',
  })) {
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

/// Whether a logged dive stored with [start] and [entry] starts at [entry]
/// instead, by the rule [repairDiveStartTimes] applies: a different time on
/// the same day, not a whole number of quarter hours off. An importer that
/// writes a dive applies it too, so the dive it stores is the one a peer's
/// sync apply would leave. Both are the wall clock flagged UTC.
bool startFollowsEntry(DateTime start, DateTime entry) {
  final gapMs = entry.millisecondsSinceEpoch - start.millisecondsSinceEpoch;
  return gapMs != 0 &&
      gapMs % _zoneStepMs != 0 &&
      entry.year == start.year &&
      entry.month == start.month &&
      entry.day == start.day;
}

const _idChunk = 500;

/// The step every zone offset is a multiple of, a quarter hour.
const _zoneStepMs = 15 * 60 * 1000;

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
    'AND (entry_time - dive_date_time) % $_zoneStepMs <> 0$scope',
    variables: [
      if (ids != null)
        for (final id in ids) Variable<String>(id),
    ],
  );
}
