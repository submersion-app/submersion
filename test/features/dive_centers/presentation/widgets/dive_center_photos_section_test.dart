import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_photos_sitting.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_photos_section.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/editing/photo_viewer_unlink.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_page.dart';
import 'package:submersion/features/media/presentation/providers/dive_center_media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_learned_aspect_provider.dart';
import 'package:submersion/features/media/presentation/widgets/media_grid.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../media/presentation/support/media_widget_harness.dart';

/// The dive center page's Photos card (issue #1744): the diver's own
/// pictures of the center, each a link to the original.
void main() {
  final center = DiveCenter(
    id: 'c1',
    name: 'Reef Divers',
    notes: '',
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  MediaItem photo(String id, {int minute = 0}) => testMediaItem(
    id: id,
    originalFilename: '$id.jpg',
    takenAt: DateTime(2026, 3, 1, 9, minute),
  ).copyWith(diveCenterId: 'c1');

  List<MediaItem> many(int n) => [
    for (var i = 0; i < n; i++) photo('p$i', minute: i),
  ];

  Future<void> pump(
    WidgetTester tester, {
    List<MediaItem> photos = const [],
    EditSession<DiveCenter>? editing,
    double width = 420,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      await mediaTestApp(
        resolverData: const UnavailableData(kind: UnavailableKind.notFound),
        overrides: [
          mediaAspectCacheRepositoryProvider.overrideWithValue(
            FakeAspectCacheRepository(),
          ),
          mediaForDiveCenterProvider('c1').overrideWith((_) async => photos),
        ],
        home: Scaffold(
          body: SingleChildScrollView(
            child: DiveCenterPhotosSection(center: center, editing: editing),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  EditSession<DiveCenter> sitting() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final session = EditSession(center);
    addTearDown(session.dispose);
    holdDiveCenterPhotos(session, container.read);
    return session;
  }

  testWidgets('a closed card shows the stored photos and no Add', (
    tester,
  ) async {
    await pump(tester, photos: [photo('a'), photo('b', minute: 1)]);

    expect(find.text('Photos'), findsOneWidget);
    expect(find.byType(MediaThumbnailTile), findsNWidgets(2));
    expect(find.byKey(const ValueKey('dive_center_photos_add')), findsNothing);
    expect(find.byKey(const ValueKey('enter_selection')), findsNothing);
    final shown = [
      for (final t in tester.widgetList<MediaThumbnailTile>(
        find.byType(MediaThumbnailTile),
      ))
        t.item.id,
    ];
    expect(shown, ['b', 'a'], reason: 'newest first');
  });

  testWidgets('a photo opens the viewer unlinking from the center', (
    tester,
  ) async {
    await pump(tester, photos: [photo('a')]);

    await tester.tap(find.byType(MediaThumbnailTile));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      tester.widget<MediaViewerPage>(find.byType(MediaViewerPage)).unlinkScope,
      ViewerUnlinkScope.diveCenter,
    );
  });

  testWidgets('the open card adds held photos and shows them before Save', (
    tester,
  ) async {
    final session = sitting();
    await pump(tester, photos: [photo('a')], editing: session);
    expect(
      find.byKey(const ValueKey('dive_center_photos_add')),
      findsOneWidget,
    );

    addMediaToSitting(session, [
      HeldMediaRow((item: photo('held', minute: 5), enrichment: null)),
    ]);
    await tester.pumpAndSettle();

    expect(find.byType(MediaThumbnailTile), findsNWidgets(2));
  });

  testWidgets('the viewer offers no Unlink for a photo not saved yet', (
    tester,
  ) async {
    // Its row is written at Save, so an unlink from the viewer, which
    // writes on its own, would find nothing and the Save would link it
    // anyway. The card's own selection takes it back.
    final session = sitting();
    await pump(tester, photos: [photo('a')], editing: session);
    addMediaToSitting(session, [
      HeldMediaRow((item: photo('held', minute: 5), enrichment: null)),
    ]);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('held')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final viewer = tester.widget<MediaViewerPage>(find.byType(MediaViewerPage));
    final offered = {
      for (final item in viewer.mediaList)
        item.id: viewerOffersUnlink(viewer.unlinkScope, item),
    };
    expect(offered, {'held': false, 'a': true});
  });

  testWidgets('Unlink in the open card hides the photo and asks nothing', (
    tester,
  ) async {
    final session = sitting();
    await pump(tester, photos: [photo('a'), photo('b')], editing: session);

    await tester.tap(find.byKey(const ValueKey('enter_selection')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MediaThumbnailTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('selection_action_unlink')));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(sittingMedia(session).unlinked, hasLength(1));
    expect(find.byType(MediaThumbnailTile), findsOneWidget);
  });

  testWidgets('an open card with no photos says what to add', (tester) async {
    await pump(tester, editing: sitting());

    expect(
      find.text(
        'Add photos of this dive center: the shop, the boats, the team.',
      ),
      findsOneWidget,
    );
  });

  for (final width in [360.0, 1200.0]) {
    testWidgets('one photo lays out at $width px wide, with no Show all', (
      tester,
    ) async {
      await pump(tester, photos: [photo('only')], width: width);

      expect(tester.takeException(), isNull);
      expect(find.byType(MediaThumbnailTile), findsOneWidget);
      expect(find.text('Show all'), findsNothing);
    });

    testWidgets('40 photos lay out at $width px wide: one row, then all', (
      tester,
    ) async {
      await pump(tester, photos: many(40), width: width);

      expect(tester.takeException(), isNull);
      expect(find.text('Show all'), findsOneWidget);
      final strip = tester.widgetList(find.byType(MediaThumbnailTile)).length;
      expect(strip, lessThan(40), reason: 'one row only');

      await tester.tap(find.text('Show all'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(MediaThumbnailTile), findsNWidgets(40));
    });
  }
}
