import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_import/domain/services/dive_workout_mapper.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart'
    show GeoPoint;
import 'package:submersion/features/dive_import/data/services/health_export_version.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';

/// What saving a dive to Apple Health needs beyond the dive itself.
class DiveExportFacts {
  const DiveExportFacts({
    required this.syncVersion,
    required this.recordedByAppleWatch,
    this.diverId,
    this.energyRevision,
  });

  /// The later of the dive's and its site's versions (see
  /// [healthExportRowVersion]).
  final int syncVersion;

  /// Whether the diver's Apple Watch is one of the dive's computers: its
  /// workout is in Health already.
  final bool recordedByAppleWatch;

  /// The diver the dive belongs to, if any.
  final String? diverId;

  /// Local input revisions only. Never store weight or kcal in preferences.
  final String? energyRevision;
}

/// [DiveExportFacts] for [diveId], or null when the dive is gone.
Future<DiveExportFacts?> readDiveExportFacts(
  AppDatabase db,
  String diveId,
) async => (await readDiveExportFactsFor(db, [diveId]))[diveId];

/// [DiveExportFacts] for each of [diveIds] still in the log, by dive id, in
/// a few queries rather than one per dive. A dive that is gone is left out.
Future<Map<String, DiveExportFacts>> readDiveExportFactsFor(
  AppDatabase db,
  Iterable<String> diveIds,
) async {
  final facts = <String, DiveExportFacts>{};
  for (final chunk in seriesIdChunks(diveIds.toSet().toList(), size: 300)) {
    final marks = List.filled(chunk.length, '?').join(', ');
    // Stored dive clocks are local wall times. Resolve them in a batch
    // before comparing them with absolute weight measurement timestamps.
    final clocks = await db
        .customSelect(
          '''SELECT d.id, COALESCE(d.entry_time,d.dive_date_time) AS clock,
         d.entry_latitude, d.entry_longitude, s.latitude, s.longitude
         FROM dives d $healthExportSiteJoin WHERE d.id IN ($marks)''',
          variables: [for (final id in chunk) Variable<String>(id)],
        )
        .get();
    if (clocks.isEmpty) continue;
    final pairs = List.filled(clocks.length, '(?,?)').join(', ');
    final rows = await db
        .customSelect(
          'WITH starts(id, instant) AS (VALUES $pairs) SELECT d.id AS id, $healthExportVersionColumns, '
          '''$appleWatchRecordedSql AS watch, d.diver_id AS diver_id,
          CASE
            WHEN EXISTS (SELECT 1 FROM dive_energy_records e WHERE e.dive_id=d.id
              AND e.provenance IN ('imported','measured')) THEN 'external'
            ELSE COALESCE(
              (SELECT 'manual:' || e.updated_at FROM dive_energy_records e
                WHERE e.dive_id=d.id AND e.provenance='manual'),
              (SELECT 'weight:' || w.id || ':' || w.updated_at FROM diver_weight_entries w
                WHERE w.diver_id=d.diver_id AND w.measured_at <= starts.instant
                ORDER BY w.measured_at DESC, w.updated_at DESC, w.id DESC LIMIT 1),
              (SELECT 'estimate:' || MAX(e.updated_at) FROM dive_energy_records e
                WHERE e.dive_id=d.id AND e.provenance='estimated')
            )
          END AS energy_revision '''
          'FROM dives d JOIN starts ON starts.id = d.id $healthExportSiteJoin',
          variables: [
            for (final row in clocks) ...[
              Variable<String>(row.read<String>('id')),
              Variable<int>(_startMillis(row)),
            ],
            ...appleWatchVariables,
          ],
          readsFrom: {
            db.dives,
            db.diveEnergyRecords,
            db.diverWeightEntries,
            db.diveSites,
            db.diveComputers,
            db.diveDataSources,
          },
        )
        .get();
    facts.addAll({
      for (final row in rows)
        row.read<String>('id'): DiveExportFacts(
          syncVersion: readHealthExportVersion(row),
          recordedByAppleWatch: row.read<bool>('watch'),
          diverId: row.readNullable<String>('diver_id'),
          energyRevision: row.readNullable<String>('energy_revision'),
        ),
    });
  }
  return facts;
}

int _startMillis(QueryRow row) {
  GeoPoint? position(String prefix) {
    final lat = row.readNullable<double>('${prefix}latitude');
    final lon = row.readNullable<double>('${prefix}longitude');
    return lat == null || lon == null ? null : GeoPoint(lat, lon);
  }

  final read = const DiveWorkoutMapper().instantReader(
    position('entry_') ?? position(''),
  );
  return read(
    wallClockUtcFromMillis(row.read<int>('clock')),
  ).millisecondsSinceEpoch;
}
