import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/media_store/media_store_attach_state.dart';
import 'package:submersion/core/services/storage/gc/storage_gc_store.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// A check that holds until a sync or a restore starts, or the store is
/// detached or repointed: any of them can make what this device knows of its
/// media wrong for the store it is deleting from. False from the start while
/// a sync is running.
///
/// The attachment is read the same synchronous way it is written, so a change
/// shows at the next delete.
bool Function() mediaDeleteGuard(SharedPreferences prefs) {
  final quiet = SyncCoordinator.quietGuard();
  final notRestored = StorageGcStore.restoreGuard(prefs);
  int generation() => prefs.getInt(MediaStoreAttachState.generationKey) ?? 0;
  String? storeId() => prefs.getString(MediaStoreAttachState.storeIdKey);
  final attachedGeneration = generation();
  final attachedStoreId = storeId();
  return () =>
      quiet() &&
      notRestored() &&
      generation() == attachedGeneration &&
      storeId() == attachedStoreId;
}

/// What a removal of full copies from store [storeId] asks before every
/// delete (issue #5815): [mediaDeleteGuard], and that this device has caught
/// up with its peers, is attached to that store, and still has the runtime
/// of [ref] in use.
///
/// Waits up to [syncWait] for a running sync first. A removal records what it
/// did, which starts a sync soon after: put off each time, a long run would
/// spend most of its time waiting.
Future<bool Function()> removalDeleteGuard(
  Ref ref,
  String storeId, {
  Duration syncWait = const Duration(seconds: 30),
}) async {
  // A replaced runtime lets the transfer in flight finish, and its database
  // may be on the way out.
  if (!ref.mounted) return () => false;
  final policy = ref.read(orphanDeletePolicyFactoryProvider);
  final prefs = ref.read(sharedPreferencesProvider);
  if (SyncCoordinator.busy) {
    await SyncCoordinator.whenQuiet().timeout(syncWait, onTimeout: () {});
  }
  final undisturbed = mediaDeleteGuard(prefs);
  return () =>
      ref.mounted &&
      undisturbed() &&
      prefs.getString(MediaStoreAttachState.storeIdKey) == storeId &&
      policy().deletesAllowed;
}
