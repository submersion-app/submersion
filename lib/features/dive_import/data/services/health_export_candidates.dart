import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/health_export_version.dart';

/// A dive the automatic export may save, with its version (see
/// [readHealthExportVersion]).
typedef HealthExportCandidate = ({String id, int syncVersion});

/// The dives of [diverId] that started at or after [since] (a
/// wall-clock-UTC value, as dives store it) and that Apple Health may hold:
/// not planned, not drafts, not from Apple Health, and not also recorded by
/// the diver's Apple Watch. Oldest first.
Future<List<HealthExportCandidate>> readHealthExportCandidates(
  AppDatabase db, {
  required String diverId,
  required DateTime since,
}) async {
  final rows = await db
      .customSelect(
        'SELECT d.id AS id, $healthExportVersionColumns '
        'FROM dives d $healthExportSiteJoin '
        'WHERE d.diver_id = ? AND d.is_planned = 0 AND d.is_draft = 0 '
        "AND COALESCE(d.import_source, '') != 'appleWatch' "
        'AND COALESCE(d.entry_time, d.dive_date_time) >= ? '
        'AND NOT $appleWatchRecordedSql '
        'ORDER BY COALESCE(d.entry_time, d.dive_date_time), d.id',
        variables: [
          Variable<String>(diverId),
          Variable<int>(since.millisecondsSinceEpoch),
          ...appleWatchVariables,
        ],
        readsFrom: {
          db.dives,
          db.diveSites,
          db.diveComputers,
          db.diveDataSources,
        },
      )
      .get();
  return [
    for (final row in rows)
      (id: row.read<String>('id'), syncVersion: readHealthExportVersion(row)),
  ];
}
