import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/backup/data/services/backup_origin.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/data/services/cloud_backup_history.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

// =============================================================================
// History
// =============================================================================

/// Backup history sorted newest-first, plus the backups in the connected
/// cloud folder that the local history has no record of (issue #3214: after a
/// fresh install the local history is empty, the cloud copies are not).
///
/// Auto-disposed so every visit to the backup page lists the cloud folder
/// afresh. Signing in changes no provider state this could watch (Cloud Sync
/// selects the provider before authenticating, and a re-sign-in to the same
/// provider selects nothing), so a cached signed-out listing would otherwise
/// hide the cloud backups until something else invalidated it.
final backupHistoryProvider = FutureProvider.autoDispose<List<BackupRecord>>((
  ref,
) async {
  final service = ref.watch(backupServiceProvider);
  // Started first so the listing overlaps the local read. Not joined with a
  // record `.wait`, which would wrap a history failure in ParallelWaitError
  // and hide the real message; getCloudBackups never throws, so leaving it
  // unawaited on that path cannot surface an unhandled error.
  final cloudFiles = service.getCloudBackups();
  final history = await service.getValidatedBackupHistory();
  final listing = await cloudFiles;
  final listedIds = {for (final f in listing) f.id};
  return [
    for (final r in markPinnedOnAnotherDevice(
      mergeCloudBackups(
        history,
        listing,
        accountId: await service.cloudCopyAccountId(),
      ),
      listing,
      thisDeviceId: await service.thisDeviceIdOrNull(),
    ))
      listedIds.contains(r.cloudFileId) ? r.copyWith(cloudCopyListed: true) : r,
  ];
});

/// This device's id as backup names record it, or null when it cannot be
/// read.
///
/// Read again whenever the history reloads or the sync identity changes. The
/// id lives in the database, and a restore reopens the database in place;
/// Reset Sync State and some syncs mint a fresh id without touching the
/// history, and SyncNotifier invalidates [conflictLocalDeviceProvider] after
/// both. An id cached for the life of the Backups page would otherwise
/// label this device's new backups as another device's.
final backupDeviceIdProvider = FutureProvider.autoDispose<String?>((ref) {
  ref.watch(backupHistoryProvider);
  ref.watch(conflictLocalDeviceProvider);
  return ref.watch(backupServiceProvider).thisDeviceIdOrNull();
});

/// Names the device behind each history row (issue #3651). Until the id
/// and the peer names have loaded it knows no devices, so rows show none
/// rather than a guess.
final backupOriginResolverProvider = Provider.autoDispose<BackupOriginResolver>(
  (ref) => BackupOriginResolver(
    thisDeviceId: ref.watch(backupDeviceIdProvider).value,
    peerDeviceNames: ref.watch(peerDeviceNamesProvider).value ?? const {},
  ),
);
