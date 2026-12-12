import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/insights/data/time_of_day_sql.dart';
import 'package:submersion/features/insights/domain/time_of_day_bucket.dart';

import '../../../helpers/test_database.dart';

/// Issue #5623: `dive_time_of_day` answers what [TimeOfDayClassifier] answers,
/// so a query, a rule and the Time Patterns chart cannot disagree.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
  });
  tearDown(tearDownTestDatabase);

  Future<Object?> call(String arguments) async {
    final row = await db
        .customSelect('SELECT $kDiveTimeOfDayFunction($arguments) AS v')
        .getSingle();
    return row.data['v'];
  }

  int clock(int hour, int minute) =>
      DateTime.utc(2025, 3, 1, hour, minute).millisecondsSinceEpoch;

  test('buckets against the sun at the coordinates', () async {
    // Bonaire: sunset near 18:42, so 18:05 to 18:30 is still afternoon.
    expect(
      await call('${clock(18, 5)}, ${clock(18, 30)}, 12.15, -68.27'),
      TimeOfDayBucket.afternoon.name,
    );
    expect(
      await call('${clock(18, 10)}, ${clock(19, 0)}, 12.15, -68.27'),
      TimeOfDayBucket.dusk.name,
    );
  });

  test('matches the classifier for the same dive', () async {
    final entry = DateTime.utc(2025, 3, 1, 6, 20);
    final exit = DateTime.utc(2025, 3, 1, 7, 10);
    final expected = TimeOfDayClassifier()
        .classify(entry: entry, exit: exit, latitude: 12.15, longitude: -68.27)
        .bucket;
    expect(
      await call(
        '${entry.millisecondsSinceEpoch}, ${exit.millisecondsSinceEpoch}, '
        '12.15, -68.27',
      ),
      expected.name,
    );
  });

  test('no coordinates take the 06:00 / 18:00 fallback', () async {
    expect(
      await call('${clock(18, 5)}, ${clock(18, 40)}, NULL, NULL'),
      TimeOfDayBucket.night.name,
    );
  });

  test('no exit lets the entry decide', () async {
    expect(
      await call('${clock(10, 0)}, NULL, NULL, NULL'),
      TimeOfDayBucket.morning.name,
    );
  });

  test('no start is no time of day', () async {
    expect(await call('NULL, NULL, 12.15, -68.27'), isNull);
  });

  test('malformed values are read as missing, never thrown', () async {
    expect(await call("'x', 'y', 'a', 'b'"), isNull);
    expect(
      await call("${clock(21, 0)}, 'y', 'a', 'b'"),
      TimeOfDayBucket.night.name,
    );
  });

  test('a time no DateTime can hold is missing, not a failed query', () async {
    // Nanoseconds from a broken import, far beyond DateTime's range.
    const nanos = 1700000000000000000;
    expect(await call('$nanos, NULL, 12.15, -68.27'), isNull);
    expect(
      await call('${clock(21, 0)}, $nanos, NULL, NULL'),
      TimeOfDayBucket.night.name,
    );
  });

  test('integer coordinates are coordinates', () async {
    // SQLite hands a REAL column's whole value over as an integer.
    expect(await call('${clock(18, 10)}, ${clock(19, 0)}, 12, -68'), isNotNull);
  });
}
