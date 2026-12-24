import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/platform/cross_tab_lock.dart';
import 'package:submersion/core/services/sync/established_provider_store.dart';
import 'package:submersion/core/services/sync/library_epoch.dart';
import 'package:submersion/core/services/sync/library_epoch_store.dart';
import 'package:submersion/core/services/sync/library_moved_store.dart';
import 'package:submersion/core/services/sync/post_restore_sync_store.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/core/services/sync/sync_initializer.dart'
    show lastCloudProviderFromPrefs;

/// Which Google Cloud project this browser's Google Drive sync records belong
/// to (issue #4167).
///
/// Google keeps each project's Drive folder apart, so signing in with a client
/// id of another project opens another library, while everything sync has on
/// record is filed under Google Drive alone. [settle] notices the move and
/// drops those records, as a switch to another account of one kind does: the
/// next sync asks before it joins a library it finds, and publishes this
/// browser's own in full.
class SyncedGoogleProject {
  SyncedGoogleProject({
    required SharedPreferences prefs,
    required SyncRepository repository,
    required this.currentProject,
    Future<bool> Function(String name, Future<void> Function() body)
        withLockIfAvailable =
        withCrossTabLockIfAvailable,
  }) : _prefs = prefs,
       _repository = repository,
       _withLockIfAvailable = withLockIfAvailable;

  static const _key = 'sync_google_project';

  /// The library epoch accepted in each project this browser has left.
  static const _epochsKey = 'sync_google_project_epochs';
  static final _provider = CloudProviderType.googledrive.name;

  final SharedPreferences _prefs;
  final SyncRepository _repository;
  final Future<bool> Function(String name, Future<void> Function() body)
  _withLockIfAvailable;

  /// The project Google signs in to on this page, or null where there is no
  /// such thing: an installed app, or no client id entered yet.
  final Future<String?> Function() currentProject;

  /// Drops Google Drive's sync records when they belong to another project
  /// than the page's, and says whether it did. The project is noted last, so
  /// a failure is retried.
  ///
  /// For a step that holds the lock every tab syncs under: a sync still
  /// running elsewhere would write the dropped records back. Any other step
  /// calls [settleBetweenSyncs] or [settleWaiting].
  Future<bool> settle() async {
    final current = await currentProject();
    if (current == null) return false;
    // Tabs share the records, but each keeps its own copy of the
    // preferences: another tab may have moved them to its project since.
    await _prefs.reload();
    final recorded = _prefs.getString(_key);
    if (recorded == current) return false;
    if (recorded != null) await _move(from: recorded, to: current);
    await _prefs.setString(_key, current);
    return recorded != null;
  }

  /// [settle] for a step outside a sync, and whether the records are this
  /// page's project's now. While any tab syncs it drops nothing: the next
  /// sync settles before it touches a library.
  Future<bool> settleBetweenSyncs() async {
    if (await _withLockIfAvailable(kSyncCrossTabLock, settle)) return true;
    final current = await currentProject();
    if (current == null) return true;
    await _prefs.reload();
    final recorded = _prefs.getString(_key);
    // Noting the first project drops nothing, so it needs no lock, and left
    // undone it would hide a move made before the next check.
    if (recorded == null) await _prefs.setString(_key, current);
    return recorded == null || recorded == current;
  }

  /// [settle] for a step that must not go by another project's records. It
  /// waits for a running sync, though only when there are such records. Not
  /// from inside a sync, whose lock it would wait for.
  Future<void> settleWaiting() async {
    if (await settleBetweenSyncs()) return;
    await SyncCoordinator.joinAcrossTabs(settle);
  }

  Future<void> _move({required String from, required String to}) async {
    await EstablishedProviderStore(_prefs).remove(_provider);
    await _repository.retireCursor(_provider);
    // It would delete through Google Drive, which is another library now.
    final moved = LibraryMovedStore(_prefs);
    if (moved.pendingCleanup == _provider) await moved.clearPendingCleanup();

    // The rest names no service. While sync uses another one, it is that
    // one's and has nothing to do with Google's project.
    final syncsWith = lastCloudProviderFromPrefs(_prefs);
    if (syncsWith != null && syncsWith.name != _provider) return;
    await _switchEpoch(from: from, to: to);
    // Chosen for the library left behind, and either would act on the one
    // found here without asking.
    await LibraryEpochStore(_prefs).clearPendingReplace();
    await PostRestoreSyncStore(_prefs).clear();
  }

  /// Puts the accepted library epoch of [from] away and takes up the one of
  /// [to], or none: an epoch carried into another library would be written
  /// there, and shut out its devices.
  Future<void> _switchEpoch({required String from, required String to}) async {
    final store = LibraryEpochStore(_prefs);
    final left = store.lastAcceptedMarker;
    final kept = _keptEpochs();
    final next = kept[to];
    // The database first: it is what can fail, and the retry then still finds
    // the old epoch in the preferences.
    await _repository.setLastAcceptedEpochId(next?.epochId);
    await store.setLastAccepted(next);
    await _prefs.setString(
      _epochsKey,
      jsonEncode({
        for (final MapEntry(:key, :value) in kept.entries)
          if (key != from && key != to) key: value.toJson(),
        if (left != null) from: left.toJson(),
      }),
    );
  }

  Map<String, LibraryEpochMarker> _keptEpochs() {
    final raw = _prefs.getString(_epochsKey);
    if (raw == null) return const {};
    try {
      return {
        for (final MapEntry(:key, :value)
            in (jsonDecode(raw) as Map<String, dynamic>).entries)
          key: LibraryEpochMarker.fromJson(value as Map<String, dynamic>),
      };
    } catch (_) {
      return const {};
    }
  }
}
