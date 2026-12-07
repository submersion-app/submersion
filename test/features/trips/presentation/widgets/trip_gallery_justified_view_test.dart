import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/learned_aspect.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/pages/trip_photo_viewer_page.dart';
import 'package:submersion/features/media/presentation/providers/media_learned_aspect_provider.dart';
import 'package:submersion/features/media/presentation/widgets/media_grid.dart';
import 'package:submersion/features/trips/domain/services/trip_gallery_groups.dart';
import 'package:submersion/features/trips/presentation/providers/trip_media_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_gallery_dive_header.dart';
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
        localPath: p.join(Directory.systemTemp.path, '$id.jpg'),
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
    FakeAspectCacheRepository? shapes,
    bool settle = true,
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
            shapes ?? FakeAspectCacheRepository(),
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
                groups: buildTripGalleryGroups(
                  dives: mediaByDive.keys.toList(),
                  items: flat,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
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

  testWidgets('waits for the learned shapes before the first layout', (
    tester,
  ) async {
    final load = Completer<Map<String, LearnedAspect>>();
    await pump(
      tester,
      {
        dive('d1', 3, DateTime(2026, 5, 3), site: 'Blue Corner'): [
          photo('a', 'd1', 400, 300),
        ],
      },
      shapes: FakeAspectCacheRepository.held(load.future),
      settle: false,
    );
    await tester.pump();
    expect(find.byType(MediaThumbnailTile), findsNothing);

    load.complete(const {});
    await tester.pumpAndSettle();
    expect(find.byType(MediaThumbnailTile), findsOneWidget);
  });

  testWidgets('a decoded thumbnail teaches its shape to the layout', (
    tester,
  ) async {
    // Stored 4:3, but the decoded thumbnail is portrait (an EXIF rotation
    // the stored size did not carry): the tile re-lays out at 3:4.
    final shapes = FakeAspectCacheRepository();
    await pump(tester, {
      dive('d1', 3, DateTime(2026, 5, 3), site: 'Blue Corner'): [
        photo('a', 'd1', 400, 300),
      ],
    }, shapes: shapes);

    final tile = tester.widget<MediaThumbnailTile>(
      find.byType(MediaThumbnailTile),
    );
    tile.onImageSize!(const Size(300, 400));
    await tester.pumpAndSettle();

    final size = tester.getSize(find.byType(MediaThumbnailTile));
    expect(size.width / size.height, closeTo(3 / 4, 0.02));
    expect(shapes.written, contains('a'));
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

  testWidgets('photos on the trip itself sit between the dives under their '
      'day', (tester) async {
    final morning = dive('d1', 3, DateTime(2026, 5, 3, 9), site: 'Blue Corner');
    final afternoon = dive(
      'd2',
      4,
      DateTime(2026, 5, 3, 14),
      site: 'German Channel',
    );
    final lunch = MediaItem(
      id: 'lunch',
      tripId: 't',
      mediaType: MediaType.photo,
      sourceType: MediaSourceType.localFile,
      localPath: p.join(Directory.systemTemp.path, 'lunch.jpg'),
      width: 400,
      height: 300,
      takenAt: DateTime(2026, 5, 3, 12),
      createdAt: DateTime(2026, 5, 3),
      updatedAt: DateTime(2026, 5, 3),
    );
    await pump(tester, {
      morning: [photo('a', 'd1', 400, 300), lunch],
      afternoon: [
        photo(
          'b',
          'd2',
          400,
          300,
        ).copyWith(takenAt: DateTime(2026, 5, 3, 14, 10)),
      ],
    });

    final first = tester.getTopLeft(find.text('Dive #3 - Blue Corner')).dy;
    final day = tester.getTopLeft(find.textContaining('Not during a dive')).dy;
    final second = tester.getTopLeft(find.text('Dive #4 - German Channel')).dy;
    expect(first, lessThan(day));
    expect(day, lessThan(second));
    expect(find.textContaining('May 3'), findsWidgets);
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

  testWidgets('header lines hold the measured height whatever the glyphs', (
    tester,
  ) async {
    // A fallback font (Thai, CJK) can be taller than the theme font the
    // extent was measured in: a forced strut keeps each line at that height.
    await pump(tester, {
      dive('d1', 3, DateTime(2026, 5, 3), site: 'Blue Corner'): [
        photo('a', 'd1', 400, 300),
      ],
    });

    final lines = tester.widgetList<Text>(
      find.descendant(
        of: find.byType(TripGalleryDiveHeader),
        matching: find.byType(Text),
      ),
    );
    expect(lines, hasLength(2));
    for (final line in lines) {
      expect(line.strutStyle?.forceStrutHeight, isTrue);
    }
    final header = find.byType(TripGalleryDiveHeader);
    expect(
      tester.getSize(header).height,
      TripGalleryDiveHeader.extentOf(tester.element(header)),
    );
  });

  testWidgets('the header pads from its start edge in RTL', (tester) async {
    // The padding flips with the row, as the ExpansionTile's did.
    await pump(tester, {
      dive('d1', 3, DateTime(2026, 5, 3), site: 'Blue Corner'): [
        photo('a', 'd1', 400, 300),
      ],
    });
    final padding = tester.widget<Padding>(
      find
          .descendant(
            of: find.byType(TripGalleryDiveHeader),
            matching: find.byType(Padding),
          )
          .first,
    );
    expect(padding.padding, isA<EdgeInsetsDirectional>());
  });

  testWidgets('a screen reader hears the header as a button that expands', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, {
      dive('d1', 3, DateTime(2026, 5, 3), site: 'Blue Corner'): [
        photo('a', 'd1', 400, 300),
      ],
    });
    final header = find.byType(TripGalleryDiveHeader);

    expect(
      tester.getSemantics(header),
      matchesSemantics(
        label: 'Dive #3 - Blue Corner\nMay 3 (1 photo)',
        isButton: true,
        hasExpandedState: true,
        isExpanded: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );

    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(header),
      matchesSemantics(
        label: 'Dive #3 - Blue Corner\nMay 3 (1 photo)',
        isButton: true,
        hasExpandedState: true,
        isExpanded: false,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('dives on the same start time keep one order', (tester) async {
    final when = DateTime(2026, 5, 3, 9);
    await pump(tester, {
      dive('d-b', 2, when, site: 'Second'): [photo('b', 'd-b', 400, 300)],
      dive('d-a', 1, when, site: 'First'): [photo('a', 'd-a', 400, 300)],
    });

    expect(
      tester.getTopLeft(find.text('Dive #1 - First')).dy,
      lessThan(tester.getTopLeft(find.text('Dive #2 - Second')).dy),
    );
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
