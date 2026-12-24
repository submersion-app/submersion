import 'dart:async';

import 'package:cryptography/cryptography.dart' show SecretKey;
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:submersion/core/platform/cross_tab_lock.dart';
import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/accounts/account_identity.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_location.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/domain/entities/storage_config.dart';
import 'package:submersion/core/services/cloud_storage/read_only_cloud_storage_provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/cloud_storage/cloud_provider_instances.dart';
export 'package:submersion/core/services/cloud_storage/cloud_provider_instances.dart'
    show cloudProviderInstanceFor;
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/dropbox/dropbox_app.dart';
import 'package:submersion/core/services/cloud_storage/dropbox/dropbox_auth_store.dart';
import 'package:submersion/core/services/cloud_storage/dropbox_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/encrypting_cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/icloud_native_service.dart';
import 'package:submersion/core/services/cloud_storage/s3/s3_credentials_store.dart';
import 'package:submersion/core/services/cloud_storage/s3_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/git/git_credentials_store.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_credentials_store.dart';
import 'package:submersion/core/services/sync/auto_sync_holds.dart';
import 'package:submersion/core/services/sync/changeset_log/sync_temp_sweep.dart';
import 'package:submersion/core/services/sync/crypto/crypto_errors.dart';
import 'package:submersion/core/services/sync/crypto/encryption_key_store.dart';
import 'package:submersion/core/services/sync/crypto/keyslots.dart';
import 'package:submersion/core/services/sync/crypto/sync_encryption_service.dart';
import 'package:submersion/core/services/sync/established_provider_store.dart';
import 'package:submersion/core/services/sync/library_epoch.dart';
import 'package:submersion/core/services/sync/library_epoch_store.dart';
import 'package:submersion/core/services/sync/library_replace_intent.dart';
import 'package:submersion/core/services/sync/peer_device_name_store.dart';
import 'package:submersion/core/services/sync/peer_sync_snapshot.dart';
import 'package:submersion/core/services/sync/sync_device_metadata.dart';
import 'package:submersion/core/services/sync/library_moved.dart';
import 'package:submersion/core/services/sync/library_moved_store.dart';
import 'package:submersion/core/services/sync/post_restore_sync_store.dart';
import 'package:submersion/core/services/sync/sync_failure_store.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/services/sync/sync_initializer.dart';
import 'package:submersion/core/services/sync/sync_preferences.dart';
import 'package:submersion/core/services/sync/sync_cleanup_outcome.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/core/services/sync/synced_google_project.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/core/view_only/view_only_providers.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/documents/presentation/providers/equipment_file_conversion_provider.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/features/media/presentation/providers/gallery_cloud_id_backfill_provider.dart';
import 'package:submersion/features/media/presentation/providers/gallery_origin_backfill_provider.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/settings/domain/data_health/sync_health.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/storage_providers.dart';
import 'package:submersion/features/settings/presentation/providers/synced_google_project_provider.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/settings/presentation/providers/git_providers.dart';
import 'package:submersion/features/settings/presentation/providers/webdav_providers.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/settings/presentation/providers/sync_success_provider.dart';

/// Sync repository provider
final syncRepositoryProvider = Provider<SyncRepository>((ref) {
  return SyncRepository();
});

/// Sync data serializer provider
final syncDataSerializerProvider = Provider<SyncDataSerializer>((ref) {
  return SyncDataSerializer();
});

/// Runtime iCloud availability for the current build/device. Drives the iCloud
/// provider tile's enabled state and its connection-failure messaging.
final iCloudAvailabilityProvider = FutureProvider<ICloudAvailability>((
  ref,
) async {
  return ICloudNativeService.getAvailability();
});

/// Whether the host is an Apple platform (iOS/macOS), where iCloud can exist at
/// all. Exposed as a provider so the iCloud tile is never enabled on non-Apple
/// platforms (even transiently while [iCloudAvailabilityProvider] loads), and so
/// widget tests can simulate an Apple platform on a non-Apple CI host.
final isApplePlatformProvider = Provider<bool>(
  (ref) => HostPlatform.isIOS || HostPlatform.isMacOS,
);

/// Whether the host is Linux, where video transcoding depends on a system
/// ffmpeg. A provider (not Platform.isLinux inline) so widget tests can
/// simulate Linux on any CI host — same pattern as [isApplePlatformProvider].
final isLinuxPlatformProvider = Provider<bool>((ref) => HostPlatform.isLinux);

/// Sync preferences provider
final syncPreferencesProvider = Provider<SyncPreferences>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return SyncPreferences(prefs);
});

/// Device-local custody of the encryption master key + keyslot mirror.
final encryptionKeyStoreProvider = Provider<EncryptionKeyStore>((ref) {
  return EncryptionKeyStore();
});

/// Encryption lifecycle operations (enable / unlock / rotate / self-heal).
final syncEncryptionServiceProvider = Provider<SyncEncryptionService>((ref) {
  return SyncEncryptionService(
    keyStore: ref.watch(encryptionKeyStoreProvider),
    preferences: ref.watch(syncPreferencesProvider),
  );
});

/// Unlocked-session state: null = encryption disabled, or enabled but locked
/// (no key on this device yet). Non-null makes the provider wrap encrypting.
class EncryptionSessionState {
  final UnlockedKey key;
  final SecretKey dataKey;

  const EncryptionSessionState({required this.key, required this.dataKey});
}

class EncryptionKeyNotifier extends StateNotifier<EncryptionSessionState?> {
  EncryptionKeyNotifier(this._keyStore, this._preferences) : super(null);

  final EncryptionKeyStore _keyStore;
  final SyncPreferences _preferences;
  Future<EncryptionSessionState?>? _loading;

  /// Memoized load from the key store; sync triggers await this before
  /// resolving the sync service so the provider wrap is already in place.
  Future<EncryptionSessionState?> ensureLoaded() {
    return _loading ??= _load();
  }

  Future<EncryptionSessionState?> _load() async {
    if (state != null) return state;
    // The stored key outlives a disable (old encrypted backups stay
    // restorable via EncryptionKeyStore directly); a SESSION only exists
    // while the feature flag is on, so the provider wrap follows the flag.
    if (!_preferences.syncEncryptionEnabled) return null;
    final key = await _keyStore.loadKey();
    if (key == null) return null;
    final dataKey = await Keyslots.deriveDataKey(key.mlk);
    if (!mounted) return null;
    state = EncryptionSessionState(key: key, dataKey: dataKey);
    return state;
  }

  Future<void> setUnlocked(UnlockedKey key) async {
    final dataKey = await Keyslots.deriveDataKey(key.mlk);
    if (!mounted) return;
    state = EncryptionSessionState(key: key, dataKey: dataKey);
    _loading = Future.value(state);
  }

  Future<void> clear() async {
    state = null;
    // Reset the memoization to null (not a completed null future) so a later
    // ensureLoaded() genuinely re-reads secure storage -- e.g. a disable
    // followed by a re-enable in the same container must pick up the new key.
    _loading = null;
  }
}

final encryptionKeyNotifierProvider =
    StateNotifierProvider<EncryptionKeyNotifier, EncryptionSessionState?>((
      ref,
    ) {
      return EncryptionKeyNotifier(
        ref.watch(encryptionKeyStoreProvider),
        ref.watch(syncPreferencesProvider),
      );
    });

/// Library epoch persistence (mirror + pending replace intent).
final libraryEpochStoreProvider = Provider<LibraryEpochStore>((ref) {
  return LibraryEpochStore(ref.watch(sharedPreferencesProvider));
});

/// "Library moved" persistence (acknowledged-move signature + pending
/// old-backend cleanup target) for backend switches.
final libraryMovedStoreProvider = Provider<LibraryMovedStore>((ref) {
  return LibraryMovedStore(ref.watch(sharedPreferencesProvider));
});

/// Merge-restore "sync once on next launch" intent.
final postRestoreSyncStoreProvider = Provider<PostRestoreSyncStore>((ref) {
  return PostRestoreSyncStore(ref.watch(sharedPreferencesProvider));
});

/// The last failed sync attempt, persisted for Settings > Data health.
final syncFailureStoreProvider = Provider<SyncFailureStore>((ref) {
  return SyncFailureStore(ref.watch(sharedPreferencesProvider));
});

/// Live view of [SyncFailureStore]: what the health model reads, updated
/// by the sync notifier as each attempt ends (issues #3390, #3394).
class SyncFailureNotifier extends StateNotifier<SyncFailureRecord?> {
  SyncFailureNotifier(this._store) : super(_store.last);

  final SyncFailureStore _store;

  Future<void> record(SyncFailureRecord failure) async {
    await _store.record(failure);
    if (mounted) state = failure;
  }

  /// Forgets the stored failure once [providerId] syncs successfully. A
  /// failure stored for another backend stays: switching back to it must
  /// still show it.
  Future<void> clearFor(String? providerId) async {
    final stored = _store.last;
    if (stored == null || stored.providerId != providerId) return;
    await _store.clear();
    if (mounted) state = null;
  }
}

final syncFailureProvider =
    StateNotifierProvider<SyncFailureNotifier, SyncFailureRecord?>((ref) {
      return SyncFailureNotifier(ref.watch(syncFailureStoreProvider));
    });

/// Providers this install has successfully synced to (survives restore).
final establishedProviderStoreProvider = Provider<EstablishedProviderStore>((
  ref,
) {
  return EstablishedProviderStore(ref.watch(sharedPreferencesProvider));
});

/// Behavior settings for auto-sync
class SyncBehaviorSettings {
  final bool autoSyncEnabled;
  final bool syncOnLaunch;
  final bool syncOnResume;

  /// Sync with paired devices nearby over Bluetooth (issue #3731).
  final bool nearbyAutoEnabled;

  const SyncBehaviorSettings({
    required this.autoSyncEnabled,
    required this.syncOnLaunch,
    required this.syncOnResume,
    this.nearbyAutoEnabled = true,
  });

  SyncBehaviorSettings copyWith({
    bool? autoSyncEnabled,
    bool? syncOnLaunch,
    bool? syncOnResume,
    bool? nearbyAutoEnabled,
  }) {
    return SyncBehaviorSettings(
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      syncOnLaunch: syncOnLaunch ?? this.syncOnLaunch,
      syncOnResume: syncOnResume ?? this.syncOnResume,
      nearbyAutoEnabled: nearbyAutoEnabled ?? this.nearbyAutoEnabled,
    );
  }
}

class SyncBehaviorNotifier extends StateNotifier<SyncBehaviorSettings> {
  final SyncPreferences _prefs;

  SyncBehaviorNotifier(this._prefs)
    : super(
        SyncBehaviorSettings(
          autoSyncEnabled: _prefs.autoSyncEnabled,
          syncOnLaunch: _prefs.syncOnLaunch,
          syncOnResume: _prefs.syncOnResume,
          nearbyAutoEnabled: _prefs.nearbyAutoEnabled,
        ),
      );

  Future<void> setAutoSyncEnabled(bool value) async {
    await _prefs.setAutoSyncEnabled(value);
    state = state.copyWith(autoSyncEnabled: value);
  }

  Future<void> setSyncOnLaunch(bool value) async {
    await _prefs.setSyncOnLaunch(value);
    state = state.copyWith(syncOnLaunch: value);
  }

  Future<void> setSyncOnResume(bool value) async {
    await _prefs.setSyncOnResume(value);
    state = state.copyWith(syncOnResume: value);
  }

  Future<void> setNearbyAutoEnabled(bool value) async {
    await _prefs.setNearbyAutoEnabled(value);
    state = state.copyWith(nearbyAutoEnabled: value);
  }
}

final syncBehaviorProvider =
    StateNotifierProvider<SyncBehaviorNotifier, SyncBehaviorSettings>((ref) {
      return SyncBehaviorNotifier(ref.watch(syncPreferencesProvider));
    });

/// Selected cloud provider type
final selectedCloudProviderTypeProvider = StateProvider<CloudProviderType?>(
  (ref) => null,
);

/// Whether Google Drive can be offered on this platform/build. True on
/// iOS/macOS/Android; on Windows/Linux only when the Desktop-app OAuth
/// client is compiled in (GoogleDriveClientConfig).
final googleDriveAvailableProvider = FutureProvider<bool>((ref) {
  return cloudProviderInstanceFor(CloudProviderType.googledrive).isAvailable();
});

/// The raw [CloudStorageProvider] singleton for [type], overridable in
/// widget tests. A connect flow that must check or trigger interactive auth
/// outside the Cloud Sync page (Media Storage's Google Drive connect, e.g.)
/// reads the provider through here rather than calling
/// [cloudProviderInstanceFor] directly, so it never touches the real
/// platform channel under `flutter test`.
final cloudStorageProviderForProvider =
    Provider.family<CloudStorageProvider, CloudProviderType>(
      (ref, type) => cloudProviderInstanceFor(type),
    );

/// Signed-in Google account email for the provider tile subtitle, or null
/// when Google Drive is not the selected provider, is not authenticated, or
/// no account is known.
///
/// Selecting `isAuthenticated` serves two purposes, and the value matters as
/// much as the subscription. As a subscription it re-runs on connect and
/// sign-out without re-running on every sync progress tick. As a value it
/// suppresses a STALE subtitle: GoogleSignInAuthenticator.handleAuthFailure()
/// deliberately keeps `_currentUser` so a transient token refresh cannot blank
/// a still-valid account, which means getUserEmail() keeps returning an
/// address after a revoked grant. Without this gate the tile would keep
/// advertising a connected account that can no longer sync.
final googleDriveAccountEmailProvider = FutureProvider<String?>((ref) async {
  final type = ref.watch(selectedCloudProviderTypeProvider);
  if (type != CloudProviderType.googledrive) return null;
  final isAuthenticated = ref.watch(
    syncStateProvider.select((s) => s.isAuthenticated),
  );
  if (!isAuthenticated) return null;
  return cloudProviderInstanceFor(CloudProviderType.googledrive).getUserEmail();
});

/// The sync account for [type]. The pre-account selection UI picks provider
/// TYPES; this shim maps a type onto the accounts model so selection state
/// stays consistent until the Phase 3 UI selects accounts directly.
///
/// Preference order: the persisted sync account (when it still matches the
/// kind), then for single-instance kinds the kind's account, else a fresh
/// row. S3 never adopts an arbitrary existing account: S3 accounts are
/// instances (sync-S3 vs media-S3), so grabbing the newest could silently
/// select the media-storage endpoint for sync.
Future<domain.ConnectedAccount> ensureAccountForProviderType(
  CloudProviderType type,
  ConnectedAccountsRepository repo, {
  SyncRepository? syncRepository,
  S3CredentialsStore? s3Credentials,
  WebDavCredentialsStore? webdavCredentials,
  GitCredentialsStore? gitCredentials,
}) async {
  final kind = AccountKind.fromCloudProviderType(type);
  // A WebDAV or Git account is its endpoint: after a server, folder,
  // repository or branch edit the persisted account names the old one, and
  // reusing it would mirror the new settings under the old id (and over a
  // media account sharing it).
  final webdavConfig = kind == AccountKind.webdav
      ? await (webdavCredentials ?? WebDavCredentialsStore()).load()
      : null;
  final gitConfig = kind == AccountKind.git
      ? await (gitCredentials ?? GitCredentialsStore()).load()
      : null;
  final endpointKey = webdavConfig != null
      ? webdavNaturalKey(webdavConfig)
      : gitConfig != null
      ? gitNaturalKey(gitConfig)
      : null;
  final persistedId = await (syncRepository ?? SyncRepository())
      .getSyncAccountId();
  if (persistedId != null) {
    final persisted = await repo.getById(persistedId);
    final sameEndpoint =
        endpointKey == null ||
        persisted?.id == accountIdFor(kind: kind, naturalKey: endpointKey);
    if (persisted != null && persisted.kind == kind && sameEndpoint) {
      // A row persisted before locations (v293) gets one from the settings
      // this device holds, once, so other devices can place it and sign in
      // with only the secret.
      if (persisted.location == null) {
        final AccountLocation? location = switch (kind) {
          AccountKind.s3 =>
            switch (await (s3Credentials ?? S3CredentialsStore()).load()) {
              final c?
                  when accountIdFor(
                        kind: AccountKind.s3,
                        naturalKey: s3NaturalKey(c),
                      ) ==
                      persisted.id =>
                S3AccountLocation.fromConfig(c),
              _ => null,
            },
          AccountKind.webdav => switch (webdavConfig) {
            final c? => WebDavAccountLocation.fromConfig(c),
            null => null,
          },
          _ => null,
        };
        if (location != null) await repo.setLocation(persisted.id, location);
      }
      return persisted;
    }
  }
  if (kind == AccountKind.s3) {
    // S3 accounts are instances, so the endpoint identifies them. Read the
    // legacy config (the source of truth on this path, mirrored by
    // _mirrorLegacyCredentials) to derive that identity. Without it, fall
    // back to a fresh row: an account with no resolvable endpoint cannot be
    // matched to any other, and the deduplicator will canonicalize it once
    // the config is readable.
    final config = await (s3Credentials ?? S3CredentialsStore()).load();
    if (config == null) {
      return repo.create(
        kind: kind,
        label: cloudProviderInstanceFor(type).providerName,
      );
    }
    return repo.ensure(
      kind: kind,
      naturalKey: s3NaturalKey(config),
      label: '${config.bucket} @ ${config.displayHost}',
      location: S3AccountLocation.fromConfig(config),
    );
  }
  if (kind == AccountKind.webdav) {
    // An instance kind like S3: the endpoint in the legacy blob identifies
    // the account, and without it a fresh row waits for the deduplicator.
    final config = webdavConfig;
    if (config == null) {
      return repo.create(
        kind: kind,
        label: cloudProviderInstanceFor(type).providerName,
      );
    }
    return repo.ensure(
      kind: kind,
      naturalKey: webdavNaturalKey(config),
      label: config.displayLabel,
      location: WebDavAccountLocation.fromConfig(config),
    );
  }
  if (kind == AccountKind.git) {
    // An instance kind like WebDAV: repository and branch identify it.
    final config = gitConfig;
    if (config == null) {
      return repo.create(
        kind: kind,
        label: cloudProviderInstanceFor(type).providerName,
      );
    }
    return repo.ensure(
      kind: kind,
      naturalKey: gitNaturalKey(config),
      label: config.displayLabel,
    );
  }
  return repo.ensure(
    kind: kind,
    naturalKey: naturalKeyForKind(kind)!,
    label: cloudProviderInstanceFor(type).providerName,
  );
}

/// File-scoped logger for the top-level sync providers (the provider bodies
/// below are not class members, so they cannot use SyncNotifier's `_log`).
const _providersLog = LoggerService('SyncProviders');

/// The connected account driving sync, derived from the selected provider
/// type and persisted to sync metadata.
///
/// The connect UIs (S3 config page, Dropbox dialog) still write credentials
/// to the LEGACY keychain keys, which remain the source of truth. Here we
/// mirror those legacy blobs into the account's per-account key
/// (overwrite), so account-first resolution in [cloudStorageProviderProvider]
/// always reads current credentials. This runs on every derivation (launch,
/// provider selection, and explicit invalidation after a config edit), and
/// covers every connect path — settings pages and the setup wizard alike —
/// without each having to re-key. iCloud/Google Drive are session-managed
/// (no keychain blob) and skip the mirror.
// no-tick: derivation WITH side effects -- it calls setSyncAccount and mirrors
// credentials. A tick on the accounts table would re-run those writes on every
// account change, which writes the accounts table again. The selection is
// re-derived on each launch and on a deliberate provider-type change, which is
// the intended trigger.
final selectedSyncAccountProvider = FutureProvider<domain.ConnectedAccount?>((
  ref,
) async {
  final type = ref.watch(selectedCloudProviderTypeProvider);
  if (type == null) return null;
  final repo = ref.watch(connectedAccountsRepositoryProvider);
  try {
    final account = await ensureAccountForProviderType(
      type,
      repo,
      syncRepository: ref.read(syncRepositoryProvider),
      s3Credentials: ref.read(s3CredentialsStoreProvider),
      webdavCredentials: ref.read(webdavCredentialsStoreProvider),
      gitCredentials: ref.read(gitCredentialsStoreProvider),
    );
    await ref
        .read(syncRepositoryProvider)
        .setSyncAccount(accountId: account.id, providerType: type);
    await _mirrorLegacyCredentials(ref, account);
    return account;
  } catch (e, st) {
    // Returning null degrades resolution to the legacy singleton, which is
    // the correct fallback: the selection is re-derived on every launch, so
    // a failed write (teardown race) must not surface as a sync error, and
    // a failed credential mirror must NOT leave account-first resolution
    // reading a stale/missing per-account key. Log (with error + stack) so
    // the fallback is diagnosable in the field without changing behaviour.
    _providersLog.warning(
      'Sync account derivation failed; falling back to legacy resolution',
      error: e,
      stackTrace: st,
    );
    return null;
  }
});

/// Keep the account's per-account credential blob an exact mirror of the
/// legacy source-of-truth key, so account-first resolution never reads a
/// stale copy — and a cleared legacy credential (sign-out / remove) can
/// neither be read from nor resurrected into the per-account key. Copies
/// when the legacy key is present, deletes the per-account key when absent.
///
/// Deliberately NOT swallowed: if the mirror fails (keychain error), the
/// per-account key is in an unknown state, so this rethrows to
/// [selectedSyncAccountProvider], whose catch returns a null account —
/// which makes [cloudStorageProviderProvider] fall back to the legacy
/// singleton (still valid) rather than resolve from a stale/missing
/// per-account key. The next derivation retries the mirror.
Future<void> _mirrorLegacyCredentials(
  Ref ref,
  domain.ConnectedAccount account,
) async {
  final legacyKey = switch (account.kind) {
    AccountKind.s3 => S3CredentialsStore.storageKey,
    AccountKind.webdav => WebDavCredentialsStore.storageKey,
    AccountKind.git => GitCredentialsStore.storageKey,
    AccountKind.dropbox => DropboxAuthStore.storageKey,
    // Session-managed / not a sync kind: no keychain blob to mirror.
    AccountKind.googledrive ||
    AccountKind.icloud ||
    AccountKind.adobeLightroom ||
    AccountKind.immich => null,
  };
  if (legacyKey == null) return;
  await ref
      .read(accountCredentialsStoreProvider)
      .mirrorLegacy(legacyKey: legacyKey, accountId: account.id);
}

/// Cloud storage provider instance (null if none selected or custom folder mode)
///
/// When using custom folder mode, app-managed cloud sync is disabled to prevent
/// conflicts with external sync services (Dropbox, Google Drive desktop, etc.)
final cloudStorageProviderProvider = Provider<CloudStorageProvider?>((ref) {
  // Check if using custom folder mode - disable app-managed sync
  final storageConfigState = ref.watch(storageConfigNotifierProvider);
  if (storageConfigState.config.mode == StorageLocationMode.customFolder) {
    return null; // External sync handles it via the custom folder
  }

  final providerType = ref.watch(selectedCloudProviderTypeProvider);
  if (providerType == null) return null;

  // Account-first resolution: build the raw provider from the selected
  // account's adapter, which reads per-account credentials (kept current by
  // selectedSyncAccountProvider's legacy mirror). Fall back to the legacy
  // singleton — always keyed by the current providerType, and valid because
  // the connect UIs still write the legacy keys — when the account is not
  // usable yet, so sync can never resolve to nothing.
  //
  // The account is trusted only once selectedSyncAccountProvider has SETTLED
  // on data. `.value` retains the PREVIOUS account while the provider is
  // (re)loading, which happens in two windows that must both fall back:
  //   * providerType just changed (S3 -> Dropbox): the retained account is of
  //     the wrong kind and would resolve to the wrong backend; and
  //   * an in-place credential edit (S3 config save / Dropbox reconnect)
  //     invalidates the provider to re-mirror -- during that reload the kind
  //     still matches, but the per-account key is momentarily stale while the
  //     legacy key already holds the new creds.
  // Treating a loading/refreshing state as "no account" keeps both windows on
  // the type-keyed legacy singleton, whose creds are always current. The kind
  // guard then covers the settled-but-wrong-kind edge.
  final accountAsync = ref.watch(selectedSyncAccountProvider);
  final account = accountAsync.isLoading ? null : accountAsync.value;
  final matchesType =
      account != null &&
      account.kind == AccountKind.fromCloudProviderType(providerType);
  CloudStorageProvider raw;
  if (matchesType) {
    final capable = ref
        .watch(accountProviderRegistryProvider)
        .capabilityFor<SyncCapable>(account.kind);
    raw =
        capable?.syncProvider(account) ??
        cloudProviderInstanceFor(providerType);
  } else {
    raw = cloudProviderInstanceFor(providerType);
  }
  final store = wrapForLibrary(raw, ref.watch(encryptionKeyNotifierProvider));
  return ref.watch(viewOnlyProvider)
      ? ReadOnlyCloudStorageProvider(store)
      : store;
});

/// End-to-end encryption: with an unlocked [session], every byte through
/// [raw] is sealed/opened at the byte boundary (spec 4.1). No session
/// (disabled, or enabled-but-locked) resolves to the raw provider; a locked
/// library is detected downstream and halts with awaitingPassphrase. Shared
/// by sync and the backup copy, so the two cannot seal differently.
CloudStorageProvider wrapForLibrary(
  CloudStorageProvider raw,
  EncryptionSessionState? session,
) => session == null
    ? raw
    : EncryptingCloudStorageProvider(
        raw,
        dataKey: session.dataKey,
        libraryKeyId: session.key.libraryKeyId,
      );

/// Names peers published on their manifests, for labels that must not wait
/// on a cloud listing.
final peerDeviceNameStoreProvider = Provider<PeerDeviceNameStore>((ref) {
  final store = PeerDeviceNameStore(ref.watch(sharedPreferencesProvider));
  ref.onDispose(store.dispose);
  return store;
});

/// The live name map: the store's contents now, then every change, so a
/// label already on screen updates when a sync learns a name.
final peerDeviceNamesProvider = StreamProvider<Map<String, String>>((ref) {
  final store = ref.watch(peerDeviceNameStoreProvider);
  // Subscribe first, then snapshot. Yielding the snapshot and subscribing
  // afterwards drops a name recorded in between, and the store emits only
  // when a name CHANGES, so a peer that keeps publishing the same name
  // would never produce another event and the label would stay generic.
  // Nothing can interleave between these two lines: all() reads the
  // already-loaded preferences synchronously.
  final out = StreamController<Map<String, String>>();
  final sub = store.changes.listen(out.add, onError: out.addError);
  out.add(store.all());
  ref.onDispose(() {
    sub.cancel();
    out.close();
  });
  return out.stream;
});

/// This device's id and display name, for labelling the local side of a
/// sync conflict. Same resolver the manifests use, so a peer sees this
/// device under the same name.
///
/// Auto-disposed, and invalidated after Reset Sync State and after every
/// sync, because both can mint a new device id: a cached id would stop
/// recognising this device's own rows as its own (issue #3029).
// no-tick: the one repository call is getDeviceId, which changes only when
// SyncInitializer.adoptFreshIdentity runs, during Reset Sync State or a sync.
// SyncNotifier invalidates this provider after both.
final conflictLocalDeviceProvider =
    FutureProvider.autoDispose<({String? id, String? name})>((ref) async {
      final repo = ref.watch(syncRepositoryProvider);
      final identity = await SyncDeviceMetadata(repo).resolve();
      return (id: identity.id, name: identity.name);
    });

/// Sync service provider
// no-tick: the value is a SERVICE, not a query result. Its one repository
// call (applyResolutionHints) is a write made inside a callback at merge
// time, so there is no cached row to go stale.
final syncServiceProvider = Provider<SyncService>((ref) {
  // A sync runs on the service it started with, and this provider rebuilds
  // while one is in flight whenever a dependency changes (the cloud provider
  // settling at launch, encryption turned on, a sign-out). The callbacks read
  // through the container, never through [ref]: one reading through the
  // disposed [ref] threw, failing the sync after every launch (issue #5971).
  // The replaced service is retired, so its run stops before it pulls or
  // publishes through the old provider and the notifier runs again.
  final container = ref.container;
  final service = SyncService(
    syncRepository: ref.watch(syncRepositoryProvider),
    serializer: ref.watch(syncDataSerializerProvider),
    cloudProvider: ref.watch(cloudStorageProviderProvider),
    syncInitializer: ref.watch(syncInitializerProvider),
    epochStore: ref.watch(libraryEpochStoreProvider),
    encryptionService: ref.watch(syncEncryptionServiceProvider),
    localizations: () => l10nForLocaleTag(container.read(localeProvider)),
    peerNames: ref.watch(peerDeviceNameStoreProvider),
    peerSnapshots: PeerSyncSnapshotStore(ref.watch(sharedPreferencesProvider)),
    // A synced cloud id or upload lifts a gallery search's backoff, and a
    // relink drops the old photo's mapping (spec 6.2).
    onMediaResolutionHints: (hints) => container
        .read(localAssetCacheRepositoryProvider)
        .applyResolutionHints(hints),
    // A peer's re-analysis deletes this device's identifications; their
    // crop files and embeddings go with them (issue #4890).
    onIdentificationsDeleted: (deleted) =>
        container.read(identificationCleanupProvider).onDeletedBySync(deleted),
  );
  ref.onDispose(service.retire);
  return service;
});

/// Sync status enum
enum SyncStatus { idle, syncing, success, error, hasConflicts }

/// Sync state
class SyncState {
  final SyncStatus status;
  final String? message;
  final double? progress;
  final DateTime? lastSync;
  final int pendingChanges;
  final int conflicts;

  /// Peers held during the last pull because their declared compatibility
  /// floor exceeds this build's schema, as (name, shortId) pairs. Drives the
  /// newer-schema banner; cleared when a fresh sync starts. A null name means
  /// the peer published none, and the UI renders a short id instead.
  final List<({String? name, String shortId})> newerSchemaPeerLabels;

  /// Peers whose own schema is below this build's compatibility floor during
  /// the last pull, as (name, shortId) pairs: they hold this device's changes
  /// until they update (issue #2619). Drives the older-device banner; cleared
  /// when a fresh sync starts. Same null-name contract as
  /// [newerSchemaPeerLabels].
  final List<({String? name, String shortId})> olderSchemaPeerLabels;

  /// Peers held back by the library-epoch fence during the last pull, as
  /// (name, shortId) pairs. Drives the "needs to adopt" banner; cleared when a
  /// fresh sync starts. A null name means the peer published none, and the
  /// page renders the localized `device <shortId>` label instead -- resolving
  /// it here is impossible because a notifier has no BuildContext.
  final List<({String? name, String shortId})> skippedPeerLabels;

  /// Peers whose changeset read threw during the last pull, as (name,
  /// shortId) pairs. Their data did not merge this run; the cursor stayed put
  /// so the next sync retries. Drives the read-failed banner; cleared when a
  /// fresh sync starts. Same null-name contract as [skippedPeerLabels].
  final List<({String? name, String shortId})> readFailedPeerLabels;
  final bool isAuthenticated;
  final bool firstSyncAwaitingConfirmation;

  /// True while the one forced post-restore sync is running. Drives the
  /// app-root "Syncing your restored library..." notice; never persisted.
  final bool postRestoreSyncing;

  /// True when the cloud library was replaced from a backup under an epoch
  /// this device has not accepted; sync is paused until the user adopts.
  final bool replaceAwaitingAdoption;

  /// True when the cloud library is end-to-end encrypted and this device has
  /// no matching key; sync is paused until the user enters the passphrase.
  final bool needsPassphrase;

  /// True while a sync's flight runs: from the request, before [status]
  /// reads syncing, through the post-sync settle after it reads success.
  /// Operations that must not overlap a sync (Rebuild) gate on this as well
  /// as on [status] (issue #5812).
  final bool inFlight;

  /// The replacement marker behind [replaceAwaitingAdoption] (who/when).
  final LibraryEpochMarker? replaceMarker;

  /// Non-null when the backend this device is on carries a "library moved"
  /// marker pointing elsewhere that the user has not yet acknowledged -- a
  /// straggler left behind by another device's backend switch. Advisory only:
  /// sync still works, but the banner offers to follow the move.
  final LibraryMovedMarker? movedMarker;

  /// Non-null after the first successful sync on a freshly switched-to backend
  /// when an old backend is still armed for cleanup: the providerId of that
  /// old backend, whose orphaned data the user can now choose to delete.
  final String? cleanupOldBackendProviderId;

  /// Why the last update of a view-only browser (issue #4165) left something
  /// out, or null when it brought everything.
  final ViewOnlyBehind? behind;

  static const Object _messageSentinel = Object();
  static const Object _markerSentinel = Object();
  static const Object _movedSentinel = Object();
  static const Object _cleanupSentinel = Object();
  static const Object _behindSentinel = Object();

  const SyncState({
    this.status = SyncStatus.idle,
    this.message,
    this.progress,
    this.lastSync,
    this.pendingChanges = 0,
    this.conflicts = 0,
    this.newerSchemaPeerLabels = const [],
    this.olderSchemaPeerLabels = const [],
    this.skippedPeerLabels = const [],
    this.readFailedPeerLabels = const [],
    this.isAuthenticated = false,
    this.firstSyncAwaitingConfirmation = false,
    this.postRestoreSyncing = false,
    this.replaceAwaitingAdoption = false,
    this.needsPassphrase = false,
    this.inFlight = false,
    this.replaceMarker,
    this.movedMarker,
    this.cleanupOldBackendProviderId,
    this.behind,
  });

  SyncState copyWith({
    SyncStatus? status,
    Object? message = _messageSentinel,
    double? progress,
    DateTime? lastSync,

    /// Clears [lastSync] (a null [lastSync] keeps the current time).
    bool clearLastSync = false,
    int? pendingChanges,
    int? conflicts,
    List<({String? name, String shortId})>? newerSchemaPeerLabels,
    List<({String? name, String shortId})>? olderSchemaPeerLabels,
    List<({String? name, String shortId})>? skippedPeerLabels,
    List<({String? name, String shortId})>? readFailedPeerLabels,
    bool? isAuthenticated,
    bool? firstSyncAwaitingConfirmation,
    bool? postRestoreSyncing,
    bool? replaceAwaitingAdoption,
    bool? needsPassphrase,
    bool? inFlight,
    Object? replaceMarker = _markerSentinel,
    Object? movedMarker = _movedSentinel,
    Object? cleanupOldBackendProviderId = _cleanupSentinel,
    Object? behind = _behindSentinel,
  }) {
    return SyncState(
      status: status ?? this.status,
      message: identical(message, _messageSentinel)
          ? this.message
          : message as String?,
      progress: progress ?? this.progress,
      lastSync: clearLastSync ? null : lastSync ?? this.lastSync,
      pendingChanges: pendingChanges ?? this.pendingChanges,
      conflicts: conflicts ?? this.conflicts,
      newerSchemaPeerLabels:
          newerSchemaPeerLabels ?? this.newerSchemaPeerLabels,
      olderSchemaPeerLabels:
          olderSchemaPeerLabels ?? this.olderSchemaPeerLabels,
      skippedPeerLabels: skippedPeerLabels ?? this.skippedPeerLabels,
      readFailedPeerLabels: readFailedPeerLabels ?? this.readFailedPeerLabels,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      firstSyncAwaitingConfirmation:
          firstSyncAwaitingConfirmation ?? this.firstSyncAwaitingConfirmation,
      postRestoreSyncing: postRestoreSyncing ?? this.postRestoreSyncing,
      replaceAwaitingAdoption:
          replaceAwaitingAdoption ?? this.replaceAwaitingAdoption,
      needsPassphrase: needsPassphrase ?? this.needsPassphrase,
      inFlight: inFlight ?? this.inFlight,
      replaceMarker: identical(replaceMarker, _markerSentinel)
          ? this.replaceMarker
          : replaceMarker as LibraryEpochMarker?,
      movedMarker: identical(movedMarker, _movedSentinel)
          ? this.movedMarker
          : movedMarker as LibraryMovedMarker?,
      cleanupOldBackendProviderId:
          identical(cleanupOldBackendProviderId, _cleanupSentinel)
          ? this.cleanupOldBackendProviderId
          : cleanupOldBackendProviderId as String?,
      behind: identical(behind, _behindSentinel)
          ? this.behind
          : behind as ViewOnlyBehind?,
    );
  }
}

/// What the first sync would combine: shown to the user before the first
/// library-merging sync is allowed to run.
class FirstSyncMergeInfo {
  final int peerFileCount;
  final int localDiveCount;

  const FirstSyncMergeInfo({
    required this.peerFileCount,
    required this.localDiveCount,
  });
}

/// Blast radius for the Replace confirmation: how much of this device's
/// library is about to become authoritative, and how many peers will be asked
/// to adopt it.
///
/// [peerFileCount] is null only when the peer listing FAILED or timed out --
/// never when it succeeded and found none. The dialog then falls back to a
/// count-less sentence rather than blocking, because a pre-check must not gate
/// the escape hatch it is describing.
class ReplacePreflight {
  const ReplacePreflight({required this.localDiveCount, this.peerFileCount});

  final int localDiveCount;
  final int? peerFileCount;

  bool get hasPeerCount => peerFileCount != null;
}

/// Sync state notifier
class SyncNotifier extends StateNotifier<SyncState> {
  final SyncRepository _syncRepository;
  final Ref _ref;
  final _log = LoggerService.forClass(SyncNotifier);
  StreamSubscription<void>? _changeSubscription;
  Timer? _autoSyncTimer;
  Timer? _pendingCountTimer;
  int _pendingCountGeneration = 0;
  bool _syncInFlight = false;

  /// Sets [_syncInFlight] and mirrors it into [SyncState.inFlight], so the
  /// UI can gate on the whole flight, not just the syncing status. A
  /// disposed notifier's state is gone with it, so only the flag is set then.
  void _setInFlight(bool inFlight) {
    _syncInFlight = inFlight;
    if (mounted && state.inFlight != inFlight) {
      state = state.copyWith(inFlight: inFlight);
    }
  }

  /// Each [refreshState] takes the next number; [_publishedRefresh] is the
  /// newest that has published. An older refresh landing after a newer one
  /// (the sync's own settle included) carries older readings and is dropped
  /// (issue #5812).
  int _refreshGeneration = 0;
  int _publishedRefresh = 0;

  /// Bumped each time a sync (or an adopt) sets [SyncStatus.syncing], so a
  /// [refreshState] can tell that a sync ran while its queries were out and
  /// that its own reading is older than that sync's outcome (issue #5812).
  int _syncingRuns = 0;

  /// A sync requested while one was in flight, run once that flight ends
  /// (issue #3265). Null when none is waiting; otherwise whether every
  /// request folded into it was an auto sync, so one manual press among them
  /// skips the auto-only first-contact deferral.
  bool? _queuedSyncAuto;

  /// How long a finished sync waits for the post-sync findings pass before
  /// settling its count. Bounded: a large first pull can keep the sweep busy
  /// for minutes, and requests queue rather than drop meanwhile.
  static const _postSyncFindingsWait = Duration(seconds: 30);

  /// The cloud error that failed the last [libraryReplaceInfo] pre-check,
  /// held for the next [performSync] only. A revoked sign-in fails the
  /// pre-check first, and the provider clears the dead grant as it throws, so
  /// the sync that follows fails with just a generic "not authenticated". This
  /// keeps the provider's actionable message for that sync (issue #2332).
  String? _preCheckCloudError;

  SyncNotifier(this._syncRepository, this._ref) : super(const SyncState()) {
    _held = HeldAutoSync(
      holds: _ref.read(autoSyncHoldsProvider),
      runHeld: _runHeldAutoSync,
      resume: _scheduleAutoSync,
      onHeld: _deferArmedAutoSync,
    );
    _initialize();
    _listenForChanges();
  }

  /// Auto sync deferred while bulk work holds it (issue #5406).
  late final HeldAutoSync _held;

  /// The sync a hold lets through once per interval; auto sync may have been
  /// turned off since the change it stands for. One that fails is asked
  /// again, as a failed auto sync re-arms its timer: held, that is the next
  /// interval.
  Future<void> _runHeldAutoSync() async {
    if (!mounted || !_ref.read(syncBehaviorProvider).autoSyncEnabled) return;
    await performSync(auto: true);
    if (mounted && state.status == SyncStatus.error) _scheduleAutoSync();
  }

  /// A hold taken while a change's sync waited out its debounce, or while an
  /// auto sync was queued behind the one in flight: that sync is deferred
  /// with the rest, not run into the work that took the hold. A queued run
  /// with a manual press among its requests is left to run.
  void _deferArmedAutoSync() {
    final armed = _autoSyncTimer?.isActive ?? false;
    final queuedAuto = _queuedSyncAuto == true;
    if (!armed && !queuedAuto) return;
    _autoSyncTimer?.cancel();
    if (queuedAuto) _queuedSyncAuto = null;
    _held.defer();
  }

  /// An automatic sync asked for outside a change, such as the app coming
  /// back to the foreground: deferred like a change's while auto sync is
  /// held, else scheduled as one.
  void requestAutoSync() => _scheduleAutoSync();

  /// Get the current sync service (reads dynamically to get latest cloudProvider)
  SyncService get _syncService => _ref.read(syncServiceProvider);

  /// Localizations for the status text this notifier writes into
  /// [SyncState.message]. The notifier runs outside the widget tree
  /// (launch sync, resume sync, post-write debounce), so there is no
  /// BuildContext; resolve from the same locale setting MaterialApp uses.
  AppLocalizations get _l10n => l10nForLocaleTag(_ref.read(localeProvider));

  Future<void> _initialize() async {
    if (!mounted) return;
    // Restore the saved provider before reading sync state: restoreLastProvider
    // is async, so without awaiting it _initialize can race ahead and read a
    // null provider, skipping the post-restore intent and replaced-library
    // surfacing for the whole session. Mirrors _maybeSyncOnLaunch awaiting
    // reconcileDeviceIdentityProvider.
    try {
      await _ref.read(restoreLastProviderProvider.future);
    } catch (_) {
      // Non-fatal: proceed with whatever provider state exists.
    }
    if (!mounted) return;
    // On every page load, so the project is on record before an id changes.
    await _settleGoogleProject();
    if (!mounted) return;
    await refreshState();
    if (!mounted) return;

    // Every post-restore intent below needs a cloud provider. Without one, a
    // persisted Replace intent would drive performSync() into a "no provider
    // configured" error state on launch -- even for users who never enabled
    // cloud sync. Keep the intent dormant until a provider exists; it survives
    // in libraryEpochStore for a later launch that has one.
    final provider = _ref.read(cloudStorageProviderProvider);
    if (provider == null) return;

    // A Replace restore persists its cloud side as a pending intent; execute
    // it as soon as the app is back up, regardless of auto-sync settings.
    if (_ref.read(libraryEpochStoreProvider).pendingReplace != null) {
      unawaited(performSync());
      return;
    }

    // A Merge restore persists a post-restore intent: the restore dialog's
    // Merge choice is the consent, so force one sync that bypasses the
    // first-contact gate (auto:false) regardless of the auto-sync toggles.
    if (_ref.read(postRestoreSyncStoreProvider).pending) {
      unawaited(_runPostRestoreSync());
      return;
    }

    // On the other devices, surface a Replace-everywhere adoption proactively
    // (even with auto-sync off) so a paused device is never hidden behind a
    // manual Sync Now.
    unawaited(_detectReplacedLibraryForSurfacing());
  }

  /// Force the one consented post-restore sync. `performSync(auto:false)` skips
  /// the first-contact gate; the success path clears the intent.
  Future<void> _runPostRestoreSync() async {
    if (!mounted) return;
    state = state.copyWith(postRestoreSyncing: true);
    await performSync();
    if (mounted) state = state.copyWith(postRestoreSyncing: false);
  }

  /// On a device that did NOT restore, surface a Replace-everywhere adoption
  /// proactively -- even with auto-sync off -- so the pause is never hidden
  /// behind a manual Sync Now. Detection only; the destructive adopt stays
  /// behind the confirmation dialog.
  Future<void> _detectReplacedLibraryForSurfacing() async {
    final marker = await libraryReplaceInfo();
    if (marker == null || !mounted) return;
    // Surface only -- never sync from here. Only devices that HOLD dives pause
    // and need the unmissable prompt; an empty device has nothing to lose and
    // auto-adopts through performSync's own awaiting-adoption path on its next
    // sync. Syncing from a detection hook would also race other launch-time
    // syncs (and test setups), so detection stays pure: read marker, set state.
    final diveCount = await _ref.read(diveRepositoryProvider).getDiveCount();
    if (!mounted || diveCount == 0) return;
    state = state.copyWith(
      replaceAwaitingAdoption: true,
      replaceMarker: marker,
    );
  }

  void _listenForChanges() {
    _changeSubscription = SyncEventBus.changes.listen((_) {
      // What a view-only browser saves is a result it worked out itself.
      if (ViewOnlyMode.instance.isActive) return;
      // Refresh the displayed count REGARDLESS of the auto-sync setting.
      // _scheduleAutoSync returns immediately when auto-sync is off, which is
      // how the "Synced" chip used to survive a whole session of edits (#990):
      // nothing else recomputes pendingChanges between syncs.
      _schedulePendingCountRefresh();
      _scheduleAutoSync();
    });
  }

  /// Debounced: one local action (a bulk edit, a multi-entity save) fires many
  /// bus events, and each refresh is two queries.
  void _schedulePendingCountRefresh() {
    _pendingCountTimer?.cancel();
    _pendingCountTimer = Timer(
      const Duration(milliseconds: 400),
      _refreshPendingCount,
    );
  }

  /// Deliberately narrower than [refreshState]: this runs on every local write,
  /// so it must not probe the network via isSyncAvailable() nor rewrite
  /// status/message (which would stomp a sync or an error the user is reading).
  ///
  /// The debounce cancels pending TIMERS, not an in-flight refresh: once the
  /// queries are running, a later write can start a second refresh alongside
  /// the first. [_pendingCountGeneration] makes the newest caller the only one
  /// allowed to publish, so a slow earlier query cannot land a stale count on
  /// top of a fresher one.
  Future<void> _refreshPendingCount() async {
    if (!mounted) return;
    // A sync clears pending records as it publishes; its own post-sync
    // refreshState lands the settled number.
    if (state.status == SyncStatus.syncing) return;
    final generation = ++_pendingCountGeneration;
    try {
      final providerId = _ref.read(cloudStorageProviderProvider)?.providerId;
      final count = await _syncRepository.getUnsyncedChangeCount(
        providerId: providerId,
      );
      if (!mounted || generation != _pendingCountGeneration) return;
      if (state.pendingChanges == count) return;
      state = state.copyWith(pendingChanges: count);
    } catch (e) {
      // A count is advisory: leave the last known value rather than pushing
      // the whole page into an error state over a failed status query.
      _log.error('Failed to refresh pending count', error: e);
    }
  }

  void _scheduleAutoSync() {
    final settings = _ref.read(syncBehaviorProvider);
    if (!settings.autoSyncEnabled) return;
    // Bulk work changing something every few seconds holds auto sync: one
    // sync per change kept the device syncing for the whole run, next to
    // the work (issue #5406). Checked before the in-flight queueing, so a
    // held change never queues a run behind the current one either.
    if (_held.defer()) return;
    if (state.status == SyncStatus.syncing) {
      // A change landing mid-sync may postdate the publish snapshot, so this
      // sync might not carry it. Queue a run for after the flight instead of
      // dropping the trigger. The apply path never fires the bus, so a sync
      // cannot queue itself.
      if (_syncInFlight) _queueSync(auto: true);
      return;
    }

    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer(const Duration(seconds: 5), () {
      performSync(auto: true);
    });
  }

  /// [floor] is the share of the bar a superseded attempt already filled
  /// (issue #5971): its rerun fills the rest, so the bar never goes back.
  void _setupProgressCallback({double floor = 0.0}) {
    _syncService.setProgressCallback((progress) {
      // A launch-triggered sync can outlive this notifier (container torn
      // down mid-upload); progress ticks must not touch a disposed notifier.
      if (!mounted) return;
      state = state.copyWith(
        progress: floor + (1.0 - floor) * progress.progress,
        message: progress.message,
      );
    });
  }

  /// Refresh the sync state from the database.
  ///
  /// While a sync is running the status and message are that sync's: this
  /// updates only the counts then (issue #5812). The launch path and every
  /// visit to Cloud Sync call this, and a reset to idle mid-pull was never
  /// undone, because progress ticks write only progress and message: Home
  /// showed "Synced" over an import still in progress. Checked when the
  /// result lands, not when the queries start, since a sync can begin while
  /// they run. Keyed on the status, not [_syncInFlight]: the sync's own
  /// post-run settle calls this inside the flight to land idle.
  ///
  /// A sync that ran during the queries and has since ended owns the status
  /// and message too: this reading predates its outcome, and publishing an
  /// idle from it would hide that outcome, a failure included. After a
  /// successful sync (success, or hasConflicts from its result) the whole
  /// reading is dropped, since that sync's own settle lands fresher counts.
  /// After any other outcome the counts still land: nothing else would.
  ///
  /// Newest wins: a refresh that lands after a newer one has published (the
  /// sync's own settle included) is dropped, since its reading is older.
  Future<void> refreshState() async {
    final generation = ++_refreshGeneration;
    final syncingAtStart = state.status == SyncStatus.syncing;
    final runsAtStart = _syncingRuns;
    bool syncEndedMeanwhile() =>
        state.status != SyncStatus.syncing &&
        (syncingAtStart || _syncingRuns != runsAtStart);
    try {
      // Scope the displayed "last synced" to the active backend: after a
      // switch, showing the cursor from the old backend would claim we are
      // synced with a backend we have never contacted.
      final activeProvider = _ref.read(cloudStorageProviderProvider);
      final lastSync = await _syncRepository.getLastSyncTime(
        forProvider: activeProvider?.providerId,
      );
      // Same composite count the live refresh uses (record edits + tombstones
      // above the publish watermark), so the two paths cannot disagree.
      final pendingCount = await _syncRepository.getUnsyncedChangeCount(
        providerId: activeProvider?.providerId,
      );
      final conflictCount = await _syncRepository.getConflictCount();
      final isAvailable = await _syncService.isSyncAvailable();

      if (!mounted || generation < _publishedRefresh) return;
      final ended = syncEndedMeanwhile();
      if (ended &&
          (state.status == SyncStatus.success ||
              state.status == SyncStatus.hasConflicts)) {
        return;
      }
      final keepStatus = ended || state.status == SyncStatus.syncing;
      _publishedRefresh = generation;
      state = state.copyWith(
        lastSync: lastSync,
        // A backend this device never synced with has no time of its own;
        // keeping the old backend's would claim a sync that never happened.
        clearLastSync: lastSync == null,
        pendingChanges: pendingCount,
        conflicts: conflictCount,
        isAuthenticated: isAvailable,
        status: keepStatus
            ? state.status
            : conflictCount > 0
            ? SyncStatus.hasConflicts
            : SyncStatus.idle,
        message: keepStatus ? state.message : null,
      );
    } catch (e) {
      // A newer refresh has already published: its reading stands.
      if (!mounted || generation < _publishedRefresh) return;
      // A failed status query must not end a running sync as an error, nor
      // replace the outcome of one that ended meanwhile; the sync reports its
      // own.
      if (state.status == SyncStatus.syncing || syncEndedMeanwhile()) {
        _log.error(
          'Failed to refresh sync state while a sync ran; keeping its status',
          error: e,
        );
        return;
      }
      // Published too: an older refresh landing later must not replace this
      // newer error with its idle reading.
      _publishedRefresh = generation;
      state = state.copyWith(
        status: SyncStatus.error,
        message: _l10n.settings_cloudSync_message_loadStateFailed(e),
      );
    }
  }

  /// Before anything asks what this device has synced: a browser whose
  /// Google client id moved to another project has not synced with the
  /// library there (issue #4167). Never in the sample logbook, whose
  /// database holds none of these records.
  ///
  /// For any step outside a sync. While a sync runs, the records may still
  /// be another project's, and [_recheckFirstContact] keeps that in mind.
  Future<void> _settleGoogleProject() async {
    final settled = await _checkGoogleProject((p) => p.settleBetweenSyncs());
    _recheckFirstContact = !settled;
  }

  /// Whether the sync the user starts next has to look for a first contact
  /// itself: the check before it may have gone by another project's records.
  /// An earlier sync, or another tab, may drop them before it runs, and then
  /// it finds nothing amiss.
  bool _recheckFirstContact = false;

  /// What [check] answers, or false when it fails.
  Future<bool> _checkGoogleProject(
    Future<bool> Function(SyncedGoogleProject project) check,
  ) async {
    if (DemoModeGate.instance.isActive) return false;
    try {
      return await check(_ref.read(syncedGoogleProjectProvider));
    } catch (e, st) {
      _log.warning(
        'Could not check the Google project of the sync records',
        error: e,
        stackTrace: st,
      );
    }
    return false;
  }

  /// Non-null when the NEXT sync would be this device's first contact with
  /// existing cloud data while this device already holds dives -- the case
  /// where a sync irreversibly combines two libraries (and duplicates any
  /// dives that were imported separately on each device). The UI must
  /// confirm before running that sync; auto-sync defers it entirely.
  ///
  /// Always null in a view-only browser (issue #4165): it has no dives of
  /// its own to combine.
  Future<FirstSyncMergeInfo?> firstSyncMergeInfo() async {
    await _settleGoogleProject();
    if (!mounted) return null;
    final info = await _firstContact();
    // The caller asks now, so the sync need not.
    if (info != null) _recheckFirstContact = false;
    return info;
  }

  /// [firstSyncMergeInfo] by the records as they stand: a sync has settled
  /// whose they are.
  Future<FirstSyncMergeInfo?> _firstContact() async {
    if (ViewOnlyMode.instance.isActive) return null;
    try {
      final provider = _ref.read(cloudStorageProviderProvider);
      if (provider == null) return null;
      // An established device is never first-contact: a restore wipes the
      // in-DB cursor (lastSyncTime), but this anchor survives, so the gate
      // must not re-fire for a device that already merged here.
      if (_ref
          .read(establishedProviderStoreProvider)
          .contains(provider.providerId)) {
        return null;
      }
      // Scoped: first contact is per-backend. A cursor minted against a
      // backend the user switched away from must not mask the first,
      // library-combining sync against the new one.
      final lastSync = await _syncRepository.getLastSyncTime(
        forProvider: provider.providerId,
      );
      if (lastSync != null) return null;
      final localDives = await _ref.read(diveRepositoryProvider).getDiveCount();
      if (localDives == 0) return null;
      final peers = await _ref
          .read(syncInitializerProvider)
          .peerSyncFiles(provider)
          .timeout(const Duration(seconds: 8));
      if (peers.isEmpty) return null;
      return FirstSyncMergeInfo(
        peerFileCount: peers.length,
        localDiveCount: localDives,
      );
    } catch (e) {
      // The guard must never block sync outright; on failure fall through
      // to normal behavior.
      _log.warning('First-contact check failed: $e');
      return null;
    }
  }

  /// Non-null when the cloud library was replaced under an epoch this device
  /// has not accepted -- the next sync would halt for adoption. Mirrors the
  /// [firstSyncMergeInfo] pre-check pattern for the Sync Now button.
  ///
  /// Always null in a view-only browser, which follows the replacement by
  /// itself.
  Future<LibraryEpochMarker?> libraryReplaceInfo() async {
    if (ViewOnlyMode.instance.isActive) return null;
    try {
      // Load any stored encryption key BEFORE resolving the provider, for the
      // same reason performSync does: the provider wrap watches the SESSION, so
      // reading it first hands back the raw provider and every byte of an
      // encrypted library reads as an opaque SBE1 envelope. This runs from an
      // unawaited launch hook (_detectReplacedLibraryForSurfacing), which is
      // precisely when the session has not been loaded yet -- so without this
      // an encrypted library could never surface a replace at all.
      await _ref.read(encryptionKeyNotifierProvider.notifier).ensureLoaded();
      if (!mounted) return null;
      final provider = _ref.read(cloudStorageProviderProvider);
      if (provider == null) return null;
      final store = _ref.read(libraryEpochStoreProvider);
      if (store.pendingReplace != null) return null; // we ARE the replacer
      // Deliberately shorter than the marker read's own 30 s listing cap.
      // Sync Now awaits this advisory check before the sync starts, so a slow
      // connection would otherwise stall the button; when it gives up,
      // performSync's epoch gate reads the marker with the full allowance and
      // still surfaces the replace (awaitingAdoption sets the banner).
      final marker = await _syncService
          .readLibraryEpochMarker(provider)
          .timeout(const Duration(seconds: 8));
      if (marker == null) return null;
      final accepted =
          await _syncRepository.getLastAcceptedEpochId() ??
          store.lastAcceptedEpochId;
      if (marker.epochId == accepted) return null;
      return marker;
    } on SyncEncryptionRequired {
      // Encrypted with no key on this device yet: an expected state, not a
      // fault. performSync halts with awaitingPassphrase and the UI prompts,
      // so this pre-check simply has nothing to report -- logging it as a
      // warning on every launch would be noise.
      _log.debug('Library replace pre-check skipped: library is locked');
      return null;
    } on CloudStorageException catch (e) {
      _log.warning('Library replace pre-check failed: $e');
      _preCheckCloudError = e.message;
      return null;
    } catch (e) {
      // Never block the button on this pre-check; performSync gates anyway.
      _log.warning('Library replace pre-check failed: $e');
      return null;
    }
  }

  /// (name, shortId) per peer the epoch fence held back. Returns the raw
  /// pieces rather than finished strings: a notifier has no BuildContext, so
  /// the unnamed-device fallback has to be localized by the page. Sorted so
  /// the banner text is stable across syncs instead of reordering each pull.
  ///
  /// Static and visible for testing for the same reason as
  /// [SyncService.pullResultMessages]: it is pure, and the naming/fallback/
  /// ordering rules deserve tests that do not need a container.
  @visibleForTesting
  static List<({String? name, String shortId})> skippedPeerLabels(
    SyncResult result,
  ) => heldPeerLabels(result.skippedPeerDeviceIds, result.skippedPeerNames);

  /// (name, shortId) per held peer, shared by the epoch-fence, newer-schema,
  /// older-schema and read-failed banners. Sorted so the banner text is stable across syncs
  /// instead of reordering each pull.
  @visibleForTesting
  static List<({String? name, String shortId})> heldPeerLabels(
    Set<String> ids,
    Map<String, String> names,
  ) {
    final entries =
        ids.map((id) {
          final name = names[id];
          final shortId = id.length > 8 ? id.substring(0, 8) : id;
          return (
            name: (name != null && name.isNotEmpty) ? name : null,
            shortId: shortId,
          );
        }).toList()..sort(
          (a, b) => (a.name ?? a.shortId).compareTo(b.name ?? b.shortId),
        );
    return entries;
  }

  /// Blast radius for the Replace confirmation. Never throws: a failed or slow
  /// peer listing degrades to a null count, because a pre-check must not gate
  /// the escape hatch it is describing.
  Future<ReplacePreflight> replacePreflight() async {
    final localDives = await _ref.read(diveRepositoryProvider).getDiveCount();
    final provider = _ref.read(cloudStorageProviderProvider);
    if (provider == null) {
      return ReplacePreflight(localDiveCount: localDives);
    }
    try {
      final peers = await _ref
          .read(syncInitializerProvider)
          .peerSyncFiles(provider)
          .timeout(const Duration(seconds: 8));
      return ReplacePreflight(
        localDiveCount: localDives,
        peerFileCount: peers.length,
      );
    } catch (e) {
      _log.warning('Replace preflight peer listing failed: $e');
      return ReplacePreflight(localDiveCount: localDives);
    }
  }

  /// Make this device's library the one every device uses.
  ///
  /// Arms the replace intent, then syncs: the epoch gate checks pendingReplace
  /// BEFORE reading the cloud marker, so this also works on a device currently
  /// fenced off awaiting someone else's adoption -- it is the universal escape
  /// hatch. If the sync fails the intent survives, and the next sync (or the
  /// launch sync) retries rather than merging.
  ///
  /// The CALLER is responsible for the safety backup (cloud_sync_page runs it
  /// via backupServiceProvider to avoid a provider import cycle), matching
  /// [adoptReplacedLibrary].
  Future<void> replaceCloudLibraryFromThisDevice() async {
    final provider = _ref.read(cloudStorageProviderProvider);
    if (provider == null) {
      state = state.copyWith(
        status: SyncStatus.error,
        message: _l10n.settings_cloudSync_message_noProviderConfigured,
      );
      return;
    }
    await _ref.read(settleBeforeReplaceProvider)();
    if (!mounted) return;
    final store = _ref.read(libraryEpochStoreProvider);
    // Already armed (a previous attempt failed mid-flight): do not mint a
    // second epoch, just drive the pending one to completion.
    if (store.pendingReplace == null) {
      await LibraryReplaceIntent(
        SyncDeviceMetadata(_syncRepository).resolve,
        store,
      ).mint();
    }
    await performSync();
  }

  /// After a successful sync, if an old backend is armed for cleanup and we
  /// just synced against a DIFFERENT backend, surface the cleanup offer. The
  /// different-backend guard means the first real sync on the new backend has
  /// landed -- only then is deleting the old copy safe.
  Future<void> _surfaceOldBackendCleanupOffer() async {
    final pending = _ref.read(libraryMovedStoreProvider).pendingCleanup;
    if (pending == null) return;
    final active = _ref.read(cloudStorageProviderProvider);
    if (active == null || active.providerId == pending) return;
    if (!mounted) return;
    state = state.copyWith(cleanupOldBackendProviderId: pending);
  }

  /// Record this device leaving [oldProvider] for the backend [toProviderId].
  /// Called when the user confirms a backend switch, BEFORE the active
  /// provider selection changes (so [oldProvider] is still reachable):
  ///
  /// - stamps the (possibly legacy/unstamped) cursor for the old backend, so
  ///   it cannot read as "synced here" against the new one;
  /// - leaves a "library moved" marker on the old backend so a straggler still
  ///   pointed there learns where the library went instead of syncing into an
  ///   abandoned copy forever;
  /// - arms the old backend for optional cleanup after the first successful
  ///   sync on the new one.
  ///
  /// All steps are best-effort: a switch must never be blocked by the old
  /// backend being unreachable.
  Future<void> recordBackendDeparture({
    required CloudStorageProvider oldProvider,
    required String toProviderId,
    String? toProviderName,
  }) async {
    final oldId = oldProvider.providerId;
    try {
      await _syncRepository.stampLegacyCursorProvider(oldId);
    } catch (e) {
      _log.warning('Could not stamp cursor for old backend $oldId: $e');
    }

    final meta = await _deviceMetadata();
    final marker = LibraryMovedMarker(
      movedAt: DateTime.now().millisecondsSinceEpoch,
      toProviderId: toProviderId,
      toProviderName: toProviderName,
      deviceId: meta.$1,
      deviceName: meta.$2,
      appVersion: meta.$3,
    );
    await _syncService.writeLibraryMovedMarker(oldProvider, marker);
    await _ref.read(libraryMovedStoreProvider).setPendingCleanup(oldId);
    _log.info('Recorded backend departure $oldId -> $toProviderId');
  }

  /// Network pre-check: does the backend we are on carry a "moved" marker
  /// pointing at a DIFFERENT backend that we have not acknowledged? If so,
  /// surface it; the banner offers to follow the move. Never throws.
  Future<void> checkLibraryMoved() async {
    try {
      final provider = _ref.read(cloudStorageProviderProvider);
      if (provider == null) return;
      final marker = await _syncService.readLibraryMovedMarker(provider);
      if (!mounted) return;
      final store = _ref.read(libraryMovedStoreProvider);
      // A marker pointing at the backend we are already on is not a move away
      // from us; ignore it. So is one the user already dismissed.
      if (marker == null ||
          marker.toProviderId == provider.providerId ||
          store.isAcknowledged(marker)) {
        if (state.movedMarker != null) {
          state = state.copyWith(movedMarker: null);
        }
        return;
      }
      state = state.copyWith(movedMarker: marker);
    } catch (e) {
      _log.warning('Library moved pre-check failed: $e');
    }
  }

  /// Dismiss the "library moved" banner and remember the dismissal so the
  /// same move does not re-notify on the next sync.
  Future<void> acknowledgeMoved() async {
    final marker = state.movedMarker;
    if (marker != null) {
      await _ref.read(libraryMovedStoreProvider).acknowledge(marker);
    }
    if (!mounted) return;
    state = state.copyWith(movedMarker: null);
  }

  /// Delete the orphaned data left on a backend the user switched away from,
  /// in response to the post-switch cleanup offer. Best-effort; clears the
  /// offer regardless so it is not presented again.
  Future<void> cleanupOldBackendData() async {
    final id = state.cleanupOldBackendProviderId;
    final store = _ref.read(libraryMovedStoreProvider);
    if (id != null) {
      try {
        final type = CloudProviderType.values
            .where((t) => t.name == id)
            .firstOrNull;
        if (type == null) {
          _log.warning('Old-backend cleanup skipped: unknown backend $id');
        } else {
          // The offer was made for the library Google Drive opened then. A
          // client id of another project opens another one, and drops the
          // stored offer (issue #4167), here or in another tab.
          await _ref.read(syncedGoogleProjectProvider).settleWaiting();
          if (store.pendingCleanup == id) {
            await _syncService.cleanupOldBackend(
              cloudProviderInstanceFor(type),
            );
          } else {
            _log.info('Old-backend cleanup skipped: $id is not that one now');
          }
        }
      } catch (e) {
        _log.warning('Old-backend cleanup failed for $id: $e');
      }
    }
    await store.clearPendingCleanup();
    if (!mounted) return;
    state = state.copyWith(cleanupOldBackendProviderId: null);
  }

  /// Decline the post-switch cleanup offer: leave the old backend's data in
  /// place (the user may still want it) and stop offering.
  Future<void> dismissOldBackendCleanup() async {
    await _ref.read(libraryMovedStoreProvider).clearPendingCleanup();
    if (!mounted) return;
    state = state.copyWith(cleanupOldBackendProviderId: null);
  }

  /// Device identity for a marker: (deviceId, deviceName, appVersion). Each
  /// piece degrades to a safe default; markers are shown in banners so the
  /// origin must always be displayable.
  Future<(String, String?, String?)> _deviceMetadata() async {
    final identity = await SyncDeviceMetadata(_syncRepository).resolve();
    return (identity.id, identity.name, identity.appVersion);
  }

  /// Adopt the replaced cloud library. The CALLER is responsible for the
  /// safety backup (cloud_sync_page runs it via backupServiceProvider to
  /// avoid a provider import cycle). Ends with a follow-up sync that uploads
  /// this device's freshly stamped file.
  Future<void> adoptReplacedLibrary() async {
    if (_syncInFlight || state.status == SyncStatus.syncing) return;
    _syncingRuns++;
    state = state.copyWith(
      status: SyncStatus.syncing,
      message: _l10n.settings_cloudSync_message_adopting,
    );
    final result = await _syncService.adoptReplacedLibrary();
    if (!result.isSuccess) {
      state = state.copyWith(
        status: SyncStatus.error,
        message: result.message ?? _l10n.settings_cloudSync_message_adoptFailed,
      );
      await _recordRefusal(result);
      return;
    }
    await realignActiveDiverAfterDataReplace(
      _ref.read(sharedPreferencesProvider),
    );
    state = state.copyWith(
      status: SyncStatus.idle,
      replaceAwaitingAdoption: false,
      replaceMarker: null,
      message: null,
    );
    await performSync();
  }

  /// Perform a sync operation.
  ///
  /// [auto] marks unattended triggers (launch, resume, post-write debounce).
  /// An auto sync defers this device's FIRST library-combining contact to a
  /// manual, user-confirmed Sync Now instead of merging unannounced.
  Future<void> performSync({bool auto = false}) async {
    if (DemoModeGate.instance.isActive) return;
    _log.debug('performSync() called');
    if (_syncInFlight) {
      // One sync at a time, but a request is never lost: the flight runs it
      // when it ends. Dropping it left the post-sync window (findings, GPS
      // and gallery stamps, all made after the publish) deaf to Sync presses
      // until the app restarted (issue #3265).
      _log.debug('Sync in flight, queueing another run after it');
      _queueSync(auto: auto);
      return;
    }
    if (state.status == SyncStatus.syncing) {
      _log.debug('Already syncing, returning early');
      return;
    }
    _setInFlight(true);
    try {
      var runAuto = auto;
      var followUpAllowed = true;
      while (true) {
        // One merge into the database at a time, shared with the library
        // library sync (issue #2567).
        // And one tab at a time in a browser: two tabs share the database
        // and would otherwise reuse one changeset sequence.
        final succeeded = await SyncCoordinator.run(
          () => withCrossTabLock(
            kSyncCrossTabLock,
            () => _runSyncOnce(auto: runAuto),
          ),
        );
        if (!mounted) return;
        final queued = _queuedSyncAuto;
        _queuedSyncAuto = null;
        if (queued != null) {
          runAuto = queued;
          continue;
        }
        // The post-sync work runs after the publish, so whatever it marked
        // pending is still unsynced although the sync reported success. Send
        // it now, so one press publishes everything. Once per flight: two
        // devices whose post-sync work rewrites each other's rows would
        // otherwise keep triggering each other's follow-ups.
        if (succeeded && followUpAllowed && state.pendingChanges > 0) {
          // While bulk work holds auto sync it keeps writing, so this would
          // run after every held sync, next to the work (issue #5406): an
          // automatic run leaves what is left to the hold, like a change.
          if (runAuto && _held.defer()) return;
          _log.info(
            'Running a follow-up sync for ${state.pendingChanges} changes '
            'made after the publish',
          );
          followUpAllowed = false;
          continue;
        }
        return;
      }
    } finally {
      _setInFlight(false);
    }
  }

  /// Waits, within [_postSyncFindingsWait], until the summary scheduler's
  /// queue stops changing. One await is not enough: a findings pass that met
  /// dives with no summary queues another batch, replacing the tail read
  /// before it, and that batch can stamp rows too.
  Future<void> _awaitPostSyncFindings() async {
    final scheduler = SensorSummaryScheduler.instance;
    final deadline = DateTime.now().add(_postSyncFindingsWait);
    var tail = scheduler.idle;
    while (true) {
      final left = deadline.difference(DateTime.now());
      if (left <= Duration.zero) return;
      await tail.timeout(left, onTimeout: () {});
      final next = scheduler.idle;
      if (identical(next, tail)) return;
      tail = next;
    }
  }

  /// Folds a request into the one queued run (see [_queuedSyncAuto]).
  void _queueSync({required bool auto}) {
    _queuedSyncAuto = (_queuedSyncAuto ?? true) && auto;
  }

  /// Remembers a failed attempt against the active backend for Settings >
  /// Data health, which must still show it after a restart.
  Future<void> _recordSyncFailure(SyncFailureKind kind, String message) async {
    final providerId = _ref.read(cloudStorageProviderProvider)?.providerId;
    if (providerId == null) return;
    await _ref
        .read(syncFailureProvider.notifier)
        .record(
          SyncFailureRecord(
            providerId: providerId,
            at: DateTime.now(),
            kind: kind,
            message: message,
          ),
        );
  }

  /// For an operation outside [performSync]: a refusal it met has to reach
  /// Data health, or its error offers no sign-in (issue #3811).
  Future<void> _recordRefusal(SyncResult result) async {
    if (!result.accessRefused) return;
    await _recordSyncFailure(SyncFailureKind.auth, result.message ?? '');
  }

  /// The backend and account a sync runs against, as far as the notifier
  /// can tell: a rerun into the same one needs no fresh consent. An account
  /// still loading counts as unknown, as in [cloudStorageProviderProvider]:
  /// while it reloads it still reports the previous account, so a switch to
  /// another account of the same kind would read as no change.
  String? _currentBackendKey() {
    final provider = _ref.read(cloudStorageProviderProvider);
    if (provider == null) return null;
    final accountAsync = _ref.read(selectedSyncAccountProvider);
    final account = accountAsync.isLoading ? null : accountAsync.value;
    return '${provider.providerId}/${account?.id}';
  }

  /// Runs a sync on the current service, and again, up to three times, while
  /// a settings change replaces the service under the run: a replaced run
  /// stops before pulling or publishing through the old provider (issue
  /// #5971). Null when it stopped instead, with the state set: the notifier
  /// was disposed, or the current backend needs first-contact confirmation.
  ///
  /// [coveredBackend] is the backend and account (see [_currentBackendKey])
  /// the run already has the diver's go-ahead for: the one a manual sync
  /// was confirmed against, or the one this device has just adopted its
  /// whole library from. A rerun into it skips the first-contact check,
  /// which would ask again about a merge already agreed to, or about the
  /// adopted library itself (an adopt records no sync time). A rerun into
  /// any other backend or account is checked.
  ///
  /// What the superseded attempts pulled is added to the final result: the
  /// rerun finds those rows already merged. Their conflicts stay recorded,
  /// as every unresolved conflict does.
  Future<SyncResult?> _syncRerunningSuperseded({
    required String? coveredBackend,
  }) async {
    // A service nobody listens to is only replaced, and so retired, once
    // something reads it again. Held for the run, it is retired as soon as
    // the settings under it change.
    final held = _ref.container.listen(syncServiceProvider, (_, _) {});
    try {
      return await _syncRerunning(coveredBackend: coveredBackend);
    } finally {
      held.close();
    }
  }

  Future<SyncResult?> _syncRerunning({required String? coveredBackend}) async {
    _setupProgressCallback();
    var result = await _syncService.performSync();
    var earlierRecords = 0;
    var earlierConflicts = 0;
    for (var rerun = 0; result.superseded && rerun < 3; rerun++) {
      if (!mounted) return null;
      earlierRecords += result.recordsSynced;
      earlierConflicts += result.conflictsFound;
      final covered =
          coveredBackend != null && _currentBackendKey() == coveredBackend;
      if (!covered && await firstSyncMergeInfo() != null) {
        if (!mounted) return null;
        _log.info(
          'Not re-running a superseded sync: first contact with the '
          'current backend needs confirmation',
        );
        state = state.copyWith(
          status: SyncStatus.idle,
          firstSyncAwaitingConfirmation: true,
          message: _l10n.settings_cloudSync_message_firstSyncNeedsConfirm,
          progress: null,
        );
        return null;
      }
      if (!mounted) return null;
      _setupProgressCallback(floor: state.progress ?? 0.0);
      result = await _syncService.performSync();
    }
    return result.withEarlierPulls(
      recordsSynced: earlierRecords,
      conflictsFound: earlierConflicts,
    );
  }

  /// One sync, run inside [performSync]'s single flight. True when it
  /// completed successfully (with or without conflicts).
  Future<bool> _runSyncOnce({required bool auto}) async {
    // Entered from the coordinator's queue, so the notifier may have been
    // disposed while another merge held the gate.
    if (!mounted) return false;
    var succeeded = false;
    // A run starts (issue #5218): a listener notes which sync it is on.
    final runs = _ref.read(syncRunsProvider.notifier);
    runs.state = (
      started: runs.state.started + 1,
      completed: runs.state.completed,
    );
    // An auto-sync armed before this run is covered by it: the publish reads
    // every change made so far. Firing afterwards would only repeat it. A run
    // that fails re-arms it below, keeping the retry that timer would have
    // been.
    final autoSyncWasArmed = _autoSyncTimer?.isActive ?? false;
    _autoSyncTimer?.cancel();
    // Files found damaged are read again when the diver asks (issue #4165).
    if (!auto && ViewOnlyMode.instance.isActive) {
      await _ref.read(libraryEpochStoreProvider).setRefusedRead(null);
      if (!mounted) return false;
    }
    // Load any stored encryption key BEFORE resolving the sync service:
    // the provider wrap watches the session, so a launch-triggered sync
    // must not race the async key load and run unencrypted-eyed.
    await _ref.read(encryptionKeyNotifierProvider.notifier).ensureLoaded();
    if (!mounted) return false;
    final projectMoved = await _checkGoogleProject((p) => p.settle());
    if (!mounted) return false;

    // A sync the user started was checked before it began, but not against
    // records moved to another project since, by this run or before it. A
    // Replace joins no library, so it has nothing to ask.
    final checkedTooEarly =
        (projectMoved || _recheckFirstContact) &&
        _ref.read(libraryEpochStoreProvider).pendingReplace == null;
    if (!auto) _recheckFirstContact = false;
    if (auto || checkedTooEarly) {
      final info = await _firstContact();
      if (!mounted) return false;
      if (info != null) {
        _log.info(
          'Deferring a sync: first contact with existing cloud data '
          'needs user confirmation',
        );
        state = state.copyWith(
          firstSyncAwaitingConfirmation: true,
          message: _l10n.settings_cloudSync_message_firstSyncNeedsConfirm,
        );
        return false;
      }
    }

    _syncingRuns++;
    state = state.copyWith(
      status: SyncStatus.syncing,
      message: _l10n.settings_cloudSync_message_startingSync,
      progress: 0.0,
      newerSchemaPeerLabels: const [],
      olderSchemaPeerLabels: const [],
      skippedPeerLabels: const [],
      readFailedPeerLabels: const [],
      firstSyncAwaitingConfirmation: false,
      replaceAwaitingAdoption: false,
      needsPassphrase: false,
      replaceMarker: null,
    );

    // Consumed here whatever the outcome, so a later, unrelated sign-in
    // failure never replays it.
    final preCheckCloudError = _preCheckCloudError;
    _preCheckCloudError = null;
    try {
      // Inside the try: this may be the run's first read of the sync service,
      // and a throw before the catch would leave the status on syncing, which
      // refreshState no longer resets (issue #5812), so every later run would
      // be refused as already syncing.
      _log.debug('Calling _syncService.performSync()...');
      final first = await _syncRerunningSuperseded(
        coveredBackend: _currentBackendKey(),
      );
      if (first == null) return false;
      var result = first;
      if (result.status == SyncResultStatus.authError &&
          preCheckCloudError != null) {
        result = SyncResult(
          status: result.status,
          message: preCheckCloudError,
          accessRefused: result.accessRefused,
        );
      }
      _log.debug('Result: ${result.status}, message: ${result.message}');
      // This notifier can be disposed while a launch-triggered sync is in
      // flight; never touch state after an await without re-checking.
      if (!mounted) return false;
      // A sync can adopt a fresh identity (a cloned twin, or our own id's
      // files with no local library), so the conflict dialog's id is stale.
      _ref.invalidate(conflictLocalDeviceProvider);

      if (result.status == SyncResultStatus.awaitingAdoption) {
        final diveCount = await _ref
            .read(diveRepositoryProvider)
            .getDiveCount();
        if (!mounted) return false;
        if (diveCount == 0) {
          // Nothing local to lose: adopt silently, like an empty device
          // joining sync, then run the normal sync to upload our file.
          final adoptedFrom = _currentBackendKey();
          final adopt = await _syncService.adoptReplacedLibrary();
          if (adopt.isSuccess) {
            await realignActiveDiverAfterDataReplace(
              _ref.read(sharedPreferencesProvider),
            );
            final followUp = await _syncRerunningSuperseded(
              coveredBackend: adoptedFrom,
            );
            if (followUp == null) return false;
            result = followUp;
          } else {
            result = adopt;
          }
          if (!mounted) return false;
          _ref.invalidate(conflictLocalDeviceProvider);
        } else {
          state = state.copyWith(
            status: SyncStatus.idle,
            replaceAwaitingAdoption: true,
            replaceMarker: result.replaceMarker,
            message: _l10n.settings_cloudSync_message_replacePaused,
            progress: null,
          );
          return false;
        }
      }

      if (result.status == SyncResultStatus.awaitingPassphrase) {
        state = state.copyWith(
          status: SyncStatus.idle,
          needsPassphrase: true,
          message:
              result.message ??
              _l10n.settings_cloudSync_message_encryptedPaused,
          progress: null,
        );
        return false;
      }

      if (result.isSuccess) {
        succeeded = true;
        // A completed pull, with or without conflicts (issue #5218).
        runs.state = (
          started: runs.state.started,
          completed: runs.state.completed + 1,
        );
        await _ref
            .read(syncFailureProvider.notifier)
            .clearFor(_ref.read(cloudStorageProviderProvider)?.providerId);
        if (!mounted) return false;
        final defaultMessage = switch (result.behind) {
          ViewOnlyBehind.incomplete => _l10n.viewOnly_behind_incomplete,
          ViewOnlyBehind.newerVersion => _l10n.viewOnly_behind_newer,
          null when result.conflictsFound > 0 =>
            _l10n.settings_cloudSync_message_completedWithConflicts,
          null => _l10n.settings_cloudSync_message_completedSuccessfully,
        };
        state = state.copyWith(
          status: result.conflictsFound > 0
              ? SyncStatus.hasConflicts
              : SyncStatus.success,
          message: result.message ?? defaultMessage,
          lastSync: result.lastSyncTime,
          conflicts: result.conflictsFound,
          newerSchemaPeerLabels: heldPeerLabels(
            result.newerSchemaPeerDeviceIds,
            result.newerSchemaPeerNames,
          ),
          olderSchemaPeerLabels: heldPeerLabels(
            result.olderSchemaPeerDeviceIds,
            result.olderSchemaPeerNames,
          ),
          skippedPeerLabels: skippedPeerLabels(result),
          readFailedPeerLabels: heldPeerLabels(
            result.readFailedPeerDeviceIds,
            result.readFailedPeerNames,
          ),
          behind: result.behind,
          progress: 1.0,
        );
        // Mark this provider established and consume any post-restore intent:
        // a future restore that wipes the in-DB cursor must not make this
        // device look like first-contact again, and the Merge restore's
        // one-shot intent is now satisfied.
        final syncedProvider = _ref.read(cloudStorageProviderProvider);
        if (syncedProvider != null) {
          await _ref
              .read(establishedProviderStoreProvider)
              .add(syncedProvider.providerId);
        }
        await _ref.read(postRestoreSyncStoreProvider).clear();
        // The jobs below either write what other devices should have, or offer
        // to change a store, so a view-only browser (issue #4165) runs only
        // the two sweeps.
        final viewOnly = ViewOnlyMode.instance.isActive;
        if (!viewOnly) await _surfaceOldBackendCleanupOffer();
        // Dropbox rows with no account id on record get it here, after the
        // pull: a roster write before it would stamp a fresh clock on a stale
        // row and undo a peer's edit to it. Every completed sync, so a lookup
        // that failed, or a row an older peer synced in without an id, is
        // picked up again; the pass spaces out its own retries, and a roster
        // with nothing to record costs one read. Swallows its own errors, and
        // each lookup has a deadline, so a Dropbox that never answers cannot
        // hold the sync lock.
        if (!viewOnly) await _ref.read(dropboxAccountIdBackfillProvider).run();
        if (!mounted) return false;
        // Sensor summaries and derived metrics are device-local: dives this
        // sync pulled in have none until the stale sweep builds them, and a
        // first sync can land after the launch sweep ran. The sweep is also
        // what rebuilds them for a dive whose profile or pressure series
        // changed in this pull, since series never re-stamp their dive
        // (#1769) and only the source stamp sees them. Single-flight, a
        // no-op when current; the condition findings follow the batch it
        // runs.
        SensorSummaryScheduler.instance.scheduleStaleSweep();
        DerivedMetricsScheduler.instance.scheduleStaleSweep();
        // A device syncing with a backend another one moved away from learns
        // of the move here, the moment it is using the now-orphaned copy. It
        // only reads, so a view-only browser hears of it too.
        await checkLibraryMoved();
        if (!mounted) return false;
        if (!viewOnly) {
          await _writingPostSyncJobs();
          if (!mounted) return false;
        }
      } else {
        final message =
            result.message ?? _l10n.settings_cloudSync_message_syncFailed;
        state = state.copyWith(
          status: SyncStatus.error,
          message: message,
          progress: null,
        );
        await _recordSyncFailure(switch (result.status) {
          SyncResultStatus.networkError => SyncFailureKind.network,
          // No session here is read live from isAuthenticated, so it clears
          // itself. Stored as a sign-in failure, an offline cold launch would
          // keep asking for a sign-in after the network came back.
          SyncResultStatus.authError =>
            result.accessRefused
                ? SyncFailureKind.auth
                : SyncFailureKind.network,
          _ => SyncFailureKind.other,
        }, message);
        if (!mounted) return false;
      }
    } catch (e) {
      if (!mounted) return false;
      final l10n = _l10n;
      final phase =
          state.message ?? l10n.settings_cloudSync_message_phaseDefault;
      final message = l10n.settings_cloudSync_message_syncErrorDuring(phase, e);
      state = state.copyWith(
        status: SyncStatus.error,
        message: message,
        progress: null,
      );
      await _recordSyncFailure(
        isAccessRefused(e) ? SyncFailureKind.auth : SyncFailureKind.other,
        message,
      );
      if (!mounted) return false;
    }

    // Refresh state after a brief delay so status is readable.
    if (state.status == SyncStatus.success ||
        state.status == SyncStatus.hasConflicts) {
      // The findings pass that follows the summary sweep is the post-sync
      // work most likely to mark rows pending, and it runs unawaited. Give it
      // a bounded wait, so the settled count below (and with it the
      // follow-up decision in performSync) sees what it wrote.
      await _awaitPostSyncFindings();
      if (!mounted) return false;
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted) return false;
      await refreshState();
    }
    if (!succeeded && autoSyncWasArmed && mounted) _scheduleAutoSync();
    return succeeded;
  }

  /// The jobs after a successful sync that write to the logbook, so its
  /// other devices get the results at the next one.
  Future<void> _writingPostSyncJobs() async {
    // A GPS track that just synced in may cover dives imported earlier
    // on this device (phone-records/desktop-imports race): sweep
    // GPS-less dives against the freshly merged tracks. Best-effort.
    try {
      await _ref.read(gpsTrackMatchServiceProvider).sweep();
    } catch (e, stackTrace) {
      // Matching is an enhancement; the sync itself succeeded. Log so
      // "why didn't my dives get positioned?" is diagnosable.
      _log.error(
        'Post-sync GPS match sweep failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
    // No underwater-route sweep here: a sweep no longer links
    // anything by itself (#2394: confirming a dive is always the
    // diver's own choice), and the routes list's pending-choice hint
    // already refreshes when synced routes land.
    // Gallery rows linked before links recorded an origin learn it
    // here (media sync program spec 6.1). After a sync, never at
    // launch: a stamp bumps the row clock, so this device's copies
    // should be as fresh as a pull makes them. Awaited, so it stays
    // inside this sync's single flight: a stamp republishes the row,
    // and a second sync merging or publishing mid-stamp would reopen
    // the stale-copy window it waits here to avoid. Once per device
    // (a flag read after that), and it contains its own failures.
    await _ref.read(galleryOriginBackfillProvider)();
    // The notifier can be disposed while the backfill runs, and the
    // settle below reads state.
    if (!mounted) return;
    // Then the iCloud identifiers of this device's own gallery rows
    // (spec 6.2), for the same reasons, once the origins it relies on
    // are stamped. At most once a day, and contains its own failures.
    await _ref.read(galleryCloudIdBackfillProvider)();
    if (!mounted) return;
    // Gear files a peer linked, or that only became readable here once
    // this sync fetched their store copy, move into Documents (#3333).
    // Outside the flight: it may download and copy files, and nothing
    // in this sync waits on it. Contains its own failures.
    unawaited(_ref.read(equipmentFileConversionProvider)());
  }

  /// Resolve a conflict
  Future<void> resolveConflict(
    String entityType,
    String recordId,
    ConflictResolution resolution,
  ) async {
    await _syncService.resolveConflict(entityType, recordId, resolution);
    await refreshState();
  }

  /// Sign out from the cloud provider
  ///
  /// For S3, WebDAV and Git the credentials are hand-entered, so disconnecting
  /// only deselects the provider; the stored configuration survives and the
  /// S3 settings page offers the explicit, destructive
  /// "Remove Configuration" instead.
  Future<void> signOut() async {
    final selected = _ref.read(selectedCloudProviderTypeProvider);
    if (selected != CloudProviderType.s3 &&
        selected != CloudProviderType.webdav &&
        selected != CloudProviderType.git) {
      await _syncService.signOut();
      // Account-first resolution means _syncService.signOut() cleared the
      // PER-ACCOUNT Dropbox blob (and revoked); also clear the legacy
      // source-of-truth key, otherwise the UI still reads it as connected
      // and the next credential mirror would resurrect it. Best-effort: a
      // keychain failure must not abort sign-out (selection/prefs/state
      // still need clearing); the mirror would delete the per-account key
      // on the next derivation regardless.
      if (selected == CloudProviderType.dropbox) {
        try {
          await DropboxAuthStore().clear();
        } catch (e, st) {
          _log.warning(
            'Could not clear legacy Dropbox key on sign-out',
            error: e,
            stackTrace: st,
          );
        }
      }
    } else {
      // Match SyncService.signOut()'s metadata clearing without the
      // provider sign-out, so the hand-entered credentials survive.
      await _syncRepository.setCloudProvider(null);
      await _syncRepository.setRemoteFileId(null);
    }
    _ref.read(selectedCloudProviderTypeProvider.notifier).state = null;
    // Clear the saved provider from SharedPreferences
    await _ref.read(syncInitializerProvider).saveProvider(null);
    // The WebDAV media form reads this; a sign-out must not leave it stale.
    _ref.invalidate(webdavConfigProvider);
    _ref.invalidate(gitConfigProvider);
    state = const SyncState();
  }

  /// Turns cloud sync off as part of a database reset.
  ///
  /// Without this, wiping the local database is immediately undone: the
  /// post-reset launch sync ([SubmersionApp]'s `_maybeSyncOnLaunch`) merges
  /// the entire cloud library back in, resurrecting the data the user just
  /// cleared. Disabling auto-sync closes that launch/resume path and signing
  /// out disconnects the provider so a manual sync cannot re-pull either.
  ///
  /// The cloud library itself is left intact -- reconnecting sync re-adopts
  /// it -- so this is a local-only reset, not a fleet-wide wipe.
  Future<void> disableForDatabaseReset() async {
    // Cancel any in-flight auto-sync debounce first. Its callback calls
    // performSync(auto: true) WITHOUT re-checking autoSyncEnabled, so a timer
    // scheduled by a write just before the reset would otherwise still fire and
    // race the DB wipe (or re-pull). Flipping autoSyncEnabled below only stops
    // NEW timers from being scheduled.
    _autoSyncTimer?.cancel();

    // Two independent guards against the post-reset re-pull: disabling
    // auto-sync closes the launch/resume sync, and signing out disconnects the
    // provider so a manual sync cannot pull either. Attempt BOTH even if one
    // throws -- either surviving still helps the reset stick -- then surface
    // the first failure so the caller can log it.
    Object? firstError;
    StackTrace? firstStack;
    Future<void> attempt(Future<void> Function() op) async {
      try {
        await op();
      } catch (e, st) {
        firstError ??= e;
        firstStack ??= st;
      }
    }

    await attempt(
      () => _ref.read(syncBehaviorProvider.notifier).setAutoSyncEnabled(false),
    );
    await attempt(signOut);

    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStack!);
    }
  }

  /// Reset sync state
  ///
  /// Also adopts a brand-new device identity. Reset is the user-facing
  /// recovery for sync gone wrong, and the worst such state -- two installs
  /// syncing as the same device after cross-device restores -- is only
  /// fixable with a fresh identity. Restore detection deliberately preserves
  /// the anchored identity, so a clone survives everything short of this.
  /// The retired identity's cloud file is removed best-effort: after the id
  /// changes it would otherwise be merged back as a stale "peer" forever.
  ///
  /// That removal is guarded, because the retired id's files are only
  /// redundant while another device still publishes the library. When it is
  /// the account's sole publisher -- an install that inherited an earlier
  /// install's id (#1541), or any single-device user whose local library is
  /// empty or damaged -- those files ARE the library, and deleting them would
  /// destroy it (#1551). They are kept instead: an orphaned peer log that the
  /// identity just minted can pull, which costs one redundant merge at worst.
  Future<void> resetSyncState() async {
    final oldDeviceId = await _syncRepository.getDeviceId();
    await _syncService.resetSyncState();
    final initializer = _ref.read(syncInitializerProvider);
    await initializer.adoptFreshIdentity();
    _ref.invalidate(conflictLocalDeviceProvider);
    // The question is about the RETIRED id, which is no longer this device's,
    // so it is passed explicitly rather than inferred from the current one.
    final provider = _ref.read(cloudStorageProviderProvider);
    if (provider != null &&
        await initializer.anotherDevicePublishesLibrary(
          oldDeviceId,
          provider,
        )) {
      await _syncService.deleteDeviceSyncFile(oldDeviceId);
    }
    // Reset is the manual escape hatch: drop any stuck replace intent and
    // un-pause an awaiting-adoption state.
    await _ref.read(libraryEpochStoreProvider).clearPendingReplace();
    await _ref.read(postRestoreSyncStoreProvider).clear();
    await _ref.read(establishedProviderStoreProvider).clear();
    state = state.copyWith(replaceAwaitingAdoption: false, replaceMarker: null);
    await refreshState();
  }

  /// Comprehensive local repair: the full [resetSyncState] (fresh identity,
  /// this device's cloud file removed unless it is the account's only library,
  /// pending-replace/awaiting-adoption cleared) PLUS the last-accepted epoch marker and leftover base temp files,
  /// ending with any error cleared. The guaranteed local escape from a wedged
  /// sync (issue #509); dive data is never touched.
  Future<void> repairSync() async {
    await resetSyncState();
    await _ref.read(libraryEpochStoreProvider).clear();
    await sweepLeftoverSyncTempFiles();
    state = state.copyWith(status: SyncStatus.idle, message: null);
    await refreshState();
  }

  /// Remove THIS device's sync files from the active backend (issue #509,
  /// cloud clear 3a). Safe: other devices keep syncing; frees this device's
  /// changeset log, base parts, and manifest.
  Future<SyncCleanupOutcome> removeThisDeviceCloudFiles({
    SyncCleanupProgress? onProgress,
  }) async {
    final deviceId = await _syncRepository.getDeviceId();
    final outcome = await _syncService.deleteDeviceSyncFile(
      deviceId,
      onProgress: onProgress,
    );
    await refreshState();
    return outcome;
  }

  /// Wipe ALL sync data on the active backend, including the epoch/moved
  /// markers (issue #509, cloud clear 3b). Every device re-establishes from
  /// scratch. Dive data is untouched.
  Future<SyncCleanupOutcome> wipeAllCloudSyncData({
    SyncCleanupProgress? onProgress,
  }) async {
    final outcome = await _syncService.wipeAllSyncDataOnActiveProvider(
      onProgress: onProgress,
    );
    await refreshState();
    return outcome;
  }

  /// Escape a stuck library replacement whose uploader went offline (issue
  /// #509): rebuild this backend from THIS device's library, then publish it so
  /// peers adopt from us. Un-pauses the awaiting-adoption state.
  ///
  /// False when it did not run because a sync's flight was running; true once
  /// it ran, whether it succeeded or failed (a failure leaves
  /// [SyncStatus.error] with the reason).
  Future<bool> rebuildBackendFromThisDevice({
    SyncCleanupProgress? onProgress,

    /// Fires once the clear-out is done and the (much longer) full-library
    /// republish begins, so a caller showing progress can retitle rather than
    /// leave a completed file count on screen for minutes (issue #1032).
    void Function()? onPublishStarted,
  }) async {
    // Never beside a sync: the two would overlap on the backend, and the idle
    // written below would relabel the sync, so Home read "Synced" over it
    // (issue #5812). The flight, not just the status: it starts before the
    // status reads syncing and runs on after it settles. The Troubleshoot
    // page disables Rebuild while syncing and reads the false for the rest.
    if (_syncInFlight || state.status == SyncStatus.syncing) return false;
    // Hold the flight for the clear-out and for dropping the pending Replace
    // intent, so a sync asked for meanwhile (a debounced change, a press)
    // queues instead of publishing into a backend being cleared, or acting on
    // that intent and replacing the library again. From the release to the
    // publish below nothing is awaited, so no other sync can start first.
    // The flag covers this notifier only: the coordinator turn and every
    // tab's sync lock keep another browser tab's sync out too. The publish
    // takes them itself after the turn ends (Web Locks are not reentrant).
    _setInFlight(true);
    final SyncResult result;
    try {
      result = await SyncCoordinator.joinAcrossTabs(() async {
        final cleared = await _syncService.rebuildBackendFromThisDevice(
          onProgress: onProgress,
        );
        if (cleared.status == SyncResultStatus.success) {
          await _ref.read(libraryEpochStoreProvider).clearPendingReplace();
        }
        return cleared;
      });
    } finally {
      _setInFlight(false);
    }
    final queued = _queuedSyncAuto;
    _queuedSyncAuto = null;
    if (result.status != SyncResultStatus.success) {
      // Keep the error visible: refreshState (which recomputes status from the
      // repository) must NOT run here, or it would clear the reason.
      state = state.copyWith(status: SyncStatus.error, message: result.message);
      await _recordRefusal(result);
      // A sync asked for during the rebuild is not lost; it runs shortly,
      // after the caller has read this failure.
      if (queued != null && mounted) {
        _autoSyncTimer?.cancel();
        _autoSyncTimer = Timer(
          const Duration(seconds: 5),
          () => performSync(auto: queued),
        );
      }
      return true;
    }
    state = state.copyWith(
      replaceAwaitingAdoption: false,
      replaceMarker: null,
      status: SyncStatus.idle,
      message: null,
    );
    onPublishStarted?.call();
    // Also the sync any request made during the rebuild asked for.
    await performSync(); // publish our library as the epoch's base
    await refreshState();
    return true;
  }

  @override
  void dispose() {
    _held.dispose();
    _autoSyncTimer?.cancel();
    _pendingCountTimer?.cancel();
    _changeSubscription?.cancel();
    super.dispose();
  }
}

/// Sync state provider
final syncStateProvider = StateNotifierProvider<SyncNotifier, SyncState>((ref) {
  return SyncNotifier(ref.watch(syncRepositoryProvider), ref);
});

/// Last sync time provider (for display)
final lastSyncTimeProvider = Provider<DateTime?>((ref) {
  return ref.watch(syncStateProvider).lastSync;
});

/// Is sync enabled provider
final isSyncEnabledProvider = Provider<bool>((ref) {
  // Check if cloud sync is disabled due to custom folder mode
  if (ref.watch(isCloudSyncDisabledByCustomFolderProvider)) {
    return false;
  }
  return ref.watch(selectedCloudProviderTypeProvider) != null;
});

/// Whether cloud sync is disabled because custom folder mode is active
final isCloudSyncDisabledByCustomFolderProvider = Provider<bool>((ref) {
  final storageConfigState = ref.watch(storageConfigNotifierProvider);
  return storageConfigState.config.mode == StorageLocationMode.customFolder;
});

/// Pending changes count provider
final pendingChangesCountProvider = Provider<int>((ref) {
  return ref.watch(syncStateProvider).pendingChanges;
});

/// Conflicts count provider
final conflictsCountProvider = Provider<int>((ref) {
  return ref.watch(syncStateProvider).conflicts;
});

/// Is syncing provider
final isSyncingProvider = Provider<bool>((ref) {
  return ref.watch(syncStateProvider).status == SyncStatus.syncing;
});

/// Sync progress provider
final syncProgressProvider = Provider<double?>((ref) {
  return ref.watch(syncStateProvider).progress;
});

/// Sync message provider
final syncMessageProvider = Provider<String?>((ref) {
  return ref.watch(syncStateProvider).message;
});

/// The unresolved sync conflicts, read fresh each time the Resolve Conflicts
/// dialog opens. Nothing invalidates this after a sync or a resolution, so a
/// cached list outlived the conflicts it showed: a reopened dialog offered
/// conflicts already resolved and hid ones raised since (#2943).
final conflictsProvider = FutureProvider.autoDispose<List<SyncConflict>>((
  ref,
) async {
  final syncService = ref.watch(syncServiceProvider);
  return syncService.getConflicts();
});

/// Sync initializer provider
final syncInitializerProvider = Provider<SyncInitializer>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  // Through the container, as in syncServiceProvider: a sync in flight keeps
  // the initializer it started with after this provider rebuilds (issue
  // #5971).
  final container = ref.container;
  return SyncInitializer(
    syncRepository: ref.watch(syncRepositoryProvider),
    prefs: prefs,
    localizations: () => l10nForLocaleTag(container.read(localeProvider)),
    peerNames: ref.watch(peerDeviceNameStoreProvider),
  );
});

/// Sync check on launch provider
/// Returns the result of checking sync status on app launch
final syncLaunchCheckProvider = FutureProvider<SyncCheckResult>((ref) async {
  final initializer = ref.watch(syncInitializerProvider);
  final provider = ref.watch(cloudStorageProviderProvider);
  return initializer.checkSyncOnLaunch(provider);
});

/// Reconcile the sync device identity on app launch.
///
/// Detects a database restore -- the on-disk database no longer matches the
/// anchors mirrored outside it: a rotated instance token (the primary signal,
/// which catches a same-device backup) or the device id -- and re-baselines
/// sync so a rewound baseline can't stall sync or resurrect deletes. Runs
/// unconditionally at startup, independent of whether a cloud provider is
/// configured. See [SyncInitializer.reconcileDeviceIdentity].
final reconcileDeviceIdentityProvider = FutureProvider<DeviceIdentityStatus>((
  ref,
) async {
  final initializer = ref.watch(syncInitializerProvider);
  return initializer.reconcileDeviceIdentity();
});

/// Restore last used provider on app launch
final restoreLastProviderProvider = FutureProvider<void>((ref) async {
  final initializer = ref.watch(syncInitializerProvider);
  final lastProvider = initializer.getLastProvider();
  if (lastProvider != null) {
    // Defer mutation to avoid changing provider state during initialization.
    await Future<void>.microtask(() {
      ref.read(selectedCloudProviderTypeProvider.notifier).state = lastProvider;
    });
  }
});

/// Direct access to the S3 provider singleton for the configuration UI
/// (load/save config, test connection).
final s3StorageProviderInstanceProvider = Provider<S3StorageProvider>(
  (ref) => s3ProviderInstance,
);

/// Direct access to the Dropbox provider singleton for the connect UI
/// (begin/complete authorization, account info).
final dropboxStorageProviderInstanceProvider = Provider<DropboxStorageProvider>(
  (ref) => dropboxProviderInstance,
);

/// The stored Dropbox connection, or null when Dropbox is not connected.
/// Invalidate after connecting or disconnecting.
final dropboxAuthDataProvider = FutureProvider<DropboxAuthData?>((ref) async {
  return ref.watch(dropboxStorageProviderInstanceProvider).loadAuth();
});

/// Whether this build carries a Dropbox app key; the settings tile hides
/// otherwise.
final dropboxConfiguredProvider = Provider<bool>(
  (ref) => dropboxAppKey.isNotEmpty,
);

/// The queue behind a sync in flight, for tests of what an auto sync hold
/// does with it (issue #5406). An extension, so the notifier's stand-ins in
/// tests need not implement it.
@visibleForTesting
extension SyncNotifierQueueForTesting on SyncNotifier {
  /// Queues a run behind the one in flight, as a request landing mid-sync
  /// does.
  void debugQueueSync({required bool auto}) => _queueSync(auto: auto);

  /// The run queued behind the one in flight, if any (see
  /// [SyncNotifier._queuedSyncAuto]).
  bool? get debugQueuedSyncAuto => _queuedSyncAuto;
}
