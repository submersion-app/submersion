import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/platform/cross_tab_lock.dart';
import 'package:submersion/core/services/sync/established_provider_store.dart';
import 'package:submersion/core/services/sync/library_moved_store.dart';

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
  /// For a sync, which holds the lock every tab syncs under: a sync still
  /// running elsewhere would write the dropped records back. Any other step
  /// calls [settleBetweenSyncs].
  Future<bool> settle() async {
    final current = await currentProject();
    if (current == null) return false;
    // Tabs share the records, but each keeps its own copy of the
    // preferences: another tab may have moved them to its project since.
    await _prefs.reload();
    final recorded = _prefs.getString(_key);
    if (recorded == current) return false;
    if (recorded != null) {
      await EstablishedProviderStore(_prefs).remove(_provider);
      await _repository.retireCursor(_provider);
      // It would delete through Google Drive, which is another library now.
      final moved = LibraryMovedStore(_prefs);
      if (moved.pendingCleanup == _provider) await moved.clearPendingCleanup();
    }
    await _prefs.setString(_key, current);
    return recorded != null;
  }

  /// [settle] for a step outside a sync. While any tab syncs it does nothing,
  /// and the next sync settles before it touches a library.
  Future<void> settleBetweenSyncs() =>
      _withLockIfAvailable(kSyncCrossTabLock, settle);
}
