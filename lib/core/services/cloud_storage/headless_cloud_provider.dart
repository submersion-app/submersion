import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_sync_providers.dart';
import 'package:submersion/core/services/cloud_storage/cloud_provider_instances.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/encrypting_cloud_storage_provider.dart';
import 'package:submersion/core/services/database_location_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/crypto/encryption_key_store.dart';
import 'package:submersion/core/services/sync/crypto/keyslots.dart';
import 'package:submersion/core/services/sync/sync_initializer.dart'
    show lastCloudProviderFromPrefs;
import 'package:submersion/core/services/sync/sync_preferences.dart';
import 'package:submersion/features/backup/data/repositories/backup_preferences.dart';
import 'package:submersion/features/backup/data/services/extra_copy_destination.dart';

const _log = LoggerService('HeadlessCloudProvider');

/// The configured cloud provider, resolved without a `ProviderScope`.
///
/// The foreground app resolves the same thing through
/// `cloudStorageProviderProvider`; a headless isolate (the Workmanager
/// scheduled backup) has no Riverpod container, so it rebuilds the answer
/// from the two stores that ARE reachable there: SharedPreferences (which
/// provider was selected, which storage mode is active) and secure storage
/// (credentials, and the master library key).
///
/// Differences from the foreground resolution, both deliberate:
///   * account-first resolution is skipped -- picking a connected account
///     needs the database-backed registry. The legacy per-type singleton it
///     falls back to is always valid, because the connect UIs keep writing
///     the legacy credential keys.
///   * a provider whose auth cannot be re-established headlessly (Google
///     Drive needs an interactive session) still resolves here; the upload
///     then fails and the caller keeps its local-only artifact.
///
/// Returns null when nothing should be uploaded: no provider selected, an
/// unreadable selection, or custom-folder storage mode (where an external
/// sync client owns the folder and app-managed sync is off).
Future<CloudStorageProvider?> resolveHeadlessCloudProvider({
  required SharedPreferences prefs,
  EncryptionKeyStore? encryptionKeyStore,
  CloudStorageProvider Function(CloudProviderType type)? instanceFor,
}) async {
  try {
    final storage = await DatabaseLocationService(prefs).getStorageConfig();
    if (storage.isCustomLocation) return null;

    final type = lastCloudProviderFromPrefs(prefs);
    if (type == null) return null;

    final raw = (instanceFor ?? cloudProviderInstanceFor)(type);
    return await _sealed(raw, prefs, encryptionKeyStore);
  } catch (e, stack) {
    // A locked keychain or an unreadable preference must not take the whole
    // scheduled task down: resolving to no provider degrades to a local
    // backup, which is what this isolate did before it could reach the cloud.
    _log.warning(
      'Headless cloud provider resolution failed; staying local-only',
      error: e,
      stackTrace: stack,
    );
    return null;
  }
}

/// The provider the scheduled backup copies through: the account chosen for
/// the copy, built from its stored id and kind (the isolate has no account
/// registry), else exactly what [resolveHeadlessCloudProvider] resolves for
/// sync.
///
/// As in the foreground, a chosen account copies whatever the database
/// storage mode (it has nothing to do with where the database lives), and
/// one no longer on the roster gets no copy, even while its keys are still
/// in this device's keychain. [forAccount] and [accountOnRoster] are test
/// seams.
Future<CloudStorageProvider?> resolveHeadlessBackupCopyProvider({
  required SharedPreferences prefs,
  EncryptionKeyStore? encryptionKeyStore,
  CloudStorageProvider Function(CloudProviderType type)? instanceFor,
  CloudStorageProvider? Function(AccountKind kind, String accountId)?
  forAccount,
  Future<bool> Function(String accountId)? accountOnRoster,
}) async {
  final settings = BackupPreferences(prefs).getSettings();
  final id = settings.copyAccountId;
  final kind = settings.copyAccountKind;
  if (!settings.cloudBackupEnabled || id == null || kind == null) {
    return resolveHeadlessCloudProvider(
      prefs: prefs,
      encryptionKeyStore: encryptionKeyStore,
      instanceFor: instanceFor,
    );
  }
  return _accountCopyProvider(
    kind,
    id,
    prefs: prefs,
    encryptionKeyStore: encryptionKeyStore,
    instanceFor: instanceFor,
    forAccount: forAccount,
    accountOnRoster: accountOnRoster,
  );
}

/// The accounts the scheduled backup also copies to (issue #3782), each
/// built as [resolveHeadlessBackupCopyProvider] builds a chosen account, and
/// all at once. Built while the copy is off as well, so pruning still
/// deletes old copies; nothing is sent then. A row gone from the roster, or
/// one that cannot be built here, comes with no provider so its copy is
/// missed. [forAccount] and [accountOnRoster] are test seams.
Future<List<ExtraCopyDestination>> resolveHeadlessExtraCopyDestinations({
  required SharedPreferences prefs,
  EncryptionKeyStore? encryptionKeyStore,
  CloudStorageProvider Function(CloudProviderType type)? instanceFor,
  CloudStorageProvider? Function(AccountKind kind, String accountId)?
  forAccount,
  Future<bool> Function(String accountId)? accountOnRoster,
}) async {
  final accounts = BackupPreferences(prefs).getSettings().extraCopyAccounts;
  // Never throws: each failure resolves to no provider.
  final providers = await Future.wait([
    for (final account in accounts)
      _accountCopyProvider(
        account.kind,
        account.accountId,
        prefs: prefs,
        encryptionKeyStore: encryptionKeyStore,
        instanceFor: instanceFor,
        forAccount: forAccount,
        accountOnRoster: accountOnRoster,
      ),
  ]);
  return [
    for (final (i, account) in accounts.indexed)
      ExtraCopyDestination(account.accountId, providers[i]),
  ];
}

/// Reaches an old backup's copy through the roster (issue #5675), an extra
/// copy or a main copy the main provider does not reach, as the foreground's
/// `copyAccountResolverProvider` does: the provider for any row this device
/// still has, of the kind the roster records, sealed as the
/// foreground seals it. Null when the row is gone or cannot be built here;
/// an unreadable roster throws for the backup service to log.
/// [forAccount] and [kindOnRoster] are test seams.
CopyAccountResolver headlessCopyAccountResolver({
  required SharedPreferences prefs,
  EncryptionKeyStore? encryptionKeyStore,
  CloudStorageProvider Function(CloudProviderType type)? instanceFor,
  CloudStorageProvider? Function(AccountKind kind, String accountId)?
  forAccount,
  Future<AccountKind?> Function(String accountId)? kindOnRoster,
}) => (accountId) async {
  final kind = await (kindOnRoster ?? _kindOnRoster)(accountId);
  if (kind == null) return null;
  final raw = forAccount != null
      ? forAccount(kind, accountId)
      : accountSyncProvider(kind, accountId, instanceFor: instanceFor);
  if (raw == null) return null;
  return _sealed(raw, prefs, encryptionKeyStore);
};

/// The kind the roster records for [accountId]; null when it has no row.
Future<AccountKind?> _kindOnRoster(String accountId) async =>
    (await ConnectedAccountsRepository().getById(accountId))?.kind;

/// The provider for a copy to the roster row [id] of [kind], sealed as the
/// foreground seals it; null when the row is gone or cannot be built.
Future<CloudStorageProvider?> _accountCopyProvider(
  AccountKind kind,
  String id, {
  required SharedPreferences prefs,
  EncryptionKeyStore? encryptionKeyStore,
  CloudStorageProvider Function(CloudProviderType type)? instanceFor,
  CloudStorageProvider? Function(AccountKind kind, String accountId)?
  forAccount,
  Future<bool> Function(String accountId)? accountOnRoster,
}) async {
  try {
    if (!await (accountOnRoster ?? _onRoster)(id)) return null;
    final raw = forAccount != null
        ? forAccount(kind, id)
        : accountSyncProvider(kind, id, instanceFor: instanceFor);
    if (raw == null) return null;
    return await _sealed(raw, prefs, encryptionKeyStore);
  } catch (e, stack) {
    _log.warning(
      'Headless backup copy resolution failed; staying local-only',
      error: e,
      stackTrace: stack,
    );
    return null;
  }
}

/// Whether the roster still has [accountId]; an unreadable roster counts as
/// yes, so a database hiccup costs a copy nothing.
Future<bool> _onRoster(String accountId) async {
  try {
    return await ConnectedAccountsRepository().getById(accountId) != null;
  } on Object {
    return true;
  }
}

/// End-to-end encryption: mirror the foreground wrap so nothing this
/// provider stores can be plaintext by accident. Backup artifacts frame
/// themselves and are exempt from the decorator, so for a scheduled backup
/// this is a safety net rather than the active codec.
Future<CloudStorageProvider> _sealed(
  CloudStorageProvider raw,
  SharedPreferences prefs,
  EncryptionKeyStore? encryptionKeyStore,
) async {
  if (!SyncPreferences(prefs).syncEncryptionEnabled) return raw;
  final key = await (encryptionKeyStore ?? EncryptionKeyStore()).loadKey();
  if (key == null) return raw;
  return EncryptingCloudStorageProvider(
    raw,
    dataKey: await Keyslots.deriveDataKey(key.mlk),
    libraryKeyId: key.libraryKeyId,
  );
}
