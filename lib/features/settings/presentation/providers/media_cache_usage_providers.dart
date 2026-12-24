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
/// The Storage usage page's own Thumbnails figure, shared rather than
/// measured again, so the two pages cannot show different sizes for the
/// same cache. The cache card asks for a fresh one on every visit and after
/// it changes the pool ([refreshThumbnailCacheUsage]), and so does the row
/// that opens Storage usage.
final thumbnailCacheUsageProvider = FutureProvider.autoDispose<int?>((
  ref,
) async {
  try {
    return await ref.watch(
      storageCategorySizeProvider(StorageCategoryId.mediaCacheThumbs).future,
    );
  } on Object {
    // A usage line is a hint; without a figure the card leaves it out.
    return null;
  }
});

/// True after an Empty cache that left files behind (issue #6008): a file
/// held open elsewhere survived, its index row is gone, and the "In use"
/// figure no longer counts it. Cleared by the next complete empty.
///
/// Kept for the session only. The next empty retries the delete, which is
/// where those files go.
final thumbnailFilesLeftOverNotifierProvider = StateProvider<bool>(
  (ref) => false,
);

/// Measures the thumbnail pool again, for the cache card and the Storage
/// usage page alike.
void refreshThumbnailCacheUsage(WidgetRef ref) {
  ref.invalidate(
    storageCategorySizeProvider(StorageCategoryId.mediaCacheThumbs),
  );
  ref.invalidate(thumbnailCacheUsageProvider);
}
