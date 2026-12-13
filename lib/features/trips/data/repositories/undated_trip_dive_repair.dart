import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/trips/data/repositories/trip_date_stretch.dart';
import 'package:submersion/features/trips/domain/services/trip_date_stretch.dart';

/// Dates every trip that has no dates but holds dives, from those dives,
/// and returns the trips it moved (issue #5287). Dives win: a trip with no
/// dates never holds a dive, but a sync merge can make one (one device
/// clears a trip's dates while another puts a dive on it), as can a write
/// that sets a dive's trip without going through the dive editor.
///
/// Runs [stretchTripsToCoverDives] over those dives, so the trip takes the
/// days of its first and last dive, a side trip takes its larger trip
/// along, and the write is stamped for sync like any other stretch. Cheap
/// when there is nothing to repair: one query. Opens no transaction.
Future<List<TripDateStretch>> repairUndatedTripsWithDives(
  AppDatabase db,
  SyncRepository sync, {
  required int now,
}) async {
  final rows = await db.customSelect('''
    SELECT d.id AS id FROM dives d
    JOIN trips t ON t.id = d.trip_id
    WHERE t.start_date IS NULL OR t.end_date IS NULL
  ''').get();
  if (rows.isEmpty) return const [];
  return stretchTripsToCoverDives(db, sync, [
    for (final r in rows) r.read<String>('id'),
  ], now: now);
}
