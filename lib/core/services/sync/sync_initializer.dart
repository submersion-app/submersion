import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/database_location_service.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/changeset_log/changeset_log_layout.dart';
import 'package:submersion/core/services/sync/library_epoch_store.dart';
import 'package:submersion/core/services/sync/peer_device_name_store.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_preferences.dart'
    show syncFreshIdentityPendingPrefsKey, syncLastProviderPrefsKey;
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The cloud provider the foreground app last selected, as recorded in
/// [prefs]. Free-standing (not a [SyncInitializer] method) so the headless
/// background isolate -- which has no `SyncRepository` to build an
/// initializer with -- reads the selection through the same parser.
CloudProviderType? lastCloudProviderFromPrefs(SharedPreferences prefs) {
  final providerString = prefs.getString(syncLastProviderPrefsKey);
  if (providerString == null) return null;

  for (final type in CloudProviderType.values) {
    if (type.name == providerString) return type;
  }
  return null;
}

/// Handles sync initialization and checks on app launch
class SyncInitializer {
  static final _log = LoggerService.forClass(SyncInitializer);

  final _uuid = const Uuid();

  // Single definition lives in sync_preferences.dart so the pre-provider
  // escape-hatch path clears the same key.
  static const _lastProviderKey = syncLastProviderPrefsKey;

  /// Mirrors the in-DB sync device id outside the database (which a restore
  /// would otherwise rewind silently). A mismatch on launch is one signal that
  /// the database was replaced by a restore. See [reconcileDeviceIdentity].
  static const _deviceIdSentinelKey = 'sync_device_id_sentinel';

  /// The provider the stored peer names were learned on. Kept apart from the
  /// selection, which turning sync off removes, so off and back on to the
  /// same backend keeps the names that media provenance labels read.
  static const _peerNamesProviderKey = 'sync_peer_names_provider';

  /// Mirrors the database instance token outside the database. The token is
  /// rotated each launch, so a restored backup carries a stale token that no
  /// longer matches this copy -- the primary restore signal, and the one that
  /// catches a same-device backup (whose device id is unchanged). See
  /// [reconcileDeviceIdentity].
  static const _dbInstanceTokenKey = 'sync_db_instance_token';

  /// Recent nonces this install has stamped into its uploads, keyed per
  /// provider (each provider holds its own copy of our per-device file, so
  /// each needs its own ring -- a single flat ring would let heavy syncing
  /// on one provider evict the nonce last written to another). A small ring
  /// (not just the latest) so an eventually-consistent provider showing a
  /// slightly stale copy of our own file does not read as foreign.
  static const _uploadNoncesKeyPrefix = 'sync_upload_nonces_';
  static const _maxRecordedNonces = 8;

  String _uploadNoncesKey(String providerId) =>
      '$_uploadNoncesKeyPrefix$providerId';

  final SyncRepository _syncRepository;
  final SharedPreferences _prefs;

  /// Peer names learned on the current backend, forgotten when the backend
  /// changes. Optional so the headless isolate and unit tests need none.
  final PeerDeviceNameStore? _peerNames;

  /// The ring update in flight, so updates run one after another. Each reads
  /// the ring fresh before it rewrites it; overlapping, a later reload could
  /// put back a ring fetched before the earlier write and drop its nonce.
  Future<void> _ringUpdate = Future<void>.value();

  /// Resolves localizations for the [SyncCheckResult] messages. Injected by
  /// `syncInitializerProvider`; defaults to English so an un-wired caller (a
  /// unit test, the headless isolate) stays deterministic.
  final AppLocalizations Function() _localizations;

  static AppLocalizations _englishLocalizations() => l10nForLocaleTag('en');

  AppLocalizations get _l10n => _localizations();

  SyncInitializer({
    required SyncRepository syncRepository,
    required SharedPreferences prefs,
    AppLocalizations Function()? localizations,
    PeerDeviceNameStore? peerNames,
    Future<bool> Function()? isDefaultLibraryOpen,
  }) : _syncRepository = syncRepository,
       _prefs = prefs,
       _isDefaultLibraryOpen =
           isDefaultLibraryOpen ?? (() => _defaultLibraryIsOpen(prefs)),
       _peerNames = peerNames,
       _localizations = localizations ?? _englishLocalizations;

  /// Whether the open library is the one at the default path, where a copy
  /// of another install's library is put.
  final Future<bool> Function() _isDefaultLibraryOpen;

  static Future<bool> _defaultLibraryIsOpen(SharedPreferences prefs) async {
    final open = DatabaseService.instance.currentPath;
    if (open == null) return false;
    final location = DatabaseLocationService(prefs);
    return p.equals(open, await location.getDefaultDatabasePath());
  }

  /// Get the last used cloud provider type
  CloudProviderType? getLastProvider() => lastCloudProviderFromPrefs(_prefs);

  /// Save the selected cloud provider. A different provider is a different
  /// set of devices, so the peer names learned on the old one are dropped;
  /// the next pull records the new ones.
  Future<void> saveProvider(CloudProviderType? provider) async {
    final names = _peerNames;
    if (provider != null && names != null) {
      final learnedOn =
          _prefs.getString(_peerNamesProviderKey) ?? getLastProvider()?.name;
      if (learnedOn != null && learnedOn != provider.name) {
        await names.clear();
      }
      await _prefs.setString(_peerNamesProviderKey, provider.name);
    }
    if (provider == null) {
      await _prefs.remove(_lastProviderKey);
    } else {
      await _prefs.setString(_lastProviderKey, provider.name);
    }
  }

  /// Reconcile this installation's sync identity against the anchors mirrored
  /// outside the database, detecting (and recovering from) a database restore.
  ///
  /// All sync bookkeeping (device id, HLC clock, last-sync timestamp, cursors,
  /// deletion log) lives inside the database, so a whole-DB restore rewinds it
  /// to the backup's snapshot -- which stalls sync and lets a peer's still-live
  /// copy keep resurrecting deletes. Two values mirrored in SharedPreferences
  /// survive the restore and reveal it:
  ///
  /// - the **instance token** (rotated each launch) -- the primary signal. A
  ///   restored backup carries a stale token that no longer matches the mirror,
  ///   so this catches even a same-device backup whose device id is unchanged.
  /// - the **device id** -- a secondary signal; a restored foreign backup also
  ///   changes the in-DB device id. It additionally names the identity to
  ///   preserve through the re-baseline.
  ///
  /// Outcomes:
  /// - The library was copied from another install
  ///   ([syncFreshIdentityPendingPrefsKey]): reset sync and mint an identity,
  ///   so the two never upload as one device ([DeviceIdentityStatus.copied]).
  ///   Another library open instead keeps its own, and the copy waits.
  /// - No anchors yet: establish them ([DeviceIdentityStatus.seeded]). A restore
  ///   predating the anchors cannot be detected and needs a one-time manual
  ///   Reset Sync State to recover.
  /// - On-disk DB is the one we last wrote: rotate the token and continue
  ///   ([DeviceIdentityStatus.unchanged]).
  /// - On-disk DB is not the one we last wrote: a restore swapped it.
  ///   Re-baseline sync, preserving the live device identity
  ///   ([DeviceIdentityStatus.rebaselined]).
  ///
  /// Never throws: a reconcile failure must not block app launch.
  Future<DeviceIdentityStatus> reconcileDeviceIdentity() async {
    // The open database is the sample logbook, not the one the anchors
    // describe; comparing them would read as a restore (issue #3708).
    if (DemoModeGate.instance.isActive) return DeviceIdentityStatus.demoMode;
    try {
      if ((_prefs.getBool(syncFreshIdentityPendingPrefsKey) ?? false) &&
          await _isDefaultLibraryOpen()) {
        // As the user-facing Reset Sync State does: tombstones are data
        // history and stay, the other install's transport position goes.
        await _syncRepository.resetSyncState(clearDeletionLog: false);
        await adoptFreshIdentity();
        // Last, so a failure above tries again on the next launch.
        await _prefs.remove(syncFreshIdentityPendingPrefsKey);
        return DeviceIdentityStatus.copied;
      }

      final deviceId = await _syncRepository.getDeviceId();
      final dbToken = await _syncRepository.getInstanceToken();
      final mirroredToken = _prefs.getString(_dbInstanceTokenKey);
      final sentinelDeviceId = _prefs.getString(_deviceIdSentinelKey);

      // First run (or first launch after this detection shipped): nothing to
      // compare against. Establish the anchors. A restore that predates them
      // cannot be detected and needs a manual Reset Sync State.
      if (mirroredToken == null || sentinelDeviceId == null) {
        await _establishAnchors(deviceId);
        _log.info('Seeded sync restore-detection anchors');
        return DeviceIdentityStatus.seeded;
      }

      // The on-disk DB must be the one we last wrote. The instance token is the
      // primary signal (it catches a same-device backup, whose device id is
      // unchanged); a device-id change is a secondary signal kept as a belt.
      final restoreDetected =
          dbToken == null ||
          dbToken != mirroredToken ||
          sentinelDeviceId != deviceId;

      if (restoreDetected) {
        // A database with no sync history has no baseline to rewind and no
        // stale tombstones to clear, so there is nothing for a rebaseline to
        // repair: this is a fresh install, not a restore. Preserving the
        // anchored id here would be actively harmful: this install would then
        // own every file the previous install published, so its own cloud
        // library would list as "ours" rather than a peer's and the account
        // would read as empty. Keep the identity we minted and re-point the
        // anchors at it instead.
        if (!await _syncRepository.hasSyncHistory()) {
          _log.info(
            'Anchors name a previous install but this database has never '
            'synced; keeping the freshly minted identity',
          );
          await _establishAnchors(deviceId);
          return DeviceIdentityStatus.freshInstall;
        }
        _log.warning(
          'On-disk database is not the one we last wrote (restore/overwrite '
          'detected); re-baselining sync and restoring the live identity',
        );
        await _syncRepository.rebaselineAfterRestore(
          preserveDeviceId: sentinelDeviceId,
          preserveEpochId: LibraryEpochStore(_prefs).lastAcceptedEpochId,
        );
        // Re-establish anchors on the restored DB, mirroring the preserved id.
        await _establishAnchors(sentinelDeviceId);
        return DeviceIdentityStatus.rebaselined;
      }

      // Normal launch: rotate the token so a backup taken of this state becomes
      // distinguishable from the live DB on a future restore.
      await _establishAnchors(deviceId);
      return DeviceIdentityStatus.unchanged;
    } catch (e, stackTrace) {
      _log.error(
        'Device-identity reconcile failed; continuing launch',
        error: e,
        stackTrace: stackTrace,
      );
      return DeviceIdentityStatus.error;
    }
  }

  /// Rotate the database instance token and mirror it -- plus [deviceId] --
  /// into SharedPreferences, so the next launch can tell whether the on-disk DB
  /// is still the one we last wrote.
  Future<void> _establishAnchors(String deviceId) async {
    final token = await _syncRepository.rotateInstanceToken();
    await _prefs.setString(_dbInstanceTokenKey, token);
    await _prefs.setString(_deviceIdSentinelKey, deviceId);
  }

  /// Mint a brand-new sync identity for this installation: a fresh device id
  /// persisted to the database and mirrored into the launch anchors, with a
  /// freshly rotated instance token.
  ///
  /// This is the recovery path for a cloned identity -- two installs syncing
  /// as the same device after cross-device backup/restore choreography. Each
  /// twin lists the shared per-device sync file as "its own", sees no peers,
  /// and silently overwrites the other's uploads. [reconcileDeviceIdentity]
  /// deliberately preserves the anchored identity (correct for same-device
  /// restores), so a clone survives every restore and reset; only minting a
  /// new id -- and anchoring it so the next launch does not revert it -- can
  /// split the twins. Returns the new device id.
  Future<String> adoptFreshIdentity() async {
    final newId = _uuid.v4();
    await _syncRepository.setDeviceId(newId);
    await _establishAnchors(newId);
    // Drop the in-memory clock so HLC stamps re-seed under the new node id.
    SyncClock.instance.reset();
    _log.info('Adopted a fresh sync identity');
    return newId;
  }

  /// The nonce ring as the platform holds it now. `SharedPreferences` serves
  /// reads from a cache loaded once per isolate, and a second app instance on
  /// the same phone (Android once started one for a share sent while the app
  /// ran, #4843) records its nonces in the same store. Read from the cache,
  /// this install's own other instance would look like a twin, and a rewrite
  /// would drop the nonces it recorded. A failed reload falls back to the
  /// cached ring rather than failing the sync.
  Future<List<String>> _recordedUploadNonces(String providerId) async {
    try {
      await _prefs.reload();
    } catch (error, stackTrace) {
      _log.warning(
        'Could not reload preferences; reading the cached nonce ring',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return _prefs.getStringList(_uploadNoncesKey(providerId)) ?? const [];
  }

  /// Record a nonce this install's own manifest on [providerId] carries, or is
  /// about to. A nonce already held moves up rather than taking a second slot,
  /// so a resumed publish retrying its manifest costs the ring nothing.
  ///
  /// Updates through this initializer are serialized. Two isolates writing in
  /// the same instant could still lose a nonce, and the next twin check would
  /// then misread that upload; since #4843 only one engine runs sync, and
  /// the background isolate records no nonces.
  Future<void> recordUploadNonce(String nonce, String providerId) {
    final update = _ringUpdate.then(
      (_) => _writeUploadNonce(nonce, providerId),
    );
    // A failed update must not block the ones queued behind it; the caller
    // still sees its own failure through [update].
    _ringUpdate = update.then<void>((_) {}, onError: (Object _) {});
    return update;
  }

  Future<void> _writeUploadNonce(String nonce, String providerId) async {
    final nonces = [
      nonce,
      ...(await _recordedUploadNonces(providerId)).where((n) => n != nonce),
    ];
    await _prefs.setStringList(
      _uploadNoncesKey(providerId),
      nonces.take(_maxRecordedNonces).toList(),
    );
  }

  /// Whether [nonce], read back from this install's OWN per-device cloud
  /// file on [providerId], was minted by someone else. True means another
  /// install is uploading under this device id (a twin). A null nonce is
  /// never foreign: it was written by a pre-nonce build of this same device,
  /// and flagging it would false-positive every upgrader's first sync.
  ///
  /// An empty ring is never foreign either: it means this install has no
  /// record of ever uploading here -- lost or reset SharedPreferences (a
  /// reinstall that kept the database, a DB-only restore, OS prefs cleanup)
  /// rather than evidence of a twin. Adopting on it would mint a fresh
  /// identity (and re-upload a full base) after every such loss (#733). A
  /// genuine whole-container clone carries the cloned, non-empty ring, so
  /// twin detection still fires for it: whichever twin uploads first puts a
  /// nonce in the manifest that the other's cloned ring does not contain.
  Future<bool> isForeignUploadNonce(String? nonce, String providerId) async {
    if (nonce == null) return false;
    final recorded = await _recordedUploadNonces(providerId);
    if (recorded.isEmpty) return false;
    return !recorded.contains(nonce);
  }

  /// Check sync status on app launch
  ///
  /// Returns a [SyncCheckResult] indicating if there are updates available
  /// or if sync should be triggered.
  Future<SyncCheckResult> checkSyncOnLaunch(
    CloudStorageProvider? provider,
  ) async {
    if (provider == null) {
      return SyncCheckResult(
        status: SyncCheckStatus.notConfigured,
        message: _l10n.settings_cloudSync_result_noProvider,
      );
    }

    try {
      // Check if available
      if (!await provider.isAvailable()) {
        return SyncCheckResult(
          status: SyncCheckStatus.unavailable,
          message: _l10n.settings_cloudSync_launchCheck_unavailable(
            provider.providerName,
          ),
        );
      }

      // Check if authenticated
      if (!await provider.isAuthenticated()) {
        return SyncCheckResult(
          status: SyncCheckStatus.notAuthenticated,
          message: _l10n.settings_cloudSync_launchCheck_notSignedIn(
            provider.providerName,
          ),
        );
      }

      // Get local last sync time, scoped to this provider: a cursor from a
      // backend we switched away from must not read as "synced here", or the
      // launch check would report up-to-date against a backend we have never
      // actually synced with.
      final localLastSync = await _syncRepository.getLastSyncTime(
        forProvider: provider.providerId,
      );

      // Per-device sync files: every device writes its own
      // submersion_sync_<deviceId>.json. Whether a launch sync is worthwhile is
      // decided from the newest *peer* file (all sync files except our own and
      // any iCloud "conflicted copy" duplicates), not a single canonical remote
      // file -- our own file's mtime tracks our own uploads and would never
      // reveal another device's changes.
      final peerFiles = await peerSyncFiles(provider);

      if (peerFiles.isEmpty) {
        // No other device has uploaded yet. Still surface unsynced local edits
        // so the first push is recommended.
        final pendingCount = await _syncRepository.getPendingCount();
        if (pendingCount > 0) {
          return SyncCheckResult(
            status: SyncCheckStatus.localChanges,
            message: _l10n.settings_cloudSync_launchCheck_localChanges(
              pendingCount,
            ),
            localLastSync: localLastSync,
            pendingChanges: pendingCount,
          );
        }
        return SyncCheckResult(
          status: SyncCheckStatus.noRemoteData,
          message: _l10n.settings_cloudSync_launchCheck_noRemoteData,
        );
      }

      final remoteModified = _newestModified(peerFiles);

      // Compare timestamps
      if (localLastSync == null) {
        return SyncCheckResult(
          status: SyncCheckStatus.updatesAvailable,
          message: _l10n.settings_cloudSync_launchCheck_cloudDataAvailable,
          remoteModified: remoteModified,
        );
      }

      if (remoteModified.isAfter(localLastSync)) {
        return SyncCheckResult(
          status: SyncCheckStatus.updatesAvailable,
          message: _l10n.settings_cloudSync_launchCheck_updatesAvailable,
          localLastSync: localLastSync,
          remoteModified: remoteModified,
        );
      }

      // Check for pending local changes
      final pendingCount = await _syncRepository.getPendingCount();
      if (pendingCount > 0) {
        return SyncCheckResult(
          status: SyncCheckStatus.localChanges,
          message: _l10n.settings_cloudSync_launchCheck_localChanges(
            pendingCount,
          ),
          localLastSync: localLastSync,
          pendingChanges: pendingCount,
        );
      }

      return SyncCheckResult(
        status: SyncCheckStatus.upToDate,
        message: _l10n.settings_cloudSync_launchCheck_upToDate,
        localLastSync: localLastSync,
      );
    } catch (e, stackTrace) {
      _log.error('Sync check failed', error: e, stackTrace: stackTrace);
      return SyncCheckResult(
        status: SyncCheckStatus.error,
        message: _l10n.settings_cloudSync_launchCheck_failed('$e'),
      );
    }
  }

  /// Lists every *other* device's changeset-log manifest -- one per peer
  /// device, our own excluded. A manifest's modifiedTime tracks that peer's
  /// last publish, which is the freshness signal both the launch check and the
  /// first-contact guard need. iCloud "conflicted copy" duplicates are
  /// naturally excluded: they do not end in the canonical `.manifest.json`.
  Future<List<CloudFileInfo>> peerSyncFiles(
    CloudStorageProvider provider,
  ) async {
    final files = await peerLogFiles(provider);
    return files.where((f) => ChangesetLogLayout.isManifest(f.name)).toList();
  }

  /// Every changeset-log artifact belonging to a peer device -- manifests,
  /// changesets and base parts alike -- our own excluded. [peerSyncFiles]
  /// narrows this to manifests; callers that must tell "this account is empty"
  /// apart from "a publish was interrupted here" need the wider view, because
  /// the manifest is written LAST and a base publish is not resumable.
  Future<List<CloudFileInfo>> peerLogFiles(
    CloudStorageProvider provider,
  ) async {
    final deviceId = await _syncRepository.getDeviceId();
    return (await _changesetLogFiles(
      provider,
    )).where((f) => ChangesetLogLayout.deviceIdOf(f.name) != deviceId).toList();
  }

  /// Every changeset-log artifact on the account, this device's own included.
  /// One listing, so callers that need both halves of the split can take the
  /// snapshot once instead of paying a second network round trip.
  Future<List<CloudFileInfo>> _changesetLogFiles(
    CloudStorageProvider provider,
  ) async {
    final files = await provider.listFiles(
      namePattern: ChangesetLogLayout.prefix,
    );
    return files.where((f) => ChangesetLogLayout.isOurs(f.name)).toList();
  }

  /// What a peer listing says about this account, in one round trip.
  Future<PeerLibraryState> peerLibraryState(
    CloudStorageProvider provider,
  ) async => classifyPeerFiles(await peerLogFiles(provider));

  /// Whether some device OTHER than [deviceId] publishes a pullable library on
  /// [provider]. The licence for deleting [deviceId]'s cloud files when this
  /// install retires that identity (Reset Sync State, and the Repair Sync that
  /// wraps it): those files are only redundant while a second copy exists.
  ///
  /// Without this check the retirement cleanup is destructive exactly where
  /// the user is most likely to reach for it. An install that inherited an
  /// earlier install's device id owns the whole cloud library under that id
  /// (issue #1541, routine on macOS where replacing the .app leaves the
  /// device-id anchor in ~/Library/Preferences), and the screen it lands on --
  /// "No library found" -- is the one that points at Repair Sync. The same
  /// exposure covers any single-device user whose local library is empty or
  /// damaged. Leaving the files behind instead costs one stale peer log, which
  /// the freshly minted identity simply pulls; deleting them costs the library
  /// (issue #1551).
  ///
  /// Only a manifest counts, and only one filed under a device id that parses.
  /// A half-finished publish (base parts, no manifest) is not a library anyone
  /// can pull, and a retirement marker is a tombstone, so [classifyPeerFiles]
  /// rules both out. A listing we could not read is not evidence of a second
  /// copy either, so a failure answers false -- as does one that stalls past
  /// [timeout], which also keeps reset from hanging behind its non-dismissible
  /// progress dialog.
  Future<bool> anotherDevicePublishesLibrary(
    String deviceId,
    CloudStorageProvider provider, {
    @visibleForTesting Duration timeout = const Duration(seconds: 8),
  }) async {
    try {
      final files = await _changesetLogFiles(provider).timeout(timeout);
      final others = files.where((f) {
        final id = ChangesetLogLayout.deviceIdOf(f.name);
        // A name that parses to no device id was published by no device.
        // isManifest matches on prefix and suffix alone, so "ssv1..manifest
        // .json" would otherwise pass as a peer's library and license the
        // delete. Elsewhere an unparseable name is merely pulled and ignored;
        // here it would cost the library, so it is dropped.
        return id != null && id != deviceId;
      }).toList();
      return classifyPeerFiles(others) == PeerLibraryState.pullable;
    } catch (e) {
      _log.warning(
        'Could not list the account while retiring $deviceId; keeping its '
        'cloud files: $e',
      );
      return false;
    }
  }

  /// What the account holds, from the point of view of an install that has no
  /// library of its own yet, i.e. the setup wizard's Connect step.
  ///
  /// Differs from [peerLibraryState] in one case: the listing is empty of
  /// PEER files but the account does hold a changeset log under OUR OWN device
  /// id. That happens whenever an install inherits an earlier install's
  /// identity, which is routine on macOS, where replacing the .app leaves
  /// ~/Library/Preferences, and with it the device-id anchor, in place. Every
  /// file the earlier install published then reads as "ours", the account
  /// lists as empty, and the wizard offers Start Fresh over a live library.
  ///
  /// The files can only be pulled as a peer's, so the fix is to stop claiming
  /// the retired identity: mint a fresh one and re-classify. Guarded on
  /// [localLibraryIsEmpty] because a device that still holds the library it
  /// published must keep the identity that published it, or it orphans its own
  /// log. Nothing is deleted either way.
  Future<PeerLibraryState> firstContactLibraryState(
    CloudStorageProvider provider, {
    required bool localLibraryIsEmpty,
  }) async {
    // One listing serves every branch below, including the re-classification
    // after an identity swap: the Connect step waits on this, and listFiles is
    // a network round trip on every real provider.
    final files = await _changesetLogFiles(provider);
    final deviceId = await _syncRepository.getDeviceId();
    bool isOurOwn(CloudFileInfo f) =>
        ChangesetLogLayout.deviceIdOf(f.name) == deviceId;

    final state = classifyPeerFiles(files.where((f) => !isOurOwn(f)).toList());
    if (state != PeerLibraryState.none || !localLibraryIsEmpty) return state;

    final ours = files.where(isOurOwn).toList();
    if (classifyPeerFiles(ours) == PeerLibraryState.none) return state;

    _log.warning(
      'The account holds a library under this install\'s own device id while '
      'it has no library locally; adopting a fresh identity so those files '
      'can be pulled as a peer\'s',
    );
    await adoptFreshIdentity();
    // The id just minted is brand new, so no file in the snapshot can carry
    // it: every one of them belongs to a peer now, and re-classifying is
    // local work.
    return classifyPeerFiles(files);
  }

  /// Classifies a peer listing. Static and visible for testing for the same
  /// reason as SyncNotifier.skippedPeerLabels: it is pure, and the rule
  /// deserves tests that do not need a provider or a database.
  @visibleForTesting
  static PeerLibraryState classifyPeerFiles(List<CloudFileInfo> files) {
    if (files.isEmpty) return PeerLibraryState.none;
    // A retirement marker is a tombstone, not a library: a retired peer's
    // leftovers must not read as a library waiting to be pulled.
    final live = files.where(
      (f) => !ChangesetLogLayout.isRetiredMarker(f.name),
    );
    if (live.isEmpty) return PeerLibraryState.none;
    return live.any((f) => ChangesetLogLayout.isManifest(f.name))
        ? PeerLibraryState.pullable
        : PeerLibraryState.incomplete;
  }

  /// The most recent modifiedTime across [files], which must be non-empty.
  DateTime _newestModified(List<CloudFileInfo> files) {
    var newest = files.first.modifiedTime;
    for (final f in files.skip(1)) {
      if (f.modifiedTime.isAfter(newest)) newest = f.modifiedTime;
    }
    return newest;
  }
}

/// What a peer changeset-log listing says about a cloud account.
enum PeerLibraryState {
  /// No peer has written anything here. A genuinely fresh account.
  none,

  /// Peer artifacts exist but none of them is a manifest. The manifest commits
  /// a publish and is written last, so this is a publish that never finished
  /// -- interrupted, or still in flight on the other device. There is nothing
  /// to pull yet, but the account is NOT empty and saying so would be wrong.
  incomplete,

  /// At least one peer manifest: a library that can be pulled.
  pullable,
}

/// Outcome of [SyncInitializer.reconcileDeviceIdentity].
enum DeviceIdentityStatus {
  /// No anchors existed yet; the instance token and device id were recorded.
  /// First run, or first launch after this detection shipped. A restore
  /// predating the anchors cannot be detected and needs a manual Reset Sync
  /// State.
  seeded,

  /// The anchors still matched the on-disk database. Normal launch; the
  /// instance token was rotated for next time.
  unchanged,

  /// The on-disk database no longer matched the mirrored anchors -- a changed
  /// instance token (the primary signal, which catches a same-device backup),
  /// or a changed device id: a restore replaced the database. Sync was
  /// re-baselined and the live identity restored.
  rebaselined,

  /// The library is a copy of another install's. Sync was reset and a fresh
  /// identity adopted, so the copy syncs as a device of its own.
  copied,

  /// Demo mode is on, so the open database is the sample logbook and nothing
  /// was compared, seeded or rotated (issue #3708).
  demoMode,

  /// The anchors named a previous install, but the on-disk database has no
  /// sync history at all: a fresh install on a machine whose preferences
  /// outlived the old one (routine on macOS, where replacing the .app leaves
  /// ~/Library/Preferences untouched). This install keeps the identity it
  /// minted and the anchors are re-pointed at it, so the previous install's
  /// cloud files stay visible as a peer's.
  freshInstall,

  /// The reconcile could not run (e.g. the metadata lookup failed). Launch
  /// continues regardless.
  error,
}

/// Status of the sync check
enum SyncCheckStatus {
  /// No cloud provider configured
  notConfigured,

  /// Provider not available on this platform
  unavailable,

  /// User not authenticated with provider
  notAuthenticated,

  /// No remote sync data found (first sync needed)
  noRemoteData,

  /// Remote sync file was deleted
  remoteFileDeleted,

  /// Remote has newer data - sync recommended
  updatesAvailable,

  /// Local has unsynced changes
  localChanges,

  /// Everything is in sync
  upToDate,

  /// Error checking sync status
  error,
}

/// Result of a sync check operation
class SyncCheckResult {
  final SyncCheckStatus status;
  final String message;
  final DateTime? localLastSync;
  final DateTime? remoteModified;
  final int pendingChanges;

  const SyncCheckResult({
    required this.status,
    required this.message,
    this.localLastSync,
    this.remoteModified,
    this.pendingChanges = 0,
  });

  /// Whether sync should be recommended to the user
  bool get shouldRecommendSync =>
      status == SyncCheckStatus.updatesAvailable ||
      status == SyncCheckStatus.localChanges ||
      status == SyncCheckStatus.noRemoteData;

  /// Whether there's an issue that needs user attention
  bool get needsUserAttention =>
      status == SyncCheckStatus.notAuthenticated ||
      status == SyncCheckStatus.remoteFileDeleted ||
      status == SyncCheckStatus.error;

  @override
  String toString() => 'SyncCheckResult($status: $message)';
}
