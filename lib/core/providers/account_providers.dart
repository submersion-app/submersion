import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/providers/ref_invalidate_on_change.dart';
import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_group_service.dart';
import 'package:submersion/core/services/accounts/account_provider_registry.dart';
import 'package:submersion/core/services/accounts/adapters/dropbox_account_adapter.dart';
import 'package:submersion/core/services/accounts/adapters/git_account_adapter.dart';
import 'package:submersion/core/services/accounts/adapters/google_drive_account_adapter.dart';
import 'package:submersion/core/services/accounts/adapters/icloud_account_adapter.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/adapters/lightroom_account_adapter.dart';
import 'package:submersion/core/services/accounts/adapters/s3_account_adapter.dart';
import 'package:submersion/core/services/accounts/adapters/webdav_account_adapter.dart';
import 'package:submersion/core/services/accounts/dropbox_account_id_backfill.dart';
import 'package:submersion/core/services/cloud_storage/cloud_provider_instances.dart';
import 'package:submersion/core/services/cloud_storage/git/git_credentials_store.dart';
import 'package:submersion/core/services/cloud_storage/s3/s3_credentials_store.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_credentials_store.dart';

/// Acts on accounts (groups of roster rows): sign in, add a role, sign out
/// and remove (issue #3482).
final accountGroupServiceProvider = Provider<AccountGroupService>(
  (ref) => AccountGroupService(
    accounts: ref.watch(connectedAccountsRepositoryProvider),
    credentials: ref.watch(accountCredentialsStoreProvider),
    registry: ref.watch(accountProviderRegistryProvider),
  ),
);

final connectedAccountsRepositoryProvider =
    Provider<ConnectedAccountsRepository>(
      (ref) => ConnectedAccountsRepository(),
    );

/// Records the Dropbox account id on roster rows that have none; the sync
/// notifier runs it after every completed sync. One instance per app run, so
/// its retry wait holds across syncs.
final dropboxAccountIdBackfillProvider = Provider<DropboxAccountIdBackfill>(
  (ref) => DropboxAccountIdBackfill(
    accounts: ref.watch(connectedAccountsRepositoryProvider),
  ),
);

/// The name the account [id] is shown under (issue #3522): the diver's
/// nickname, else its label with a well-known service's host named. Null
/// when the roster has no such row. Follows renames and syncs.
final accountDisplayNameProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, id) async {
      final repository = ref.watch(connectedAccountsRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchAccountsChanges());
      return (await repository.getById(id))?.displayName;
    });

/// Per-account keychain access. Overridable so widget tests can supply an
/// in-memory keychain (the real one has no platform channel under test).
final accountCredentialsStoreProvider = Provider<AccountCredentialsStore>(
  (ref) => AccountCredentialsStore(),
);

/// The LEGACY single-key sync S3 config store, still the source of truth for
/// the S3 connect UI. Sync account derivation reads it to identify the
/// endpoint. Overridable for the same reason as
/// [accountCredentialsStoreProvider]: the real keychain has no platform
/// channel under test.
final s3CredentialsStoreProvider = Provider<S3CredentialsStore>(
  (ref) => S3CredentialsStore(),
);

/// The legacy WebDAV sync blob (`sync_webdav_config`) the WebDAV settings
/// page writes; overridable for tests like [s3CredentialsStoreProvider].
final webdavCredentialsStoreProvider = Provider<WebDavCredentialsStore>(
  (ref) => WebDavCredentialsStore(),
);

/// The legacy Git sync blob (`sync_git_config`) the Git settings page
/// writes; overridable for tests like [s3CredentialsStoreProvider].
final gitCredentialsStoreProvider = Provider<GitCredentialsStore>(
  (ref) => GitCredentialsStore(),
);

/// One adapter instance per kind for the process lifetime (token caches and
/// single-flight refresh live inside adapters).
///
/// The S3, WebDAV, Git and Immich adapters are wired to
/// [accountCredentialsStoreProvider] so a test override of that provider
/// (in-memory keychain) reaches the adapter's credential reads/writes.
/// Dropbox and Lightroom adapters use their own
/// auth stores (DropboxAuthStore / LightroomAuthStore), overridden
/// separately via their store factories when a test needs to.
final accountProviderRegistryProvider = Provider<AccountProviderRegistry>(
  (ref) => AccountProviderRegistry([
    S3AccountAdapter(
      credentials: ref.watch(accountCredentialsStoreProvider),
      legacySync: ref.watch(s3CredentialsStoreProvider),
      syncSettings: s3ProviderInstance,
    ),
    WebDavAccountAdapter(
      credentials: ref.watch(accountCredentialsStoreProvider),
      legacySync: ref.watch(webdavCredentialsStoreProvider),
    ),
    GitAccountAdapter(
      credentials: ref.watch(accountCredentialsStoreProvider),
      legacySync: ref.watch(gitCredentialsStoreProvider),
    ),
    DropboxAccountAdapter(),
    GoogleDriveAccountAdapter(),
    ICloudAccountAdapter(),
    LightroomAccountAdapter(),
    ImmichAccountAdapter(
      credentials: ref.watch(accountCredentialsStoreProvider),
    ),
  ]),
);
