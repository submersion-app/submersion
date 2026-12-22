import 'package:submersion/features/backup/domain/entities/backup_record.dart';

/// The backups made on one local calendar day (issue #5398).
class BackupDay {
  /// Local midnight of the day.
  final DateTime date;

  /// That day's backups, newest first.
  final List<BackupRecord> records;

  const BackupDay(this.date, this.records);

  int get count => records.length;

  /// True when any backup that day is pinned, here or on another device:
  /// retention keeps it either way.
  bool get hasPinned => records.any((r) => r.pinned || r.pinnedOnAnotherDevice);
}

/// The local calendar day of [t], as local midnight. A backup belongs to the
/// day it was made where the diver is, so a 23:30 backup never moves to the
/// next day's cell.
DateTime _localDay(DateTime t) {
  final local = t.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// [history] grouped by local day, keyed by local midnight.
Map<DateTime, BackupDay> groupBackupsByDay(List<BackupRecord> history) {
  final byDay = <DateTime, List<BackupRecord>>{};
  for (final record in history) {
    (byDay[_localDay(record.timestamp)] ??= []).add(record);
  }
  return Map.unmodifiable({
    for (final entry in byDay.entries)
      entry.key: BackupDay(
        entry.key,
        List.unmodifiable(
          [...entry.value]..sort((a, b) => b.timestamp.compareTo(a.timestamp)),
        ),
      ),
  });
}

/// The first of [d]'s month.
DateTime monthOf(DateTime d) => DateTime(d.year, d.month);

/// The months of the oldest and newest backups in [days], or null when
/// there are none.
({DateTime first, DateTime last})? backupMonthBounds(
  Map<DateTime, BackupDay> days,
) {
  if (days.isEmpty) return null;
  var first = days.keys.first;
  var last = first;
  for (final day in days.keys) {
    if (day.isBefore(first)) first = day;
    if (day.isAfter(last)) last = day;
  }
  return (first: monthOf(first), last: monthOf(last));
}

/// The newest day in [days] with a backup, limited to the month of
/// [inMonth] when given; null when there is none.
DateTime? newestBackupDay(Map<DateTime, BackupDay> days, {DateTime? inMonth}) {
  DateTime? newest;
  for (final day in days.keys) {
    if (inMonth != null &&
        (day.year != inMonth.year || day.month != inMonth.month)) {
      continue;
    }
    if (newest == null || day.isAfter(newest)) newest = day;
  }
  return newest;
}
