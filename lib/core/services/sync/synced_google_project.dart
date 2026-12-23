import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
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
  }) : _prefs = prefs,
       _repository = repository;

  static const _key = 'sync_google_project';
  static final _provider = CloudProviderType.googledrive.name;

  final SharedPreferences _prefs;
  final SyncRepository _repository;

  /// The project Google signs in to on this page, or null where there is no
  /// such thing: an installed app, or no client id entered yet.
  final Future<String?> Function() currentProject;

  /// Drops Google Drive's sync records when they belong to another project
  /// than the page's. The project is noted last, so a failure is retried.
  Future<void> settle() async {
    final current = await currentProject();
    if (current == null) return;
    final recorded = _prefs.getString(_key);
    if (recorded == current) return;
    if (recorded != null) {
      await EstablishedProviderStore(_prefs).remove(_provider);
      await _repository.retireCursor(_provider);
      // It would delete through Google Drive, which is another library now.
      final moved = LibraryMovedStore(_prefs);
      if (moved.pendingCleanup == _provider) await moved.clearPendingCleanup();
    }
    await _prefs.setString(_key, current);
  }
}
