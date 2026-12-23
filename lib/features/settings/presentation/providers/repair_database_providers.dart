import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_repair/database_repair_service.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/backup/data/services/browser_backup_download.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

/// Runs a whole repair. The backup it makes carries [backupNote], so the
/// diver can tell it from their own in the backup list.
typedef DatabaseRepairRunner =
    Future<RepairReport> Function({
      required String backupNote,
      void Function(RepairReport progress)? onProgress,
    });

/// A browser has no backup folder, so its library downloads instead; tests
/// replace it.
final browserRepairCopyProvider = Provider<Future<void> Function()>(
  (ref) => downloadLibraryBeforeRepair,
);

final databaseRepairRunnerProvider = Provider<DatabaseRepairRunner>((ref) {
  final backups = ref.watch(backupServiceProvider);
  final sync = ref.watch(syncRepositoryProvider);
  final browser = ref.watch(deviceCapabilitiesProvider).isBrowser;
  final download = ref.watch(browserRepairCopyProvider);
  return ({required backupNote, onProgress}) => DatabaseRepairService(
    db: DatabaseService.instance.database,
    sync: sync,
    backup: browser ? download : () => backups.performBackup(note: backupNote),
  ).run(onProgress: onProgress);
});

/// The Repair database page: how far the repair is, or how it ended. A null
/// [report] is a page whose button has not been pressed yet.
class RepairDatabaseState {
  const RepairDatabaseState({this.report, this.running = false});

  final RepairReport? report;
  final bool running;
}

/// Lives as long as the page, and as long as a repair runs.
final repairDatabaseProvider =
    NotifierProvider.autoDispose<RepairDatabaseNotifier, RepairDatabaseState>(
      RepairDatabaseNotifier.new,
    );

class RepairDatabaseNotifier extends Notifier<RepairDatabaseState> {
  static final _log = LoggerService.forClass(RepairDatabaseNotifier);

  @override
  RepairDatabaseState build() => const RepairDatabaseState();

  Future<void> run({required String backupNote}) async {
    if (state.running) return;
    final link = ref.keepAlive();
    state = RepairDatabaseState(report: RepairReport.waiting(), running: true);
    try {
      final report = await ref.read(databaseRepairRunnerProvider)(
        backupNote: backupNote,
        onProgress: (progress) =>
            state = RepairDatabaseState(report: progress, running: true),
      );
      state = RepairDatabaseState(report: report);
      // The backup it made belongs in the list and in the last backup time.
      ref.read(backupSettingsProvider.notifier).refresh();
      ref.invalidate(backupHistoryProvider);
    } catch (error, stackTrace) {
      // The page cannot be left while a repair runs, so one that threw must
      // not go on looking like one.
      _log.error(
        'Repair database could not run',
        error: error,
        stackTrace: stackTrace,
      );
      state = RepairDatabaseState(report: state.report?.failRest());
    } finally {
      link.close();
    }
  }
}
