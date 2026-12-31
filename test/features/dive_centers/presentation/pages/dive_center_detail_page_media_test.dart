import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_detail_page.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_photos_section.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/dive_media_scope.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/dive_center_media_providers.dart';
import 'package:submersion/features/media/presentation/providers/dive_scoped_media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_learned_aspect_provider.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_page.dart';
import 'package:submersion/features/media/presentation/widgets/dive_photos_card.dart';
import 'package:submersion/features/media/presentation/widgets/media_grid.dart';

import '../../../media/presentation/support/media_widget_harness.dart';

/// The dive center page's two photo cards (issue #1744): its own Photos
/// and the Media from dives. A center with neither looks as it always did.
void main() {
  final center = DiveCenter(
    id: 'c1',
    name: 'Reef Divers',
    notes: '',
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );
  const scope = DiveMediaScope.diveCenter('c1');

  List<MediaItem> photos(int n, {String prefix = 'p'}) => [
    for (var i = 0; i < n; i++)
      testMediaItem(
        id: '$prefix$i',
        diveId: 'd1',
        takenAt: DateTime(2026, 3, 1, 9).add(Duration(minutes: i)),
      ),
  ];

  Future<void> open(
    WidgetTester tester, {
    int diveMediaCount = 0,
    List<MediaItem> own = const [],
    bool fullReadFails = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      await mediaTestApp(
        resolverData: const UnavailableData(kind: UnavailableKind.notFound),
        overrides: [
          mediaAspectCacheRepositoryProvider.overrideWithValue(
            FakeAspectCacheRepository(),
          ),
          diveCenterByIdProvider(center.id).overrideWith((_) async => center),
          diveCenterDiveCountProvider(
            center.id,
          ).overrideWith((_) async => diveMediaCount == 0 ? 0 : 4),
          mediaCountFromDivesProvider(
            scope,
          ).overrideWith((_) async => diveMediaCount),
          recentMediaFromDivesProvider(
            scope,
          ).overrideWith((_) async => photos(diveMediaCount)),
          flatMediaFromDivesProvider(scope).overrideWith((_) async {
            if (fullReadFails) throw StateError('database busy');
            // Every item, the strip's among them.
            return [...photos(diveMediaCount), ...photos(7, prefix: 'more')];
          }),
          mediaForDiveCenterProvider(center.id).overrideWith((_) async => own),
        ],
        home: DiveCenterDetailPage(centerId: center.id),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a center with no dives shows neither card', (tester) async {
    await open(tester);

    expect(find.byType(DivePhotosCard), findsNothing);
    expect(find.byType(DiveCenterPhotosSection), findsNothing);
    expect(find.text('Media from dives (0)'), findsNothing);
  });

  testWidgets('a center whose dives have media shows Media from dives above '
      'Dives', (tester) async {
    await open(tester, diveMediaCount: 5);

    expect(find.text('Media from dives (5)'), findsOneWidget);
    final cardTop = tester.getTopLeft(find.byType(DivePhotosCard)).dy;
    final divesTop = tester.getTopLeft(find.text('Dives with this Center')).dy;
    expect(cardTop, lessThan(divesTop));
  });

  testWidgets('a center with its own photos shows the Photos card between '
      'Notes and Documents', (tester) async {
    await open(tester, own: photos(2, prefix: 'own'));

    expect(find.byType(DiveCenterPhotosSection), findsOneWidget);
    final photosTop = tester.getTopLeft(find.byType(DiveCenterPhotosSection));
    final documentsTop = tester.getTopLeft(find.text('Documents'));
    expect(photosTop.dy, lessThan(documentsTop.dy));
  });

  testWidgets("a tap on a center's dive photo opens the viewer over every "
      'item, not only the strip', (tester) async {
    await open(tester, diveMediaCount: 3);

    await tester.tap(
      find
          .descendant(
            of: find.byType(DivePhotosCard),
            matching: find.byType(MediaThumbnailTile),
          )
          .first,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      tester.widget<MediaViewerPage>(find.byType(MediaViewerPage)).mediaList,
      hasLength(10),
    );
  });

  testWidgets('a tap still opens the viewer over the strip when the full '
      'read fails', (tester) async {
    await open(tester, diveMediaCount: 3, fullReadFails: true);

    await tester.tap(
      find
          .descendant(
            of: find.byType(DivePhotosCard),
            matching: find.byType(MediaThumbnailTile),
          )
          .first,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      tester.widget<MediaViewerPage>(find.byType(MediaViewerPage)).mediaList,
      hasLength(3),
    );
  });
}
