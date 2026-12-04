import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/data/services/cross_device_retention.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/providers/cross_device_retention_providers.dart';
import 'package:submersion/features/backup/presentation/widgets/cross_device_retention_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Turns "count backups from all devices" on or off (issue #3503). Turning it
/// on lists what the folder would lose and, once the diver confirms, removes
/// exactly that right away. Off just turns it off.
Future<void> setCrossDeviceRetention(
  BuildContext context,
  WidgetRef ref,
  bool on,
) async {
  final notifier = ref.read(backupSettingsProvider.notifier);
  if (!on) return notifier.setCrossDeviceRetentionAccount(null);
  final service = ref.read(backupServiceProvider);
  final key = await service.crossDeviceRetentionAccountKey();
  if (!context.mounted) return;
  await _confirmThenPrune(
    context,
    ref,
    keepCount: ref.read(backupSettingsProvider).retentionCount,
    // The number is unchanged, so this device's history is within it.
    ownHistory: false,
    acrossDevices: true,
    save: () => notifier.setCrossDeviceRetentionAccount(key),
  );
}

/// Saves a new "Keep" number. Lowering it asks first when that removes
/// anything: this device's backups past the new number (issue #5304) and,
/// with the switch on, the cloud folder's. On confirm it is saved and exactly
/// the listed backups go right away; Cancel keeps the old number. Anything
/// else is saved as before.
Future<void> changeRetentionCount(
  BuildContext context,
  WidgetRef ref,
  int count,
) async {
  // A cross-device change in flight lists or prunes with the number it read;
  // no new number is saved under it, not even a higher one (PR #5305 review).
  // The tile is disabled meanwhile; this covers a picker opened just before.
  if (ref.read(crossDeviceRetentionBusyProvider)) return;
  final notifier = ref.read(backupSettingsProvider.notifier);
  final lowering = count < ref.read(backupSettingsProvider).retentionCount;
  if (!lowering) return notifier.setRetentionCount(count);
  // A running backup ends with its own prune of the same history; the tile
  // is disabled meanwhile, this covers a picker opened just before.
  if (_backupRunning(ref)) return;
  final service = ref.read(backupServiceProvider);
  final acrossDevices = await service.crossDeviceRetentionActive();
  // Either may have started during that wait; the save below must not go
  // under it (PR #5305 review). A page closed meanwhile saves as before.
  if (context.mounted &&
      (ref.read(crossDeviceRetentionBusyProvider) || _backupRunning(ref))) {
    return;
  }
  if (!acrossDevices && service.previewOwnRetention(count).isEmpty) {
    return notifier.setRetentionCount(count);
  }
  if (!context.mounted) return;
  await _confirmThenPrune(
    context,
    ref,
    keepCount: count,
    ownHistory: true,
    acrossDevices: acrossDevices,
    save: () => notifier.setRetentionCount(count),
  );
}

/// Previews a prune to [keepCount], asks when it would remove anything, and
/// on a yes (or when there is nothing to remove) calls [save], then removes
/// exactly the listed backups. [ownHistory] covers this device's history,
/// [acrossDevices] the cloud folder; a folder that cannot be read changes
/// nothing.
///
/// One at a time: a change started while another is still listing or
/// pruning does nothing, so two plans can never both apply.
Future<void> _confirmThenPrune(
  BuildContext context,
  WidgetRef ref, {
  required int keepCount,
  required bool ownHistory,
  required bool acrossDevices,
  required Future<void> Function() save,
}) async {
  final busy = ref.read(crossDeviceRetentionBusyProvider.notifier);
  if (ref.read(crossDeviceRetentionBusyProvider)) return;
  busy.set(true);
  try {
    await _confirmThenPruneOnce(
      context,
      ref,
      keepCount: keepCount,
      ownHistory: ownHistory,
      acrossDevices: acrossDevices,
      save: save,
    );
  } finally {
    busy.set(false);
  }
}

Future<void> _confirmThenPruneOnce(
  BuildContext context,
  WidgetRef ref, {
  required int keepCount,
  required bool ownHistory,
  required bool acrossDevices,
  required Future<void> Function() save,
}) async {
  final service = ref.read(backupServiceProvider);
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;
  CrossDeviceRetentionPlan? plan;
  if (acrossDevices) {
    plan = await service.previewCrossDeviceRetention(keepCount);
    if (!context.mounted) return;
    if (plan == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.backup_retention_listFailed)),
      );
      return;
    }
  }
  final listed = plan;
  // Read after the listing, so a backup that finished meanwhile is seen.
  List<BackupRecord> ownPreview() => ownHistory
      ? service.previewOwnRetention(keepCount)
      : const <BackupRecord>[];
  var local = ownPreview();
  // This device's prune removes these cloud copies with their records.
  plan = listed?.withoutFileIds({for (final r in local) ?r.cloudFileId});
  while (local.isNotEmpty || !(plan?.isEmpty ?? true)) {
    final confirmed = await showRetentionConfirmDialog(
      context,
      keepCount: keepCount,
      cloudPlan: plan,
      local: local,
    );
    if (!confirmed) return;
    // A backup that ended while the dialog was open pruned with the old
    // number, so one more of this device's backups may now be past the new
    // one. Anything not shown yet is asked about before the number is saved
    // (PR #5305 review).
    final fresh = ownPreview();
    final shown = {for (final r in local) r.id};
    if (fresh.every((r) => shown.contains(r.id))) break;
    if (!context.mounted) return;
    local = fresh;
    plan = listed?.withoutFileIds({for (final r in local) ?r.cloudFileId});
  }
  await save();
  // A backup started while the dialog was open prunes the history itself;
  // the next one applies the number just saved.
  final removedHere = _backupRunning(ref)
      ? 0
      : await service.applyOwnRetention(local, keepCount);
  final removedThere = plan == null
      ? 0
      : await service.applyCrossDeviceRetention(plan);
  final removed = removedHere + removedThere;
  if (removed > 0) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          removedHere > 0
              ? l10n.backup_retention_removedOld(removed)
              : l10n.backup_retention_removed(removed),
        ),
      ),
    );
  }
  // The page may have closed while the folder was pruned.
  if (context.mounted) ref.invalidate(backupHistoryProvider);
}

/// Whether a backup, restore or delete of this app is in flight (issue #5304).
bool _backupRunning(WidgetRef ref) =>
    ref.read(backupOperationProvider).status ==
    BackupOperationStatus.inProgress;
