import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/accounts/account_group.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/account_sync_providers.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/features/backup/data/services/extra_copy_destination.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/settings/presentation/providers/account_group_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

/// Where the backup copy goes on this device (spec section 8.2).
sealed class BackupCopyTarget {
  const BackupCopyTarget();
}

/// The copy goes to whichever account sync uses; [group] is null when sync
/// has no account here.
final class CopyFollowsSync extends BackupCopyTarget {
  const CopyFollowsSync(this.group);
  final AccountGroup? group;
}

/// The copy goes to [row], the sync-role row of [group].
final class CopyToAccount extends BackupCopyTarget {
  const CopyToAccount(this.group, this.row);
  final AccountGroup group;
  final ConnectedAccount row;
}

/// The copy was pinned to a row the roster no longer has. The preference is
/// kept: switching the copy elsewhere is the diver's choice to make.
final class CopyAccountGone extends BackupCopyTarget {
  const CopyAccountGone(this.accountId);
  final String accountId;
}

/// No copy off this device.
final class NoCopy extends BackupCopyTarget {
  const NoCopy();
}

/// The account [target] sends the copy to, or null when it goes nowhere.
AccountGroup? backupCopyGroupOf(BackupCopyTarget? target) => switch (target) {
  CopyFollowsSync(:final group) => group,
  CopyToAccount(:final group) => group,
  _ => null,
};

/// The sign-in state of the row the copy goes through. A group's own status
/// is its worst row's, and a folder only a library uses must not read as the
/// copy needing a sign-in.
AccountStatus? backupCopyStatusOf(BackupCopyTarget? target) => switch (target) {
  CopyFollowsSync(:final group?) =>
    group.statusOf(group.syncRowHere?.id) ?? group.status,
  CopyToAccount(:final group, :final row) =>
    group.statusOf(row.id) ?? group.status,
  _ => null,
};

/// The row the copy is pinned to while the copy is on; null while it
/// follows sync or is off. A pin left from before the copy was turned off
/// never counts.
final pinnedCopyAccountIdProvider = Provider<String?>(
  (ref) => ref.watch(
    backupSettingsProvider.select(
      (s) => s.cloudBackupEnabled && s.copyAccountKind != null
          ? s.copyAccountId
          : null,
    ),
  ),
);

/// Reads the account groups, which probe every account, so only the
/// Backups page watches it.
final backupCopyTargetProvider = FutureProvider.autoDispose<BackupCopyTarget>((
  ref,
) async {
  final (enabled, accountId) = ref.watch(
    backupSettingsProvider.select(
      (s) => (s.cloudBackupEnabled, s.copyAccountId),
    ),
  );
  if (!enabled) return const NoCopy();
  // With the database in a custom folder, sync has no provider here, so a
  // copy that follows it goes nowhere.
  final syncOff = ref.watch(isCloudSyncDisabledByCustomFolderProvider);
  final groups = await ref.watch(accountGroupsProvider.future);
  if (accountId == null) {
    return CopyFollowsSync(syncOff ? null : groups.syncing);
  }
  final group = groups.holding(accountId);
  final row = group?.rows.where((r) => r.id == accountId).firstOrNull;
  if (group == null || row == null) return CopyAccountGone(accountId);
  return CopyToAccount(group, row);
}, retry: (_, _) => null);

/// [backupCopyTargetProvider], read once by a caller that may be the only one
/// asking. Held while read: an unwatched autoDispose provider is disposed
/// partway through its build, and this one probes every account.
Future<BackupCopyTarget> readBackupCopyTarget(
  ProviderContainer container,
) async {
  final subscription = container.listen(backupCopyTargetProvider, (_, _) {});
  try {
    return await container.read(backupCopyTargetProvider.future);
  } finally {
    subscription.close();
  }
}

/// Whether the roster still has the row [id]. Follows removals and syncs.
final copyRowOnRosterProvider = FutureProvider.family<bool, String>((
  ref,
  id,
) async {
  final repository = ref.watch(connectedAccountsRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchAccountsChanges());
  return await repository.getById(id) != null;
}, retry: (_, _) => null);

/// The provider the backup service copies through, lists and restores from.
///
/// Following sync (or with the copy off, so history still lists the sync
/// folder's backups as it always has) it is sync's own provider. Pinned to a
/// row, it is built the way sync builds one, through the row's
/// [SyncCapable] adapter, from the stored id and kind alone: waiting for the
/// roster here would copy through the wrong account while it loads. A row
/// the roster no longer has (removed, perhaps on another device, with its
/// keys still in this keychain), or has not confirmed yet, resolves to no
/// provider, so nothing is copied there and the backup reports its copy
/// missing; it never falls back to the sync account.
final backupCopyProviderProvider = Provider<CloudStorageProvider?>((ref) {
  final accountId = ref.watch(pinnedCopyAccountIdProvider);
  final kind = ref.watch(
    backupSettingsProvider.select((s) => s.copyAccountKind),
  );
  if (accountId == null || kind == null) {
    return ref.watch(cloudStorageProviderProvider);
  }
  return watchAccountCopyProvider(ref, accountId, kind);
});

/// The provider a backup copy goes through to the roster row [accountId]
/// of [kind]: the main copy pinned to it, or an extra copy (issue #3782).
/// Built the way sync builds one, through the row's [SyncCapable] adapter,
/// and sealed for end-to-end encryption.
///
/// Nothing is copied until the roster confirms the row, so an account
/// removed elsewhere gets no copy while the lookup runs; [ref] rebuilds once
/// it lands. A roster change re-checks the row the same way: the answer it
/// had may be about an account just removed. An unreadable roster copies,
/// as in the background: a database hiccup costs a copy nothing.
CloudStorageProvider? watchAccountCopyProvider(
  Ref ref,
  String accountId,
  AccountKind kind,
) {
  final onRoster = ref.watch(copyRowOnRosterProvider(accountId));
  if (onRoster.isLoading) return null;
  final unreadable = onRoster.hasError && !onRoster.hasValue;
  if (!unreadable && onRoster.value != true) return null;
  final raw = ref
      .watch(accountProviderRegistryProvider)
      .capabilityFor<SyncCapable>(kind)
      ?.syncProvider(accountRowReference(accountId, kind));
  if (raw == null) return null;
  return wrapForLibrary(raw, ref.watch(encryptionKeyNotifierProvider));
}

/// Reaches an old backup's copy through the roster (issue #5675), an extra
/// copy or a main copy the main provider does not reach: the provider for
/// any row this device still has, built as [watchAccountCopyProvider]
/// builds one, whether or not the row is an extra destination now. Each
/// call reads the roster afresh, so a row still being looked up when the
/// backup service was built is found, and one removed since is not. An
/// unreadable roster throws; the backup service logs it and leaves the
/// copy.
final copyAccountResolverProvider = Provider<CopyAccountResolver>((ref) {
  final repository = ref.watch(connectedAccountsRepositoryProvider);
  final registry = ref.watch(accountProviderRegistryProvider);
  final session = ref.watch(encryptionKeyNotifierProvider);
  return (accountId) async {
    final row = await repository.getById(accountId);
    if (row == null) return null;
    final raw = registry
        .capabilityFor<SyncCapable>(row.kind)
        ?.syncProvider(row);
    return raw == null ? null : wrapForLibrary(raw, session);
  };
});
