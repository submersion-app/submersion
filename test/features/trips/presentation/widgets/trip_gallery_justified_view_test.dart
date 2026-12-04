import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/pages/trip_photo_viewer_page.dart';
import 'package:submersion/features/media/presentation/providers/media_learned_aspect_provider.dart';
import 'package:submersion/features/media/presentation/widgets/media_grid.dart';
import 'package:submersion/features/trips/presentation/providers/trip_media_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_gallery_justified_view.dart';

import '../../../media/presentation/support/media_widget_harness.dart';

/// The trip gallery in justified rows (issue #5331): a header per dive, each
/// photo at its own shape, built only near the viewport.
void main() {
  MediaItem photo(String id, String diveId, int w, int h, {int minute = 0}) =>
      MediaItem(
        id: id,
        diveId: diveId,
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.localFile,
        localPath: '/tmp/$id.jpg',
        width: w,
        height: h,
        takenAt: DateTime(2026, 5, 3, 9, minute),
        createdAt: DateTime(2026, 5, 3),
        updatedAt: DateTime(2026, 5, 3),
      );

  Dive dive(String id, int number, DateTime when, {String? site}) => Dive(
    id: id,
    dateTime: when,
    diveNumber: number,
    site: site == null ? null : DiveSite(id: 's-$id', name: site),
  );

  Future<void> pump(
    WidgetTester tester,
    Map<Dive, List<MediaItem>> mediaByDive, {
    Size size = const Size(800, 900),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final flat = [for (final list in mediaByDive.values) ...list];
    await tester.pumpWidget(
      await mediaTestApp(
        // No decodes, so no stand-in image teaches a wrong shape.
        resolverData: const UnavailableData(kind: UnavailableKind.notFound),
        overrides: [
          mediaAspectCacheRepositoryProvider.overrideWithValue(
            FakeAspectCacheRepository(),
          ),
          flatMediaListForTripProvider('t').overrideWith((ref) async => flat),
        ],
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: TripGalleryJustifiedView(
                tripId: 't',
                mediaByDive: mediaByDive,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lays photos out at their stored shapes', (tester) async {
    const shapes = [
      [400, 300],
      [300, 400],
      [480, 270],
    ];
    final items = [
      for (var i = 0; i < 12; i++)
        photo('m$i', 'd1', shapes[i % 3][0], shapes[i % 3][1], minute: i),
    ];
    await pump(tester, {dive('d1', 3, DateTime(2026, 5, 3)): items});

    final tiles = find.byType(MediaThumbnailTile);
    expect(tiles, findsWidgets);
    for (final element in tiles.evaluate()) {
      final tile = element.widget as MediaThumbnailTile;
      final size = tester.getSize(find.byWidget(tile));
      final want = tile.item.width! / tile.item.height!;
      expect(size.width / size.height, closeTo(want, want * 0.02));
    }
  });

  testWidgets('a header per dive in date order', (tester) async {
    final later = dive('d2', 4, DateTime(2026, 5, 4), site: 'German Channel');
    final earlier = dive('d1', 3, DateTime(2026, 5, 3), site: 'Blue Corner');
    await pump(tester, {
      later: [photo('b', 'd2', 400, 300)],
      earlier: [photo('a', 'd1', 400, 300)],
    });

    final first = tester.getTopLeft(find.text('Dive #3 - Blue Corner'));
    final second = tester.getTopLeft(find.text('Dive #4 - German Channel'));
    expect(first.dy, lessThan(second.dy));
    expect(find.textContaining('1 photo'), findsNWidgets(2));
  });

  testWidgets('tapping a header collapses and expands its dive', (
    tester,
  ) async {
    await pump(tester, {
      dive('d1', 3, DateTime(2026, 5, 3), site: 'Blue Corner'): [
        photo('a1', 'd1', 400, 300),
        photo('a2', 'd1', 400, 300, minute: 1),
      ],
      dive('d2', 4, DateTime(2026, 5, 4), site: 'German Channel'): [
        photo('b1', 'd2', 400, 300),
      ],
    });
    expect(find.byIcon(Icons.expand_less), findsNWidgets(2));

    await tester.tap(find.text('Dive #3 - Blue Corner'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('a1')), findsNothing);
    expect(find.byKey(const ValueKey('a2')), findsNothing);
    expect(find.byKey(const ValueKey('b1')), findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsOneWidget);

    await tester.tap(find.text('Dive #3 - Blue Corner'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('a1')), findsOneWidget);
    expect(find.byKey(const ValueKey('a2')), findsOneWidget);
  });

  testWidgets('collapsing every dive leaves only the headers', (tester) async {
    await pump(tester, {
      dive('d1', 3, DateTime(2026, 5, 3), site: 'Blue Corner'): [
        photo('a1', 'd1', 400, 300),
      ],
      dive('d2', 4, DateTime(2026, 5, 4), site: 'German Channel'): [
        photo('b1', 'd2', 300, 400),
      ],
    });

    await tester.tap(find.text('Dive #3 - Blue Corner'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dive #4 - German Channel'));
    await tester.pumpAndSettle();

    expect(find.byType(MediaThumbnailTile), findsNothing);
    expect(find.text('Dive #3 - Blue Corner'), findsOneWidget);
    expect(find.text('Dive #4 - German Channel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('builds only near the viewport', (tester) async {
    final items = [
      for (var i = 0; i < 2000; i++)
        photo('m$i', 'd1', 400, 300, minute: i % 60),
    ];
    await pump(tester, {dive('d1', 1, DateTime(2026, 5, 3)): items});

    expect(find.byType(MediaThumbnailTile).evaluate().length, lessThan(200));
  });

  testWidgets('the header fits at text scale 2 and phone width', (
    tester,
  ) async {
    await pump(
      tester,
      {
        dive('d1', 1234, DateTime(2026, 5, 3), site: 'A' * 80): [
          photo('a', 'd1', 400, 300),
        ],
      },
      size: const Size(360, 800),
      textScale: 2,
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('a dive with no site or number still has a header', (
    tester,
  ) async {
    await pump(tester, {
      Dive(id: 'd1', dateTime: DateTime(2026, 5, 3)): [
        photo('a', 'd1', 400, 300),
      ],
    });

    expect(find.text('Dive #- - Unknown Site'), findsOneWidget);
  });

  testWidgets('a tile opens the trip viewer at that photo', (tester) async {
    await pump(tester, {
      dive('d1', 3, DateTime(2026, 5, 3), site: 'Blue Corner'): [
        photo('a1', 'd1', 400, 300),
        photo('a2', 'd1', 400, 300, minute: 1),
      ],
    });

    await tester.tap(find.byKey(const ValueKey('a2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final viewer = tester.widget<TripPhotoViewerPage>(
      find.byType(TripPhotoViewerPage),
    );
    expect(viewer.tripId, 't');
    expect(viewer.initialMediaId, 'a2');
  });
}
