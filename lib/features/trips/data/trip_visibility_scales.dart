import 'package:drift/drift.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/trips/data/repositories/trip_row_mapper.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart' as domain;
import 'package:submersion/features/trips/domain/services/side_trips.dart';
import 'package:submersion/features/trips/domain/services/trip_visibility_scale.dart';

/// The visibility scale each of [tripIds]' dives read on (issue #5543): the
/// trip's own usable scale, else its valid parent's. A trip with neither is
/// absent, so its dives use the diver's own scales.
///
/// Reads the trips, then their parents, and lets `effectiveParentId` judge
/// each link, so the side-trip rule has one Dart definition here as
/// everywhere else.
Future<Map<String, VisibilityScale>> readTripVisibilityScales(
  AppDatabase db,
  Iterable<String> tripIds,
) async {
  final trips = await _readTrips(db, tripIds.toSet());
  final parentIds = {
    for (final t in trips.values)
      if (t.visibilityScale == null) ?t.parentTripId,
  }.difference(trips.keys.toSet());
  final known = {...trips, ...await _readTrips(db, parentIds)};
  final result = <String, VisibilityScale>{};
  for (final trip in trips.values) {
    final parentId = effectiveParentId(trip, known);
    final scale = tripVisibilityScale(
      trip,
      validParent: parentId == null ? null : known[parentId],
    );
    if (scale != null) result[trip.id] = scale;
  }
  return result;
}

/// [readTripVisibilityScales] on the app's database.
Future<Map<String, VisibilityScale>> readTripVisibilityScalesFor(
  Iterable<String> tripIds,
) => readTripVisibilityScales(DatabaseService.instance.database, tripIds);

Future<Map<String, domain.Trip>> _readTrips(
  AppDatabase db,
  Set<String> ids,
) async {
  const chunk = 500;
  final list = ids.toList();
  final result = <String, domain.Trip>{};
  for (var i = 0; i < list.length; i += chunk) {
    final part = list.sublist(
      i,
      i + chunk < list.length ? i + chunk : list.length,
    );
    final rows = await db
        .customSelect(
          'SELECT * FROM trips '
          'WHERE id IN (${List.filled(part.length, '?').join(', ')})',
          variables: [for (final id in part) Variable.withString(id)],
          readsFrom: {db.trips},
        )
        .get();
    for (final row in rows) {
      final trip = tripFromData(row.data);
      result[trip.id] = trip;
    }
  }
  return result;
}
