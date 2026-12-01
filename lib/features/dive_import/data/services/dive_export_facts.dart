import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart'
    as domain;

/// What saving a dive to Apple Health needs beyond the dive itself.
class DiveExportFacts {
  const DiveExportFacts({
    required this.syncVersion,
    required this.recordedByAppleWatch,
  });

  /// The dive's `updated_at`, in epoch milliseconds.
  final int syncVersion;

  /// Whether the diver's Apple Watch is one of the dive's computers: its
  /// workout is in Health already.
  final bool recordedByAppleWatch;
}

/// [DiveExportFacts] for [diveId], or null when the dive is gone.
Future<DiveExportFacts?> readDiveExportFacts(
  AppDatabase db,
  String diveId,
) async {
  final rows = await db
      .customSelect(
        'SELECT d.updated_at AS version, EXISTS ('
        'SELECT 1 FROM dive_computers c '
        'WHERE c.manufacturer = ? AND c.model = ? AND ('
        'c.id = d.computer_id OR c.id IN ('
        'SELECT s.computer_id FROM dive_data_sources s '
        'WHERE s.dive_id = d.id))'
        ') AS watch '
        'FROM dives d WHERE d.id = ?',
        variables: [
          const Variable<String>(domain.DiveComputer.appleWatchManufacturer),
          const Variable<String>(domain.DiveComputer.appleWatchModel),
          Variable<String>(diveId),
        ],
        readsFrom: {db.dives, db.diveComputers, db.diveDataSources},
      )
      .get();
  if (rows.isEmpty) return null;
  return DiveExportFacts(
    syncVersion: rows.first.read<int>('version'),
    recordedByAppleWatch: rows.first.read<bool>('watch'),
  );
}
