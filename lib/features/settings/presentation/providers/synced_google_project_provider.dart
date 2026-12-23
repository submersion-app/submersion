import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/google_web_client_id_provider.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_web_client_id_store.dart';
import 'package:submersion/core/services/sync/synced_google_project.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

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
