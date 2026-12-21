import 'package:flutter/painting.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/storage/storage_category.dart';
import 'package:submersion/features/settings/presentation/providers/storage_usage_providers.dart';

/// Decoded image bytes held in memory right now (issue #6008).
///
/// A snapshot, read when the cache card is built and again on the next
/// visit (auto-dispose). The figure changes with every scroll through a
/// gallery, so a live readout would flicker without telling the diver
/// anything more.
final imageCacheUsageProvider = Provider.autoDispose<int>(
  (ref) => PaintingBinding.instance.imageCache.currentSizeBytes,
);

/// Bytes in the thumbnail disk pool (issue #6008), or null when they cannot
/// be measured, as where there is no cache database.
///
/// The same measurement the Storage usage page shows as its Thumbnails row,
/// so the two pages never disagree. Measured afresh per visit rather than
/// through `storageCategorySizeProvider`, which keeps its figure for the
/// session: this card changes the pool, by emptying or trimming it, and
/// must not show a size from before that.
final thumbnailCacheUsageProvider = FutureProvider.autoDispose<int?>((
  ref,
) async {
  try {
    final category = ref
        .read(storageCategoriesProvider)
        .firstWhere((c) => c.id == StorageCategoryId.mediaCacheThumbs);
    return await category.measure();
  } on Object {
    // A usage line is a hint; without a figure the card leaves it out.
    return null;
  }
});

/// Measures the thumbnail pool again, here and on the Storage usage page,
/// after this device emptied or trimmed it.
void refreshThumbnailCacheUsage(WidgetRef ref) {
  ref.invalidate(thumbnailCacheUsageProvider);
  ref.invalidate(
    storageCategorySizeProvider(StorageCategoryId.mediaCacheThumbs),
  );
}
