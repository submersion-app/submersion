import 'dart:async';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media_store/data/library_copy_removal.dart';
import 'package:submersion/features/media_store/data/library_full_copies_repository.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/presentation/providers/library_thumbnails_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

/// Starts and stops removing the full copies of items that keep only a
/// thumbnail (issue #5815).
final libraryCopyRemovalProvider = Provider<LibraryCopyRemoval>(
  (ref) => LibraryCopyRemoval(
    copies: ref.watch(libraryFullCopiesRepositoryProvider),
    queue: ref.watch(mediaTransferQueueRepositoryProvider),
    rule: ref.watch(libraryThumbnailsPolicyProvider).rule,
    consent: ref.watch(removalConsentProvider),
    switchedAt: ref.watch(libraryThumbnailsPolicyProvider).ownChangedAt,
    storeId: () => ref.read(mediaAttachedStoreIdProvider.future),
    announcedStoreId: () async =>
        (await ref.read(mediaStoresRepositoryProvider).getActive())?.id,
    drain: () async {
      final runtime = await ref.read(mediaStoreRuntimeProvider.future);
      unawaited(runtime?.worker?.drain());
    },
  ),
);

final _removalTallyProvider = StreamProvider.autoDispose<RemovalTally>(
  (ref) => ref.watch(mediaTransferQueueRepositoryProvider).watchRemovals(),
);

final _fullCopyListProvider = FutureProvider.autoDispose<List<LibraryFullCopy>>(
  (ref) async {
    ref
      ..invalidateSelfWhen(
        ref.watch(mediaRepositoryProvider).watchMediaChanges(),
      )
      ..invalidateSelfWhen(
        ref.watch(mediaStoresRepositoryProvider).watchStoresChanges(),
      )
      // The switch and the attached store decide the list; reading it asks
      // for both afresh.
      ..watch(libraryThumbnailRuleProvider)
      ..watch(mediaAttachedStoreIdProvider);
    return ref.watch(libraryCopyRemovalProvider).find();
  },
  retry: (_, _) => null,
);

/// How many full copies are left to remove and how that is going, or null
/// until both are known. Follows media, the switch and the queue.
final libraryFullCopiesProvider = Provider.autoDispose<FullCopiesLeft?>((ref) {
  final copies = ref.watch(_fullCopyListProvider).value;
  final tally = ref.watch(_removalTallyProvider).value;
  if (copies == null || tally == null) return null;
  return FullCopiesLeft.of(copies, tally);
});
