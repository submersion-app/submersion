import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/panels/conditional_panels.dart';
import 'package:submersion/features/dashboard/presentation/providers/media_ribbon_providers.dart';
import 'package:submersion/features/media/data/repositories/media_aspect_cache_repository.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/learned_aspect.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media/presentation/providers/media_learned_aspect_provider.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_database.dart';

class _BytesResolver implements MediaSourceResolver {
  _BytesResolver(this.bytes);
  final Uint8List bytes;
  @override
  MediaSourceType get sourceType => MediaSourceType.platformGallery;
  @override
  bool canResolveOnThisDevice(MediaItem item) => true;
  @override
  Future<MediaSourceData> resolve(MediaItem item) async =>
      BytesData(bytes: bytes);
  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => resolve(item);
  @override
  Future<VerifyResult> verify(MediaItem item) async => VerifyResult.available;
}

/// The learned shapes in memory, so the test reaches no database.
class _MemoryAspectCache extends MediaAspectCacheRepository {
  final Map<String, LearnedAspect> stored = {};

  @override
  Future<Map<String, LearnedAspect>> loadAll() async => const {};

  @override
  Future<void> putAll(Map<String, LearnedAspect> entries) async =>
      stored.addAll(entries);
}

/// Issue #5258: Home lays recent media out at each item's stored size, which
/// is the container's and ignores an EXIF rotation. The decoded thumbnail is
/// the shape the photo is shown at, and Home learns it as the library does.
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  testWidgets('a photo whose thumbnail decodes to another shape is relaid '
      'out at that shape', (tester) async {
    // Stored as 3:2, drawn square: a photo stored sideways reads this way.
    final png = Uint8List.fromList(
      img.encodePng(img.Image(width: 90, height: 90)),
    );
    final photo = MediaItem(
      id: 'm1',
      diveId: 'd1',
      mediaType: MediaType.photo,
      sourceType: MediaSourceType.platformGallery,
      width: 3000,
      height: 2000,
      takenAt: DateTime(2026, 7, 1),
      createdAt: DateTime(2026, 7, 1),
      updatedAt: DateTime(2026, 7, 1),
    );
    final cache = _MemoryAspectCache();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(500, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Size tile() => tester.getSize(find.byType(MediaItemView));

    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            recentMediaProvider.overrideWith((ref) async => [photo]),
            mediaAspectCacheRepositoryProvider.overrideWithValue(cache),
            mediaSourceResolverRegistryProvider.overrideWithValue(
              MediaSourceResolverRegistry({
                MediaSourceType.platformGallery: _BytesResolver(png),
              }),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: 400, height: 180, child: PhotosPanel()),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
    });

    expect(tile().width / tile().height, moreOrLessEquals(1, epsilon: 0.02));
    expect(cache.stored['m1']?.ratio, moreOrLessEquals(1, epsilon: 0.01));
  });
}
