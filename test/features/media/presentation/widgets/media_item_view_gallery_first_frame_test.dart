import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/data/repositories/local_asset_cache_repository.dart';
import 'package:submersion/features/media/data/resolvers/platform_gallery_resolver.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/gallery_disk_thumbnails.dart';
import 'package:submersion/features/media/data/services/gallery_thumbnail_cache.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_photo_picker_service.dart';
import '../../../../helpers/mock_providers.dart';
import '../support/media_widget_harness.dart';

/// A Photos library tile scrolled back into view showed its placeholder
/// again, because its thumbnail lived only as bytes in a small memory cache
/// and the first-frame shortcut of issue #3337 reads files (issue #5332).
/// Kept on disk, it is a file, and paints on its first frame.
void main() {
  late LocalCacheDatabase cacheDb;
  late Directory root;
  late FakePhotoPickerService gallery;
  late PlatformGalleryResolver resolver;

  setUp(() async {
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    root = await Directory.systemTemp.createTemp('gallery_first_frame');
    final store = MediaCacheStore(database: cacheDb, root: root);
    gallery = FakePhotoPickerService(
      assets: [
        FakeGalleryAsset(
          id: 'A-1',
          bytes: onePixelPng(),
          takenAt: DateTime(2026),
        ),
      ],
    );
    resolver = PlatformGalleryResolver(
      localDeviceId: () async => 'this-device',
      resolutionService: AssetResolutionService(
        cacheRepository: LocalAssetCacheRepository(database: cacheDb),
        photoPickerService: gallery,
      ),
      assetReader: gallery,
      thumbnailCache: GalleryThumbnailCache(),
      diskThumbnails: GalleryDiskThumbnails(store: () async => store),
    );
  });

  tearDown(() async {
    final cache = PaintingBinding.instance.imageCache;
    cache
      ..clear()
      ..clearLiveImages();
    await cacheDb.close();
    await root.delete(recursive: true);
  });

  final item = MediaItem(
    id: 'm1',
    mediaType: MediaType.photo,
    sourceType: MediaSourceType.platformGallery,
    platformAssetId: 'A-1',
    originDeviceId: 'this-device',
    takenAt: DateTime(2026),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Future<Widget> host(Widget child) async => ProviderScope(
    overrides: [
      ...await getBaseOverrides(),
      mediaSourceResolverRegistryProvider.overrideWithValue(
        MediaSourceResolverRegistry({
          MediaSourceType.platformGallery: resolver,
        }),
      ),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: Center(child: child)),
    ),
  );

  Widget tile(Key key) => SizedBox(
    key: key,
    width: 100,
    height: 100,
    child: MediaItemView(
      item: item,
      thumbnail: true,
      targetSize: const Size(200, 200),
    ),
  );

  bool paintsAnImage(WidgetTester tester) => tester
      .widgetList<RawImage>(find.byType(RawImage))
      .any((raw) => raw.image != null);

  /// Lets the database, file and decode work, which is real I/O, finish.
  Future<void> letImageLoad(WidgetTester tester) async {
    for (var i = 0; i < 80 && !paintsAnImage(tester); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
  }

  testWidgets('a Photos tile scrolled back into view paints on its first '
      'frame', (tester) async {
    await tester.pumpWidget(await host(tile(const ValueKey('a'))));
    await letImageLoad(tester);
    expect(paintsAnImage(tester), isTrue);

    // Scrolled away...
    await tester.pumpWidget(await host(const SizedBox.shrink()));
    expect(find.byType(MediaItemView), findsNothing);

    // ...and back: one frame, with the resolution still in flight.
    await tester.pumpWidget(await host(tile(const ValueKey('b'))));

    expect(paintsAnImage(tester), isTrue);
    await tester.runAsync(() => resolver.originChecks);
    await letImageLoad(tester);
    expect(paintsAnImage(tester), isTrue);
    // Asked of the library once, for the first draw.
    expect(gallery.thumbnailReads, 1);
  });
}
