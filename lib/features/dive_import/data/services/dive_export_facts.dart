import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_import/domain/services/dive_workout_mapper.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart'
    show GeoPoint;
import 'package:submersion/features/dive_import/data/services/health_export_version.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/divers/data/repositories/diver_weight_entry_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';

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
  final weights = DiverWeightEntryRepository(db);
  final weightsOf = <String, List<DiverWeightEntry>>{};
  for (final chunk in seriesIdChunks(diveIds.toSet().toList(), size: 300)) {
    final marks = List.filled(chunk.length, '?').join(', ');
    String energy(String provenance) =>
        "FROM dive_energy_records e WHERE e.dive_id = d.id "
        "AND e.provenance = '$provenance'";
    final rows = await db
        .customSelect(
          'SELECT d.id AS id, $healthExportVersionColumns, '
          '$appleWatchRecordedSql AS watch, $appleWatchNamedSql AS watch_named, '
          'EXISTS (SELECT 1 FROM dive_data_sources s4 '
          'WHERE s4.dive_id = d.id) AS has_sources, '
          'd.diver_id AS diver_id, '
          'COALESCE(d.entry_time, d.dive_date_time) AS clock, '
          'd.entry_latitude, d.entry_longitude, s.latitude, s.longitude, '
          "EXISTS (SELECT 1 ${energy('measured')}) AS measured, "
          "EXISTS (SELECT 1 ${energy('imported')}) AS imported, "
          "(SELECT MAX(e.updated_at) ${energy('manual')}) AS manual_at, "
          "(SELECT MAX(e.updated_at) ${energy('estimated')}) AS estimated_at "
          'FROM dives d $healthExportSiteJoin WHERE d.id IN ($marks)',
          variables: [
            ...appleWatchVariables,
            ...appleWatchNameVariables,
            for (final id in chunk) Variable<String>(id),
          ],
          readsFrom: {
            db.dives,
            db.diveEnergyRecords,
            db.diveSites,
            db.diveComputers,
            db.diveDataSources,
          },
        )
        .get();
    for (final row in rows) {
      final diverId = row.readNullable<String>('diver_id');
      final history = diverId == null
          ? const <DiverWeightEntry>[]
          : weightsOf[diverId] ??= await weights.getEntriesForDiver(diverId);
      facts[row.read<String>('id')] = DiveExportFacts(
        syncVersion: readHealthExportVersion(row),
        recordedByAppleWatch: row.read<bool>('watch'),
        diverId: diverId,
        energyRevision: _energyRevision(row, history),
      );
    }
  }
  return facts;
}

/// What the dive's calories come from and when that last changed, or
/// 'external' when Health has them already. [history] is its diver's weights,
/// newest first.
String? _energyRevision(QueryRow row, List<DiverWeightEntry> history) {
  if (_hasExternalEnergy(row)) return 'external';
  final manualAt = row.readNullable<int>('manual_at');
  if (manualAt != null) return 'manual:$manualAt';
  // Stored dive clocks are local wall times, and a weight's date an instant.
  final start = _startOf(row);
  final weight = history.where((w) => !w.measuredAt.isAfter(start)).firstOrNull;
  if (weight != null) {
    return 'weight:${weight.id}:${weight.updatedAt.millisecondsSinceEpoch}';
  }
  final estimatedAt = row.readNullable<int>('estimated_at');
  return estimatedAt == null ? null : 'estimate:$estimatedAt';
}

/// Whether the dive's energy is Health's own. Imported energy is, while the
/// Apple Watch recording it came with is on the dive. Energy never syncs, so a
/// recording split off or removed on another device leaves it here. A dive
/// with no sources was never merged, and its energy is its own.
bool _hasExternalEnergy(QueryRow row) =>
    row.read<bool>('measured') ||
    row.read<bool>('imported') &&
        (row.read<bool>('watch') ||
            row.read<bool>('watch_named') ||
            !row.read<bool>('has_sources'));

DateTime _startOf(QueryRow row) {
  GeoPoint? position(String prefix) {
    final lat = row.readNullable<double>('${prefix}latitude');
    final lon = row.readNullable<double>('${prefix}longitude');
    return lat == null || lon == null ? null : GeoPoint(lat, lon);
  }

  final read = const DiveWorkoutMapper().instantReader(
    position('entry_') ?? position(''),
  );
  return read(wallClockUtcFromMillis(row.read<int>('clock')));
}
