import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/trips/data/side_trip_sql.dart';
import 'package:submersion/features/trips/domain/entities/dive_candidate.dart';

/// The query behind `TripRepository.findCandidateDivesForTrip`, kept apart
/// so the repository stays under the file size limit.

const _log = LoggerService('tripCandidateDives');

/// Dives of [diverId] within [startDate] to [endDate] (the whole last day)
/// that are either on no trip or on a trip other than [tripId], in date
/// order, each with the trip it is on now.
Future<List<DiveCandidate>> findTripCandidateDives(
  AppDatabase db, {
  required String tripId,
  required DateTime startDate,
  required DateTime endDate,
  required String diverId,
}) async {
  // stats-scope-exempt: trip assignment candidates, a list the diver picks
  // from. Here, not above the function: the census reads `try {` at this
  // indent as a member of its own.
  try {
    _log.info('Scanning for candidate dives: $startDate - $endDate');
    final startMs = startDate.millisecondsSinceEpoch;
    final endMs = DateTime(
      endDate.year,
      endDate.month,
      endDate.day,
      23,
      59,
      59,
      999,
    ).millisecondsSinceEpoch;

    final rows = await db
        .customSelect(
          '''
        SELECT d.id as dive_id, t.id as other_trip_id, t.name as other_trip_name
        FROM dives d
        LEFT JOIN trips t ON d.trip_id = t.id AND d.trip_id != ?
        WHERE d.dive_date_time >= ? AND d.dive_date_time <= ?
          AND d.diver_id = ?
          AND (d.trip_id IS NULL OR d.trip_id != ?)
          -- A side trip's dives are already the larger trip's (#3658).
          AND (d.trip_id IS NULL OR d.trip_id NOT IN (${sideTripIdsSql('?')}))
        ORDER BY d.dive_date_time ASC
      ''',
          variables: [
            Variable.withString(tripId),
            Variable.withInt(startMs),
            Variable.withInt(endMs),
            Variable.withString(diverId),
            Variable.withString(tripId),
            Variable.withString(tripId),
          ],
        )
        .get();

    if (rows.isEmpty) return [];

    // The assignment dialog lists these, so a wide date range decodes samples
    // only for a dive whose row needs them (issue #3831).
    final diveIds = rows.map((r) => r.data['dive_id'] as String).toList();
    final dives = await DiveRepository().getDivesByIdsWithoutSamples(diveIds);
    final diveMap = {for (final d in dives) d.id: d};

    // In the query's order.
    final candidates = <DiveCandidate>[
      for (final row in rows)
        if (diveMap[row.data['dive_id'] as String] case final dive?)
          DiveCandidate(
            dive: dive,
            currentTripId: row.data['other_trip_id'] as String?,
            currentTripName: row.data['other_trip_name'] as String?,
          ),
    ];

    _log.info('Found ${candidates.length} candidate dives');
    return candidates;
  } catch (e, stackTrace) {
    _log.error(
      'Failed to find candidate dives',
      error: e,
      stackTrace: stackTrace,
    );
    rethrow;
  }
}
