import 'package:flutter/material.dart';

import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/accounts/account_group.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/features/backup/presentation/providers/backup_copy_providers.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_copy_place.dart';
import 'package:submersion/features/settings/presentation/providers/account_group_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/accounts/account_group_tile.dart';
import 'package:submersion/features/settings/presentation/widgets/accounts/account_sheet.dart';
import 'package:submersion/features/settings/presentation/widgets/sync/sync_using_row.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/tile_subtitle_action.dart';
import 'package:submersion/features/settings/domain/data_health/feature_health.dart';
import 'package:submersion/features/settings/presentation/providers/data_health_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/accounts/sign_in_again.dart';
import 'package:submersion/features/settings/presentation/widgets/accounts/sign_in_again_button.dart';
import 'package:submersion/features/settings/presentation/widgets/data_health/health_marked_title.dart';
import 'package:submersion/features/settings/presentation/widgets/data_health/health_text.dart';

/// "Copy to {account}" with Change, or "No copy off this device" with
/// Choose an account (spec section 8.2). The sheet offers every account
/// sync could use, plus no copy at all.
class BackupCopyRow extends ConsumerWidget {
  const BackupCopyRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // Held for _change: with the copy off the target reads no accounts, and
    // an account read nothing holds is disposed mid-probe (issue #3780).
    ref.listen(accountGroupsProvider, (_, _) {});
    final async = ref.watch(backupCopyTargetProvider);
    final target = async.value;
    if (target == null) {
      return ListTile(
        leading: const Icon(Icons.cloud_outlined),
        title: Text(
          async.hasError
              ? l10n.settings_connectedAccounts_loadError
              : l10n.settings_data_status_checking,
        ),
      );
    }
    // hasAccount: whether the copy names an account (Change) or not
    // (Choose an account). place: where in that account the copies are
    // kept (issue #5411), from the group's location for the row, which
    // falls back to this device's saved config when the roster has none.
    final (icon, title, detail, place, hasAccount) = switch (target) {
      CopyFollowsSync(group: final g?) => (
        accountKindIcon(g.kind),
        l10n.settings_backups_copyTo(g.label),
        l10n.settings_backups_copySameAsSync,
        backupCopyPlaceText(l10n, g.kind, switch (g.syncRowHere) {
          final row? => g.locationOf(row.id),
          null => null,
        }),
        true,
      ),
      CopyToAccount(:final group, :final row) => (
        accountKindIcon(group.kind),
        l10n.settings_backups_copyTo(group.label),
        accountStateText(l10n, group.statusOf(row.id) ?? group.status),
        backupCopyPlaceText(l10n, group.kind, group.locationOf(row.id)),
        true,
      ),
      CopyAccountGone() => (
        Icons.cloud_off_outlined,
        l10n.settings_backups_copyAccountGone,
        null,
        null,
        false,
      ),
      CopyFollowsSync() || NoCopy() => (
        Icons.cloud_off_outlined,
        l10n.settings_backups_noCopy,
        null,
        null,
        false,
      ),
    };
    // A copy that did not arrive says so here, beside its account, so the
    // mark has words; one that needs a sign-in also offers it (#4561).
    final missing = findingFor(ref.watch(backupHealthProvider), const {
      HealthReason.backupCloudSignIn,
      HealthReason.backupCloudCopyMissing,
    });
    return ListTile(
      key: const Key('backup-copy'),
      leading: Icon(icon),
      title: HealthMarkedTitle(
        title: Text(title),
        feature: DataFeature.backup,
        reasons: const {
          HealthReason.backupCloudCopyMissing,
          HealthReason.backupCloudSignIn,
          HealthReason.backupNoOffDeviceCopy,
        },
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (detail != null) Text(detail),
          if (place != null) Text(place),
          if (missing != null)
            Text(healthReasonText(l10n, missing, DateTime.now())),
          if (missing?.reason == HealthReason.backupCloudSignIn)
            SignInAgainButton(
              feature: DataFeature.backup,
              onPressed: (group) => signInAgain(context, ref, group),
            ),
          TileSubtitleAction(
            actionKey: const Key('backup-copy-change'),
            label: hasAccount
                ? l10n.settings_sync_change
                : l10n.settings_backups_chooseAccount,
            onPressed: () => _change(context, ref, target),
          ),
        ],
      ),
    );
  }

  Future<void> _change(
    BuildContext context,
    WidgetRef ref,
    BackupCopyTarget current,
  ) async {
    final l10n = context.l10n;
    final List<AccountGroup> groups;
    try {
      groups = await ref.read(accountGroupsProvider.future);
    } on Object {
      if (context.mounted) showAccountsLoadFailed(context, ref);
      return;
    }
    if (!context.mounted) return;
    final choice = await showAccountOrNoneSheet(
      context,
      noneLabel: l10n.settings_backups_noCopy,
      noneSelected:
          current is NoCopy ||
          (current is CopyFollowsSync && current.group == null),
      allowedKinds: syncAccountKinds,
      currentKey: switch (current) {
        CopyFollowsSync(:final group) => group?.key,
        CopyToAccount(:final group) => group.key,
        _ => null,
      },
    );
    if (choice == null || !context.mounted) return;
    final applied = await applyBackupCopyChoice(
      ref,
      choice,
      syncGroup: groups.syncing,
    );
    // No keys for the server here, or the keychain or roster refused: the
    // copy stays where it was, and the diver hears the one step that fixes
    // the common case.
    if (!applied && choice is ChoseAccount && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.settings_accounts_signInTo(choice.group.label)),
        ),
      );
    }
  }
}

/// Writes where the backup copy goes for [choice]: no copy, the account
/// sync uses ([syncGroup], so the copy follows sync), or any other account,
/// which pins the copy to it. False when an own server's row could not be
/// made here (no keys, or the keychain or roster refused); nothing changes
/// then.
Future<bool> applyBackupCopyChoice(
  WidgetRef ref,
  AccountSheetChoice choice, {
  AccountGroup? syncGroup,
}) async {
  final backup = ref.read(backupSettingsProvider.notifier);
  switch (choice) {
    case ChoseNone():
      await backup.setNoCopy();
    case ChoseAccount(:final group) when group.key == syncGroup?.key:
      await backup.setCopyFollowsSync();
    case ChoseAccount(:final group):
      final ConnectedAccount row;
      try {
        row = await backupCopyRowOf(ref, group);
      } on Object {
        return false;
      }
      await backup.setCopyTo(row);
  }
  return true;
}

/// The row a backup copy goes through: an own server's sync-folder row,
/// created with the account's keys when it has none yet (spec section 12),
/// else the account's own row. Shared by the main copy and the extra copies
/// (issue #3782).
Future<ConnectedAccount> backupCopyRowOf(
  WidgetRef ref,
  AccountGroup group,
) async {
  if (group.kind == AccountKind.s3 || group.kind == AccountKind.webdav) {
    return ref
        .read(accountGroupServiceProvider)
        .ensureRole(group, AccountRole.sync);
  }
  return group.rowFor(AccountRole.sync) ?? group.rows.first;
}
