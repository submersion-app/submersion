import 'package:drift/drift.dart';

import 'package:submersion/core/data/visibility/shared_item_policy.dart';
import 'package:submersion/core/data/visibility/visibility_filter.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/trips/data/repositories/trip_row_mapper.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart' as domain;

// Trip reads against a given database, shared by `TripRepository` and by
// readers that work on a database of their own (the site picker's area,
// #5191). Reads only: a write also touches the change log and the trip's
// child records, which `TripRepository` owns.

/// The trip [id] in [db], or null when there is none.
Future<domain.Trip?> readTripById(AppDatabase db, String id) async {
  final row = await (db.select(
    db.trips,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  return row == null ? null : tripFromRow(row);
}

/// The trip in [db] whose dates cover [date]'s calendar day; when trips
/// overlap, the one that started last.
///
/// Days are compared, not instants, as in `tripForDiveDate`: a trip ends
/// at midnight of its last day, so comparing the instant missed a dive made
/// later that day, and a start carrying a time of day missed a dive made
/// earlier on the first (#2618). The day is read from [date]'s own
/// components, which are the wall clock both for the dive editor's local
/// time and for a dive's wall-clock-as-UTC time.
Future<domain.Trip?> readTripForDate(
  AppDatabase db,
  DateTime date, {
  String? diverId,
}) async {
  final dayStart = DateTime(date.year, date.month, date.day);
  final nextDay = DateTime(date.year, date.month, date.day + 1);
  final vis = VisibilityFilter.sqlFragment(
    tableAlias: 'trips',
    diverId: diverId,
    conjunction: 'AND',
    kind: SharedItemKind.trip,
  );
  final variables = [
    Variable.withInt(nextDay.millisecondsSinceEpoch - 1),
    Variable.withInt(dayStart.millisecondsSinceEpoch),
    ...vis.variables,
  ];

  final result = await db.customSelect('''
      SELECT * FROM trips
      WHERE start_date <= ? AND end_date >= ?
      ${vis.whereClause}
      ORDER BY start_date DESC, id DESC
      LIMIT 1
    ''', variables: variables).getSingleOrNull();

  return result == null ? null : tripFromData(result.data);
}
