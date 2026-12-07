import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/health_export_version.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';

/// What saving a dive to Apple Health needs beyond the dive itself.
class DiveExportFacts {
  const DiveExportFacts({
    required this.syncVersion,
    required this.recordedByAppleWatch,
    this.diverId,
  });

  /// The later of the dive's and its site's versions (see
  /// [healthExportRowVersion]).
  final int syncVersion;

  /// Whether the diver's Apple Watch is one of the dive's computers: its
  /// workout is in Health already.
  final bool recordedByAppleWatch;

  /// The diver the dive belongs to, if any.
  final String? diverId;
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
  for (final chunk in seriesIdChunks(diveIds.toSet().toList())) {
    final marks = List.filled(chunk.length, '?').join(', ');
    final rows = await db
        .customSelect(
          'SELECT d.id AS id, $healthExportVersionColumns, '
          '$appleWatchRecordedSql AS watch, d.diver_id AS diver_id '
          'FROM dives d $healthExportSiteJoin WHERE d.id IN ($marks)',
          variables: [
            ...appleWatchVariables,
            for (final id in chunk) Variable<String>(id),
          ],
          readsFrom: {
            db.dives,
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
        ),
    });
  }
  return facts;
}
