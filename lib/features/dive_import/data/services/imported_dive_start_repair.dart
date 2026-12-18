import 'package:drift/drift.dart' show TableUpdate;

import 'package:submersion/core/services/change_log/unlogged_dive_start_time_repair.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';

// The importer's own name, so its log lines stay with the import's.
const _log = LoggerService('UddfEntityImporter');

/// Starts each of [diveIds], dives an import just wrote, at its entry time
/// where the v443 repair would (issue #5702).
///
/// A backup taken after a fill can hold a filled dive's planned start beside
/// the computer's entry time. Called once the import's sources are back, so
/// the repair reads the dives as a peer's sync apply would, and this device
/// keeps what every other one leaves. An importer driven by repositories
/// with no database behind them has none to read.
///
/// Never fails the import: the dives are written, and losing this repair
/// costs only their start, which the next sync apply touching them repairs.
Future<void> repairImportedDiveStarts(Iterable<String> diveIds) async {
  final db = DatabaseService.instance.databaseOrNull;
  if (db == null) return;
  try {
    // Raw SQL, which Drift's streams do not see: tell open screens, as the
    // sync apply does.
    if (await repairDiveStartTimesUnlogged(db, diveIds: diveIds) > 0) {
      db.notifyUpdates({TableUpdate.onTable(db.dives)});
    }
  } catch (e, stackTrace) {
    _log.warning(
      'Repairing imported dive starts failed (non-fatal)',
      error: e,
      stackTrace: stackTrace,
    );
  }
}
