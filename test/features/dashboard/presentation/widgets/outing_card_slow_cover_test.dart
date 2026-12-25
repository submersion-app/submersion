import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/features/dashboard/domain/home_outings.dart';
import 'package:submersion/features/dashboard/presentation/panels/recent_outings_panel.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_outings_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/outing_card.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';

import '../panels/panel_harness.dart';

final _picture = BytesData(
  bytes: img.encodePng(img.Image(width: 4, height: 4)),
);

/// Photo `slow` is still downloading until [arrived]; any other is here.
class _SlowFirst implements MediaSourceResolver {
  bool arrived = false;

  @override
  MediaSourceType get sourceType => MediaSourceType.platformGallery;
  @override
  bool canResolveOnThisDevice(MediaItem item) => true;
  @override
  Future<MediaSourceData> resolve(MediaItem item) async =>
      item.id == 'slow' && !arrived
      ? const UnavailableData(kind: UnavailableKind.stillFetching)
      : _picture;
  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => resolve(item);
  @override
  Future<VerifyResult> verify(MediaItem item) async => VerifyResult.available;
}

MediaItem _photo(String id) => MediaItem(
  id: id,
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.platformGallery,
  takenAt: DateTime(2026, 5, 3),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

/// The card hides the placeholder of a photo still downloading and takes its
/// taps, so it has to ask again by itself.
void main() {
  late _SlowFirst resolver;
  setUp(() => resolver = _SlowFirst());

  // Real time as well as frames: images decode outside the fake clock.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  Future<void> pumpCard(WidgetTester tester) async {
    await pumpPanel(
      tester,
      const RecentOutingsPanel(),
      width: 390,
      height: 300,
      overrides: [
        homeRecentOutingsProvider.overrideWith(
          (ref) async => [
            HomeOuting(
              outing: Outing(
                tripId: 't',
                name: 'Bonaire',
                firstDay: DateTime(2026, 5, 3),
                lastDay: DateTime(2026, 5, 7),
                diveIds: const ['d'],
                maxDepth: 20,
                speciesCount: 0,
                depths: const [20],
              ),
              cover: _photo('slow'),
              nextCovers: [_photo('next')],
            ),
          ],
        ),
        mediaSourceResolverRegistryProvider.overrideWithValue(
          MediaSourceResolverRegistry({resolver.sourceType: resolver}),
        ),
      ],
    );
    await settle(tester);
  }

  String shownId(WidgetTester tester) =>
      tester.widget<MediaItemView>(find.byType(MediaItemView)).item.id;

  testWidgets('a slow cover is shown once it has arrived', (tester) async {
    await pumpCard(tester);
    expect(find.byType(OutingSkyline), findsOneWidget);

    resolver.arrived = true;
    await tester.pump(MediaItemView.slowFetchRetryDelay);
    await settle(tester);
    expect(shownId(tester), 'slow');
    expect(find.byType(OutingSkyline), findsNothing);
  });

  testWidgets('a cover that never arrives gives way to the next', (
    tester,
  ) async {
    await pumpCard(tester);
    for (var i = 0; i < MediaItemView.maxSlowFetchRetries; i++) {
      expect(shownId(tester), 'slow');
      expect(find.byType(OutingSkyline), findsOneWidget);
      await tester.pump(MediaItemView.slowFetchRetryDelay);
      await settle(tester);
    }
    expect(shownId(tester), 'next');
    expect(find.byType(OutingSkyline), findsNothing);
  });
}
