import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/google_web_client_id_provider.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_web_client_id_store.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/synced_google_project.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

final _log = LoggerService.forClass(SyncedGoogleProject);

/// Keeps a browser's Google Drive sync records to one Google Cloud project
/// (issue #4167).
final syncedGoogleProjectProvider = Provider<SyncedGoogleProject>(
  (ref) => SyncedGoogleProject(
    prefs: ref.watch(sharedPreferencesProvider),
    repository: SyncRepository(),
    currentProject: () async {
      if (!ref.read(deviceCapabilitiesProvider).isBrowser) return null;
      // What Google started with on this page counts: a changed id only
      // takes over with a reload.
      final id =
          ref.read(googlePageClientIdProvider)() ??
          ref.read(googleBuiltInWebClientIdProvider) ??
          await ref.read(googleWebClientIdStoreProvider).read();
      return id == null ? null : GoogleWebClientIdStore.projectOf(id);
    },
  ),
);

/// Runs before a Replace is recorded (issue #4167). A Replace that waits is
/// dropped when the Google project of the sync records changes, so one asked
/// for on this page has to come after that check, not before it.
///
/// Never throws: a check that fails is made again by the sync, which then
/// asks instead of replacing.
final settleBeforeReplaceProvider = Provider<Future<void> Function()>((ref) {
  final project = ref.watch(syncedGoogleProjectProvider);
  return () async {
    if (DemoModeGate.instance.isActive) return;
    try {
      await project.settleWaiting();
    } catch (e, st) {
      _log.warning(
        'Could not check the Google project before a library replace',
        error: e,
        stackTrace: st,
      );
    }
  };
});
