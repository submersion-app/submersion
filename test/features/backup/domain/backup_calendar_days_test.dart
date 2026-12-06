import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/backup/domain/backup_calendar_days.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';

BackupRecord _rec(
  String id,
  DateTime t, {
  bool pinned = false,
  bool pinnedOnAnotherDevice = false,
}) => BackupRecord(
  id: id,
  filename: '$id.db',
  timestamp: t,
  sizeBytes: 1,
  location: BackupLocation.local,
  pinned: pinned,
  pinnedOnAnotherDevice: pinnedOnAnotherDevice,
);

void main() {
  group('groupBackupsByDay', () {
    test('groups two backups on one local day, newest first', () {
      final days = groupBackupsByDay([
        _rec('a', DateTime(2026, 11, 19, 2)),
        _rec('b', DateTime(2026, 11, 19, 18, 42)),
      ]);

      expect(days.keys, [DateTime(2026, 11, 19)]);
      final day = days[DateTime(2026, 11, 19)]!;
      expect(day.date, DateTime(2026, 11, 19));
      expect(day.count, 2);
      expect(day.records.map((r) => r.id), ['b', 'a']);
    });

    test('a 23:30 backup stays on its local day', () {
      final late = groupBackupsByDay([
        _rec('a', DateTime(2026, 11, 18, 23, 30)),
      ]);
      expect(late.keys, [DateTime(2026, 11, 18)]);

      final utc = DateTime.utc(2026, 11, 18, 13, 30);
      final local = utc.toLocal();
      final fromUtc = groupBackupsByDay([_rec('b', utc)]);
      expect(fromUtc.keys, [DateTime(local.year, local.month, local.day)]);
    });

    test('hasPinned counts a pin from another device', () {
      final other = groupBackupsByDay([
        _rec('a', DateTime(2026, 11, 19, 2), pinnedOnAnotherDevice: true),
      ]);
      expect(other[DateTime(2026, 11, 19)]!.hasPinned, isTrue);

      final here = groupBackupsByDay([
        _rec('a', DateTime(2026, 11, 19, 2), pinned: true),
      ]);
      expect(here[DateTime(2026, 11, 19)]!.hasPinned, isTrue);

      final none = groupBackupsByDay([_rec('a', DateTime(2026, 11, 19, 2))]);
      expect(none[DateTime(2026, 11, 19)]!.hasPinned, isFalse);
    });
  });

  group('backupMonthBounds', () {
    test('spans the oldest and newest backups', () {
      final bounds = backupMonthBounds(
        groupBackupsByDay([
          _rec('a', DateTime(2026, 12, 5, 2)),
          _rec('b', DateTime(2024, 8, 12, 10)),
          _rec('c', DateTime(2025, 3, 1)),
        ]),
      );
      expect(bounds!.first, DateTime(2024, 8));
      expect(bounds.last, DateTime(2026, 12));
    });

    test('is null for an empty history', () {
      expect(backupMonthBounds(groupBackupsByDay(const [])), isNull);
    });
  });

  group('newestBackupDay', () {
    final days = groupBackupsByDay([
      _rec('a', DateTime(2026, 11, 18, 23, 30)),
      _rec('b', DateTime(2026, 11, 30, 2)),
      _rec('c', DateTime(2026, 12, 5, 2)),
    ]);

    test('respects inMonth', () {
      expect(
        newestBackupDay(days, inMonth: DateTime(2026, 11)),
        DateTime(2026, 11, 30),
      );
    });

    test('is the newest overall without inMonth', () {
      expect(newestBackupDay(days), DateTime(2026, 12, 5));
    });

    test('is null for a month with no backups', () {
      expect(newestBackupDay(days, inMonth: DateTime(2026, 10)), isNull);
    });
  });

  test('monthOf drops the day', () {
    expect(monthOf(DateTime(2026, 11, 19, 18)), DateTime(2026, 11));
  });
}
