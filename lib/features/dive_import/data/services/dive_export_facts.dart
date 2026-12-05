import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/health_export_version.dart';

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
) async {
  final rows = await db
      .customSelect(
        'SELECT $healthExportVersionColumns, '
        '$appleWatchRecordedSql AS watch, d.diver_id AS diver_id '
        'FROM dives d $healthExportSiteJoin WHERE d.id = ?',
        variables: [...appleWatchVariables, Variable<String>(diveId)],
        readsFrom: {
          db.dives,
          db.diveSites,
          db.diveComputers,
          db.diveDataSources,
        },
      )
      .get();
  if (rows.isEmpty) return null;
  return DiveExportFacts(
    syncVersion: readHealthExportVersion(rows.first),
    recordedByAppleWatch: rows.first.read<bool>('watch'),
    diverId: rows.first.readNullable<String>('diver_id'),
  );
}
