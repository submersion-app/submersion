import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/adopt_replaced_library_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';

/// Run a sync, first handling the two gated cases: a replaced cloud library
/// awaiting adoption, and the device's first library-combining contact with
/// existing cloud data.
///
/// Shared rather than private to the Cloud Sync page because the Home sync
/// chip triggers a sync too. Calling `performSync()` directly from a second
/// entry point would skip these gates -- and the first-contact gate guards an
/// irreversible merge of two libraries, so it must not be bypassable by
/// whichever surface the user happened to tap.
Future<void> runSyncNow(BuildContext context, WidgetRef ref) async {
  if (!demoSealGuard(context, DemoSealedFeature.sync)) {
    return;
  }
  final notifier = ref.read(syncStateProvider.notifier);
  // Read before any await: the diver started this sync and watches it end.
  final haptics = AppHaptics.of(context);
  Future<void> syncAndReport() async {
    await notifier.performSync();
    syncOutcomeHaptics(haptics, ref.read(syncStateProvider).status);
  }

  final replaceInfo = await notifier.libraryReplaceInfo();
  if (replaceInfo != null) {
    if (!context.mounted) return;
    await showAdoptReplacedLibraryDialog(context, ref, replaceInfo);
    return;
  }
  final info = await notifier.firstSyncMergeInfo();
  if (info == null) {
    await syncAndReport();
    return;
  }
  if (!context.mounted) return;
  final l10n = context.l10n;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.settings_cloudSync_firstSync_dialogTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.settings_cloudSync_firstSync_dialogContent(
                info.peerFileCount,
                info.localDiveCount,
              ),
            ),
            const SizedBox(height: 12),
            // Merge is the only action here on purpose; the alternative is
            // a fleet-wide wipe and does not belong one tap away in a
            // dialog that appears routinely. Name where it lives instead.
            Text(l10n.settings_cloudSync_firstSync_replaceHint),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.settings_cloudSync_firstSync_dialogConfirm),
        ),
      ],
    ),
  );
  if (confirmed == true) {
    await syncAndReport();
  }
}

/// The haptic for a sync the diver started, by the [status] it ended in
/// (issue #5715): the success taps when it went through, a warning when it
/// failed or left conflicts to resolve. A sync still running (one queued
/// behind another) gives nothing yet.
@visibleForTesting
void syncOutcomeHaptics(AppHaptics haptics, SyncStatus status) {
  switch (status) {
    case SyncStatus.idle || SyncStatus.success:
      haptics.success();
    case SyncStatus.error || SyncStatus.hasConflicts:
      haptics.warning();
    case SyncStatus.syncing:
      break;
  }
}
