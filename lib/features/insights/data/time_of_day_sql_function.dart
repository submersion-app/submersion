/// The `dive_time_of_day` SQL function (issue #5623), apart from the SQL that
/// calls it (`time_of_day_sql.dart`): it is registered inside the browser's
/// database worker, so this file reaches only plain Dart.
library;

import 'package:sqlite3/common.dart'
    show AllowedArgumentCount, CommonDatabase, SqliteArguments;
import 'package:submersion/features/insights/domain/time_of_day_bucket.dart';

/// `dive_time_of_day(start_ms, exit_ms, latitude, longitude)`: the
/// [TimeOfDayBucket] name of a dive starting and ending at those wall clocks
/// (epoch milliseconds, wall clock as UTC) at a site at those coordinates,
/// by [TimeOfDayClassifier], the Time Patterns chart's own classifier. NULL
/// without a start. Take the arguments from `diveTimeOfDaySql`.
const String kDiveTimeOfDayFunction = 'dive_time_of_day';

/// One classifier per isolate: it keeps each site's resolved clock, the
/// expensive step, and a log revisits the same sites.
final TimeOfDayClassifier _classifier = TimeOfDayClassifier();

/// Registers [kDiveTimeOfDayFunction] on [db].
void registerTimeOfDayFunction(CommonDatabase db) {
  db.createFunction(
    functionName: kDiveTimeOfDayFunction,
    function: _diveTimeOfDay,
    argumentCount: const AllowedArgumentCount(4),
    deterministic: true,
  );
}

/// The largest epoch millisecond count a `DateTime` holds; beyond it
/// `DateTime.fromMillisecondsSinceEpoch` throws.
const int _maxDateTimeMillis = 8640000000000000;

/// A time in epoch milliseconds a `DateTime` can hold, or null for anything
/// else (text, a value a broken import wrote in micro- or nanoseconds): a
/// throw here would fail the whole statement, not the row.
int? _millisOrNull(Object? value) {
  final millis = switch (value) {
    final int i => i,
    final double d when d.isFinite => d.toInt(),
    _ => null,
  };
  return millis != null && millis.abs() <= _maxDateTimeMillis ? millis : null;
}

/// A finite number, or null for anything else: SQLite's affinity lets text
/// into a REAL column.
double? _realOrNull(Object? value) => switch (value) {
  final num n when n.isFinite => n.toDouble(),
  _ => null,
};

Object? _diveTimeOfDay(SqliteArguments arguments) {
  final start = _millisOrNull(arguments[0]);
  if (start == null) return null;
  final exit = _millisOrNull(arguments[1]);
  return _classifier
      .classify(
        entry: DateTime.fromMillisecondsSinceEpoch(start, isUtc: true),
        exit: exit == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(exit, isUtc: true),
        latitude: _realOrNull(arguments[2]),
        longitude: _realOrNull(arguments[3]),
      )
      .bucket
      .name;
}
