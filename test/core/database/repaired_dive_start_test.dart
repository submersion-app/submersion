import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_start_time_repair.dart';

import '../../helpers/test_database.dart';

/// Issue #5702. [repairedDiveStart] is the Dart reading of the v443 SQL, for
/// a writer comparing what it would store; the two must pick the same start.
void main() {
  int at(int hour, int minute, [int second = 0, int day = 13]) =>
      DateTime.utc(2026, 12, day, hour, minute, second).millisecondsSinceEpoch;

  final cases = <String, (int, int?)>{
    'a planned start beside the computer entry': (at(9, 1), at(8, 38, 20)),
    'a gap of whole quarter hours, a zone read wrong': (at(9, 0), at(8, 15)),
    'an entry on another day': (at(23, 50), at(0, 10, 5, 14)),
    'no entry': (at(9, 1), null),
    'the two already agreeing': (at(8, 38), at(8, 38)),
  };

  test('reads as the repair does', () {
    expect(repairedDiveStart(at(9, 1), at(8, 38, 20)), at(8, 38, 20));
    expect(repairedDiveStart(at(9, 0), at(8, 15)), at(9, 0));
    expect(repairedDiveStart(at(23, 50), at(0, 10, 5, 14)), at(23, 50));
    expect(repairedDiveStart(at(9, 1), null), at(9, 1));
  });

  group('agrees with the SQL', () {
    late AppDatabase db;

    setUp(() async => db = await setUpTestDatabase());
    tearDown(tearDownTestDatabase);

    for (final MapEntry(key: name, value: (start, entry)) in cases.entries) {
      test(name, () async {
        await db.customStatement(
          'INSERT INTO dives (id, dive_date_time, entry_time, created_at, '
          "updated_at) VALUES ('d', ?, ?, 0, 0)",
          [start, entry],
        );

        await repairDiveStartTimes(db, diveIds: const ['d']);

        final row = await db
            .customSelect("SELECT dive_date_time FROM dives WHERE id = 'd'")
            .getSingle();
        expect(
          row.read<int>('dive_date_time'),
          repairedDiveStart(start, entry),
        );
      });
    }
  });
}
