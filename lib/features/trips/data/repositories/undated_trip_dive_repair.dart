import 'package:drift/drift.dart' show Variable;

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/checklists/data/repositories/checklist_due_offsets.dart';
import 'package:submersion/features/trips/data/side_trip_sql.dart';
import 'package:submersion/features/trips/data/repositories/trip_date_stretch.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart' as domain;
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
  // The dives each trip counts: its own and its side trips' (issue #5287),
  // joined on an indexed trip_id rather than a scope per trip.
  final rows = await db.customSelect('''
    SELECT DISTINCT d.id AS id FROM trips t
    ${tripDivesJoinSql(tripAlias: 't', diveAlias: 'd', joinKind: '')}
    WHERE t.start_date IS NULL OR t.end_date IS NULL
  ''').get();
  if (rows.isEmpty) return const [];
  return stretchTripsToCoverDives(db, sync, [
    for (final r in rows) r.read<String>('id'),
  ], now: now);
}

/// What a save of [trip]'s row leaves to do about its dates (issue #5287):
/// a trip with dates fills the checklist due dates its template offsets
/// name. One with none loses those due dates, to be filled again from its
/// next start, and if it still holds dives takes their days, since dives
/// win. Run inside the save's transaction; stamped for sync.
Future<void> afterTripDatesSaved(
  AppDatabase db,
  SyncRepository sync,
  domain.Trip trip, {
  required int now,
}) async {
  if (trip.startDate case final start?) {
    await fillChecklistDueDatesFromOffsets(
      db,
      trip.id,
      start,
      sync: sync,
      now: now,
    );
    return;
  }
  // Template due dates count back from a start the trip no longer has.
  await clearChecklistDueDatesFromOffsets(
    db,
    trip.id,
    null,
    sync: sync,
    now: now,
  );
  // Its own dives and its side trips', the dives it counts.
  final diveIds = [
    for (final row
        in await db
            .customSelect(
              'SELECT d.id AS id FROM dives d '
              'WHERE ${tripDivesScopeSql('d', '?1')}',
              variables: [Variable.withString(trip.id)],
            )
            .get())
      row.read<String>('id'),
  ];
  await stretchTripsToCoverDives(db, sync, diveIds, now: now);
}
