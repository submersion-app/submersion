import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/storage/storage_category.dart';
import 'package:submersion/features/settings/presentation/providers/media_cache_usage_providers.dart';
import 'package:submersion/features/settings/presentation/providers/storage_usage_providers.dart';

/// The thumbnail row as the Storage usage page lists it, measured by
/// [measure].
List<StorageCategory> _thumbs(Future<int?> Function() measure) => [
  StorageCategory(
    id: StorageCategoryId.mediaCacheThumbs,
    group: StorageGroup.mediaCache,
    measure: measure,
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('thumbnailCacheUsageProvider (issue #6008)', () {
    test('measures the row Storage usage shows as Thumbnails', () async {
      final container = ProviderContainer(
        overrides: [
          storageCategoriesProvider.overrideWithValue(_thumbs(() async => 42)),
        ],
      );
      addTearDown(container.dispose);

      expect(await container.read(thumbnailCacheUsageProvider.future), 42);
    });

    test('is null when the pool cannot be measured', () async {
      final container = ProviderContainer(
        overrides: [
          storageCategoriesProvider.overrideWithValue(
            _thumbs(() async => throw StateError('no cache database')),
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(await container.read(thumbnailCacheUsageProvider.future), isNull);
    });

    test('shares the figure Storage usage keeps, until it is measured '
        'again', () async {
      var measured = 0;
      final container = ProviderContainer(
        overrides: [
          storageCategoriesProvider.overrideWithValue(
            _thumbs(() async => ++measured),
          ),
        ],
      );
      addTearDown(container.dispose);
      final thumbs = storageCategorySizeProvider(
        StorageCategoryId.mediaCacheThumbs,
      );

      expect(await container.read(thumbs.future), 1);
      expect(await container.read(thumbnailCacheUsageProvider.future), 1);

      container.invalidate(thumbs);
      expect(await container.read(thumbnailCacheUsageProvider.future), 2);
      expect(await container.read(thumbs.future), 2);
    });
  });

  test('imageCacheUsageProvider reads the image cache in memory', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      container.read(imageCacheUsageProvider),
      PaintingBinding.instance.imageCache.currentSizeBytes,
    );
  });
}
