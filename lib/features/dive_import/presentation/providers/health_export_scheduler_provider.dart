import 'dart:async';

import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_import/data/services/health_export_scheduler.dart';
import 'package:submersion/features/dive_import/data/services/health_export_sweep.dart';
import 'package:submersion/features/dive_import/presentation/health_auto_export.dart';

/// The one gate every sweep to Apple Health passes through (issue #2931):
/// the automatic runs after a dive change, on launch and on resume, and the
/// settings' runs when saving is turned on or reaches back to earlier dives.
/// Two sweeps at once could save one dive twice.
final healthExportSchedulerProvider = Provider<HealthExportScheduler>((ref) {
  final scheduler = HealthExportScheduler(
    run: () async {
      await sweepHealthExport(ref.read);
    },
  );
  ref.onDispose(scheduler.dispose);
  return scheduler;
});

/// One sweep now, once no other is going, reporting [onProgress] and
/// answering how it went. Null off iOS.
Future<HealthExportSweepResult?> runHealthExportNow(
  ProviderContainer container, {
  void Function(int done, int total)? onProgress,
}) => container
    .read(healthExportSchedulerProvider)
    .runExclusive(() => runHealthAutoExport(container, onProgress: onProgress));

/// Fires on every write that can change what a dive saves to Health: the
/// dive itself, its dive site, whose position places the workout, and its
/// computers and data sources, which say whether an Apple Watch recorded it
/// (a sync writes those rows without touching the dive).
Stream<void> healthExportChanges(AppDatabase db) => db.tableUpdates(
  TableUpdateQuery.onAllTables([
    db.dives,
    db.diveEnergyRecords,
    db.diverWeightEntries,
    db.diveSites,
    db.diveComputers,
    db.diveDataSources,
  ]),
);

/// Points [scheduler] at the changes of the database [service] has open,
/// and again at each new one it installs (a storage move, a restore), so it
/// never listens to a closed connection. Cancel the answer to stop.
StreamSubscription<int> followHealthExportChanges(
  HealthExportScheduler scheduler,
  DatabaseService service,
) {
  void followCurrent() {
    // Not `database`, which throws while a storage move runs: the move
    // installs its new instance before it ends, and only a table-update
    // stream is opened here, no query.
    final AppDatabase db;
    try {
      db = service.databaseForMigration;
    } on StateError {
      return; // Nothing open yet; the first install fires a change.
    }
    scheduler.follow(healthExportChanges(db));
  }

  final reopened = service.generationChanges.listen((_) => followCurrent());
  followCurrent();
  return reopened;
}
