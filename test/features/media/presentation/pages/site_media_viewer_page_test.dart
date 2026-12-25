import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:photo_view/photo_view_gallery.dart';
// flutter_riverpod 3 no longer re-exports Override; the repo's test helpers
// reach for it through the framework library directly.
import 'package:riverpod/src/framework.dart' as riverpod show Override;
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/pages/site_media_viewer_page.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_access_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/site_media_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/media/presentation/widgets/media_nav_arrows.dart';
import 'package:submersion/features/media/presentation/widgets/media_viewer_still_loading.dart';
import 'package:submersion/features/media/presentation/widgets/unavailable_media_placeholder.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/presentation/providers/photo_editing_providers.dart';

import '../../../../helpers/system_ui_calls.dart';
import '../../../media_store/support/fake_local_file_resolver.dart';
import '../support/media_widget_harness.dart';

void main() {
  testWidgets('shows empty message when site has no photos', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mediaForSiteProvider(
            'site-1',
          ).overrideWith((ref) async => const <MediaItem>[]),
        ],
        child: const MaterialApp(
          // flutter_test forwards the HOST locale list; without this pin the
          // English assertions below fail on a non-English dev machine.
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SiteMediaViewerPage(
            siteId: 'site-1',
            initialMediaId: 'x',
            scope: SiteViewerScope.attachments,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No photos available'), findsOneWidget);
  });

  testWidgets('documents are filtered out of the pager list', (tester) async {
    final doc = MediaItem(
      id: 'doc-1',
      siteId: 'site-1',
      mediaType: MediaType.document,
      originalFilename: 'map.pdf',
      takenAt: DateTime(2026),
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mediaForSiteProvider('site-1').overrideWith((ref) async => [doc]),
        ],
        child: const MaterialApp(
          // flutter_test forwards the HOST locale list; without this pin the
          // English assertions below fail on a non-English dev machine.
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SiteMediaViewerPage(
            siteId: 'site-1',
            initialMediaId: 'doc-1',
            scope: SiteViewerScope.attachments,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // A document-only attachment list leaves the pager empty.
    expect(find.text('No photos available'), findsOneWidget);
  });

  // ---------------------------------------------------------------------
  // Populated pager
  // ---------------------------------------------------------------------

  final first = testMediaItem(
    id: 'm1',
    siteId: 'site-1',
    caption: 'Mooring line',
    takenAt: DateTime(2026, 3, 1, 10, 30),
  );
  final second = testMediaItem(
    id: 'm2',
    siteId: 'site-1',
    originalFilename: 'wall.png',
    takenAt: DateTime(2026, 3, 2, 14, 15),
  );

  /// The viewer under an attachments-scoped site with [first] and [second].
  /// The photos as stored, for their lock (issue #4527).
  List<riverpod.Override> stored(List<MediaItem> items) => [
    for (final item in items)
      photoRecordProvider(item.id).overrideWith(
        (ref) async =>
            PhotoRecord(item: item, species: const [], people: const []),
      ),
  ];

  Future<void> pumpViewer(
    WidgetTester tester, {
    String initialMediaId = 'm1',
    List<MediaItem>? items,
    SiteViewerScope scope = SiteViewerScope.attachments,
    List<riverpod.Override> extraOverrides = const [],
    MediaSourceResolver? resolver,
  }) async {
    await tester.pumpWidget(
      await mediaTestApp(
        resolver: resolver,
        overrides: [
          mediaForSiteProvider(
            'site-1',
          ).overrideWith((ref) async => items ?? [first, second]),
          ...stored(items ?? [first, second]),
          ...extraOverrides,
        ],
        home: SiteMediaViewerPage(
          siteId: 'site-1',
          initialMediaId: initialMediaId,
          scope: scope,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // Issue #1039: an attachment can be renamed or recategorized from here;
  // a dive photo belongs to its dive, not the site, so it cannot.
  // Edit details changes the attachment, so it is offered unlocked
  // (issue #4527).
  Future<void> unlock(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('viewer_unlock')));
    await tester.pumpAndSettle();
  }

  testWidgets('the attachments viewer offers Edit details', (tester) async {
    await pumpViewer(tester);
    expect(find.byTooltip('Edit details'), findsNothing);
    await unlock(tester);
    expect(find.byTooltip('Edit details'), findsOneWidget);
  });

  testWidgets('Edit details opens the sheet for the current photo', (
    tester,
  ) async {
    await pumpViewer(tester, initialMediaId: 'm2');
    await unlock(tester);
    await tester.tap(find.byTooltip('Edit details'));
    await tester.pumpAndSettle();
    expect(find.text('Attachment details'), findsOneWidget);
    expect(find.text('wall.png'), findsWidgets);
  });

  testWidgets('the dive photos viewer does not', (tester) async {
    await pumpViewer(
      tester,
      scope: SiteViewerScope.divePhotos,
      extraOverrides: [
        flatMediaFromDivesAtSiteProvider(
          'site-1',
        ).overrideWith((ref) async => [first, second]),
      ],
    );
    expect(find.byTooltip('Edit details'), findsNothing);
  });

  testWidgets('renders the gallery pager and the 1-based page indicator', (
    tester,
  ) async {
    await pumpViewer(tester);

    expect(find.byType(PhotoViewGallery), findsOneWidget);
    expect(find.text('No photos available'), findsNothing);
    // First of two photos.
    expect(find.text('1 / 2'), findsOneWidget);
  });

  // A full-screen pager, like the dive viewer: a photo outside a limited
  // selection must offer the ways back here too (spec 6.3).
  testWidgets('the pager offers limited-access actions', (tester) async {
    await pumpViewer(tester);

    // The full image, not the thumbnail standing in for it.
    final views = tester.widgetList<MediaItemView>(
      find.byKey(const ValueKey('viewer_full_image')),
    );
    expect(views, isNotEmpty);
    expect(views.every((v) => v.showAccessActions), isTrue);
  });

  // Issue #4699: the pager drew a video page through the photo path, which
  // resolves the ORIGINAL. A photo-library video was read whole into memory
  // (a 4K clip is hundreds of MB) and handed to the image decoder, which
  // failed with "Invalid image data". Its poster is the still to show.
  testWidgets('a video page shows its poster, never decodes the original', (
    tester,
  ) async {
    // A display larger than the window, as on a desktop: the poster follows
    // the display, so resizing the window never fetches it again.
    tester.view.display.size = const Size(3456, 2234);
    addTearDown(tester.view.display.reset);
    final clip = testMediaItem(
      id: 'v1',
      siteId: 'site-1',
      mediaType: MediaType.video,
      originalFilename: 'clip.mov',
    );
    await pumpViewer(tester, initialMediaId: 'v1', items: [clip, second]);

    final views = tester.widgetList<MediaItemView>(
      find.byType(MediaItemView, skipOffstage: false),
    );
    final video = views.singleWhere((v) => v.item.id == 'v1');
    expect(video.thumbnail, isTrue);
    // The whole display, in points: the view asks for the screen's pixels
    // itself (issue #5258), so the poster is the display's resolution, and a
    // window-sized one would be fetched again on every frame of a desktop
    // window resize.
    final display = tester.view.display;
    expect(video.targetSize, display.size / display.devicePixelRatio);
    final photo = views.singleWhere(
      (v) => v.item.id == 'm2' && v.key == const ValueKey('viewer_full_image'),
    );
    expect(
      photo.thumbnail,
      isFalse,
      reason: 'a photo keeps its zoomable full-screen decode',
    );
  });

  // Issue #3298: a neighbour built only once it slides into view arrives as
  // an empty placeholder and pops in after the swipe ends.
  testWidgets('the neighbouring photo is built before it is swiped to', (
    tester,
  ) async {
    await pumpViewer(tester);

    final ids = tester
        .widgetList<MediaItemView>(
          find.byType(MediaItemView, skipOffstage: false),
        )
        .map((v) => v.item.id);
    expect(ids, containsAll(['m1', 'm2']));
  });

  // Issue #3338.
  testWidgets('a photo still loading shows its thumbnail', (tester) async {
    await pumpViewer(tester, resolver: ThumbnailOnlyResolver());

    expect(find.byKey(const ValueKey('viewer_stand_in')), findsOneWidget);
  });

  // Issue #3338: the layer that shows and hides the controls lies over the
  // photo and took this tap.
  testWidgets('a slow photo is asked for again from its label', (tester) async {
    final resolver = FakeLocalFileResolver(
      const UnavailableData(kind: UnavailableKind.stillFetching),
    )..thumbnailData = BytesData(bytes: onePixelPng());
    await pumpViewer(tester, items: [first], resolver: resolver);
    // The thumbnail decodes in real time, and the label waits for it.
    final pill = find.byType(MediaViewerStillLoading);
    for (var i = 0; i < 400 && pill.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pumpAndSettle();
    }
    final label = find.text('Still loading. Tap to retry.');
    expect(find.byType(UnavailableMediaPlaceholder), findsNothing);

    // A swipe that starts on it is still a swipe.
    await tester.drag(label, const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(resolver.resolvedFullSize, ['m1']);

    await tester.tap(label, warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(resolver.resolvedFullSize, ['m1', 'm1']);
    expect(find.text('1 / 1'), findsOneWidget, reason: 'the controls stay');
  });

  // The arrows are drawn over the page, so a button that reached under one
  // would turn the page instead.
  testWidgets('the photo access buttons stay clear of the arrows', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpViewer(
      tester,
      initialMediaId: 'm2',
      items: [
        first,
        second,
        first.copyWith(id: 'm3'),
      ],
      resolver: FakeLocalFileResolver(
        const UnavailableData(
          kind: UnavailableKind.accessDenied,
          limitedAccess: true,
        ),
      ),
    );

    List<Rect> rects(Finder finder) => [
      for (final element in finder.evaluate())
        tester.getRect(find.byWidget(element.widget)),
    ];
    final arrows = rects(
      find.descendant(
        of: find.byType(MediaNavArrows),
        matching: find.byType(IconButton),
      ),
    );
    final buttons = rects(find.byType(TextButton));
    expect(arrows, hasLength(2));
    expect(buttons, hasLength(2));
    for (final button in buttons) {
      for (final arrow in arrows) {
        expect(button.overlaps(arrow), isFalse, reason: '$button, $arrow');
      }
    }
  });

  testWidgets('a photo outside the allowed ones can be allowed from here', (
    tester,
  ) async {
    final actions = RecordingPhotoAccessActions();
    await pumpViewer(
      tester,
      items: [first],
      resolver: FakeLocalFileResolver(
        const UnavailableData(
          kind: UnavailableKind.accessDenied,
          limitedAccess: true,
        ),
      ),
      extraOverrides: [photoAccessActionsProvider.overrideWithValue(actions)],
    );

    // Both with the controls showing, whose bar once covered the buttons,
    // and with them hidden, when the layer that shows them took the tap.
    for (final hidden in [false, true]) {
      if (hidden) {
        await tester.tapAt(const Offset(400, 150));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('1 / 1'), findsNothing);
      }
      for (final (button, call) in [
        ('Allow full access', 'settings'),
        ('Choose photo again', 'choose'),
      ]) {
        actions.calls.clear();
        await tester.tap(find.text(button), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 500));

        expect(actions.calls, [call], reason: '$button, hidden: $hidden');
        expect(
          find.text('1 / 1'),
          hidden ? findsNothing : findsOneWidget,
          reason: 'the controls stay as they were',
        );
      }
    }
  });

  testWidgets('a video keeps its poster and gets no stand-in', (tester) async {
    final clip = testMediaItem(
      id: 'v1',
      siteId: 'site-1',
      mediaType: MediaType.video,
      originalFilename: 'clip.mov',
    );
    await pumpViewer(
      tester,
      initialMediaId: 'v1',
      items: [clip],
      resolver: ThumbnailOnlyResolver(),
    );

    expect(find.byKey(const ValueKey('viewer_stand_in')), findsNothing);
    expect(
      tester.widget<MediaItemView>(find.byType(MediaItemView)).thumbnail,
      isTrue,
    );
  });

  testWidgets('initialMediaId selects that item rather than the first', (
    tester,
  ) async {
    await pumpViewer(tester, initialMediaId: 'm2');

    expect(find.text('2 / 2'), findsOneWidget);
    // The metadata overlay follows the selected index, so the second item's
    // date - not the first's - is on screen.
    expect(
      find.text(_metadataLine(second.takenAt)),
      findsOneWidget,
      reason: 'bottom overlay should describe the initially selected item',
    );
    expect(find.text(_metadataLine(first.takenAt)), findsNothing);
  });

  testWidgets('an unknown initialMediaId falls back to the first item', (
    tester,
  ) async {
    await pumpViewer(tester, initialMediaId: 'not-in-list');

    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text(_metadataLine(first.takenAt)), findsOneWidget);
  });

  testWidgets('swiping the pager advances the indicator and the metadata', (
    tester,
  ) async {
    await pumpViewer(tester);
    expect(find.text('1 / 2'), findsOneWidget);

    await tester.drag(find.byType(PhotoViewGallery), const Offset(-600, 0));
    await tester.pumpAndSettle();

    expect(find.text('2 / 2'), findsOneWidget);
    // The overlay tracks the page the pager settled on.
    expect(find.text('Mooring line'), findsNothing);
    expect(find.text(_metadataLine(second.takenAt)), findsOneWidget);
  });

  testWidgets('arrow buttons page forward and back', (tester) async {
    await pumpViewer(tester);
    expect(find.text('1 / 2'), findsOneWidget);
    // Nothing to go back to on the first item.
    expect(find.byTooltip('Previous media'), findsNothing);

    await tester.tap(find.byTooltip('Next media'));
    await tester.pumpAndSettle();

    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text(_metadataLine(second.takenAt)), findsOneWidget);
    expect(find.byTooltip('Next media'), findsNothing);

    await tester.tap(find.byTooltip('Previous media'));
    await tester.pumpAndSettle();

    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('Mooring line'), findsOneWidget);
  });

  testWidgets('a single item gets no arrows', (tester) async {
    await pumpViewer(tester, items: [first]);

    expect(find.text('1 / 1'), findsOneWidget);
    expect(find.byTooltip('Previous media'), findsNothing);
    expect(find.byTooltip('Next media'), findsNothing);
  });

  testWidgets('left/right arrow keys page through the gallery', (tester) async {
    await pumpViewer(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
  });

  testWidgets('Escape closes the viewer', (tester) async {
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [
          mediaForSiteProvider(
            'site-1',
          ).overrideWith((ref) async => [first, second]),
        ],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SiteMediaViewerPage(
                  siteId: 'site-1',
                  initialMediaId: 'm1',
                  scope: SiteViewerScope.attachments,
                ),
              ),
            ),
            child: const Text('Open viewer'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open viewer'));
    await tester.pumpAndSettle();
    expect(find.byType(SiteMediaViewerPage), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.byType(SiteMediaViewerPage), findsNothing);
    expect(find.text('Open viewer'), findsOneWidget);
  });

  /// The viewer over a list the test can shrink underneath it.
  ///
  /// Re-pumping with a different override does NOT do this: the FutureProvider
  /// keeps its cached value, so the pager never sees the shorter list. The
  /// live path is the provider recomputing, so drive that instead.
  Future<void Function(List<MediaItem>)> pumpShrinkableViewer(
    WidgetTester tester,
    List<MediaItem> initialItems, {
    required String initialMediaId,
  }) async {
    var items = initialItems;
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [
          mediaForSiteProvider('site-1').overrideWith((ref) async => items),
        ],
        home: SiteMediaViewerPage(
          siteId: 'site-1',
          initialMediaId: initialMediaId,
          scope: SiteViewerScope.attachments,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SiteMediaViewerPage)),
    );
    return (next) {
      items = next;
      container.invalidate(mediaForSiteProvider('site-1'));
    };
  }

  testWidgets('a site list that shrinks under the viewer keeps working', (
    tester,
  ) async {
    final third = testMediaItem(
      id: 'm3',
      siteId: 'site-1',
      originalFilename: 'kelp.png',
      takenAt: DateTime(2026, 3, 3, 9),
    );
    final shrinkTo = await pumpShrinkableViewer(tester, [
      first,
      second,
      third,
    ], initialMediaId: 'm3');
    expect(find.text('3 / 3'), findsOneWidget);

    // A delete or a sync pull can shrink the list while the viewer is open.
    // Indexing it with the stale page would throw a RangeError out of build.
    shrinkTo([first]);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('1 / 1'), findsOneWidget);
  });

  testWidgets('navigation recovers after the site list shrinks', (
    tester,
  ) async {
    final third = testMediaItem(id: 'm3', siteId: 'site-1');
    final shrinkTo = await pumpShrinkableViewer(tester, [
      first,
      second,
      third,
    ], initialMediaId: 'm3');
    expect(find.text('3 / 3'), findsOneWidget);

    shrinkTo([first, second]);
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);

    // The nav target is still on the departed third item; stepping from it
    // unclamped would put every press out of range and freeze navigation.
    await tester.tap(find.byTooltip('Previous media'));
    await tester.pumpAndSettle();

    expect(find.text('1 / 2'), findsOneWidget);
  });

  testWidgets('arrows hide with the rest of the chrome', (tester) async {
    await pumpViewer(tester);
    expect(find.byTooltip('Next media'), findsOneWidget);

    // The tap lands between the arrows: they cover the viewer so they can pin
    // themselves to its edges, and must not swallow the chrome toggle.
    await tester.tapAt(tester.getCenter(find.byType(PhotoViewGallery)));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Next media'), findsNothing);
  });

  testWidgets('tapping the photo toggles the overlays off and back on', (
    tester,
  ) async {
    await pumpViewer(tester);

    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.byTooltip('Close photo viewer'), findsOneWidget);
    expect(find.text('Mooring line'), findsOneWidget);

    // Centre of the screen is the transparent toggle target: it sits above
    // the pager and between the two gradient overlays. The extra elapsed
    // time lets PhotoView's double-tap recognizer time out and release the
    // gesture arena.
    await tester.tapAt(tester.getCenter(find.byType(PhotoViewGallery)));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.text('1 / 2'), findsNothing);
    expect(find.byTooltip('Close photo viewer'), findsNothing);
    expect(find.byTooltip('Share photo'), findsNothing);
    expect(find.text('Mooring line'), findsNothing);
    // The photo itself stays put.
    expect(find.byType(PhotoViewGallery), findsOneWidget);

    await tester.tapAt(tester.getCenter(find.byType(PhotoViewGallery)));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.byTooltip('Close photo viewer'), findsOneWidget);
    expect(find.text('Mooring line'), findsOneWidget);
  });

  group('bottom metadata overlay', () {
    testWidgets('shows the caption when the item has one', (tester) async {
      await pumpViewer(tester);
      expect(find.text('Mooring line'), findsOneWidget);
      expect(find.text(_metadataLine(first.takenAt)), findsOneWidget);
    });

    testWidgets('omits the caption line when absent but keeps the date', (
      tester,
    ) async {
      await pumpViewer(tester, initialMediaId: 'm2');
      expect(find.text('Mooring line'), findsNothing);
      expect(find.text(_metadataLine(second.takenAt)), findsOneWidget);
    });

    testWidgets('treats an empty caption as no caption', (tester) async {
      final blank = testMediaItem(id: 'm3', siteId: 'site-1', caption: '');
      await pumpViewer(tester, initialMediaId: 'm3', items: [blank]);

      // Only the date/time line renders inside the overlay column.
      expect(find.text(''), findsNothing);
      expect(find.text(_metadataLine(blank.takenAt)), findsOneWidget);
      expect(find.text('1 / 1'), findsOneWidget);
    });
  });

  group('scope', () {
    testWidgets('divePhotos reads the dive-derived list, not attachments', (
      tester,
    ) async {
      final divePhoto = testMediaItem(
        id: 'dive-photo',
        diveId: 'd1',
        caption: 'From a dive',
      );
      await tester.pumpWidget(
        await mediaTestApp(
          overrides: [
            // Deliberately different content on each provider so the
            // assertion can only pass if the right one was read.
            mediaForSiteProvider(
              'site-1',
            ).overrideWith((ref) async => [first, second]),
            flatMediaFromDivesAtSiteProvider(
              'site-1',
            ).overrideWith((ref) async => [divePhoto]),
          ],
          home: const SiteMediaViewerPage(
            siteId: 'site-1',
            initialMediaId: 'dive-photo',
            scope: SiteViewerScope.divePhotos,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('From a dive'), findsOneWidget);
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.text('Mooring line'), findsNothing);
    });

    testWidgets('attachments ignores the dive-derived list', (tester) async {
      await pumpViewer(
        tester,
        extraOverrides: [
          flatMediaFromDivesAtSiteProvider(
            'site-1',
          ).overrideWith((ref) async => const <MediaItem>[]),
        ],
      );

      // Empty dive photos must not blank out an attachments-scoped viewer.
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('No photos available'), findsNothing);
    });
  });

  group('async states', () {
    testWidgets('shows a spinner while the media list is still loading', (
      tester,
    ) async {
      final pending = Completer<List<MediaItem>>();
      addTearDown(() => pending.complete(const <MediaItem>[]));

      await tester.pumpWidget(
        await mediaTestApp(
          overrides: [
            mediaForSiteProvider(
              'site-1',
            ).overrideWith((ref) => pending.future),
          ],
          home: const SiteMediaViewerPage(
            siteId: 'site-1',
            initialMediaId: 'm1',
            scope: SiteViewerScope.attachments,
          ),
        ),
      );
      // No settle: the progress indicator animates forever.
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(PhotoViewGallery), findsNothing);
      expect(find.text('No photos available'), findsNothing);
    });

    testWidgets('surfaces the failure text when the media query throws', (
      tester,
    ) async {
      await tester.pumpWidget(
        await mediaTestApp(
          overrides: [
            mediaForSiteProvider(
              'site-1',
            ).overrideWith((ref) async => throw Exception('disk unreadable')),
          ],
          home: const SiteMediaViewerPage(
            siteId: 'site-1',
            initialMediaId: 'm1',
            scope: SiteViewerScope.attachments,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Error loading photos: Exception: disk unreadable'),
        findsOneWidget,
      );
      expect(find.byType(PhotoViewGallery), findsNothing);
    });
  });

  group('dismissal', () {
    /// Pushes the viewer from a host page so a pop can be observed.
    Future<void> pushViewer(WidgetTester tester) async {
      await tester.pumpWidget(
        await mediaTestApp(
          overrides: [
            mediaForSiteProvider(
              'site-1',
            ).overrideWith((ref) async => [first, second]),
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SiteMediaViewerPage(
                        siteId: 'site-1',
                        initialMediaId: 'm1',
                        scope: SiteViewerScope.attachments,
                      ),
                    ),
                  ),
                  child: const Text('open viewer'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open viewer'));
      await tester.pumpAndSettle();
      expect(find.byType(SiteMediaViewerPage), findsOneWidget);
    }

    testWidgets('the close button pops the viewer route', (tester) async {
      await pushViewer(tester);

      await tester.tap(find.byTooltip('Close photo viewer'));
      await tester.pumpAndSettle();

      expect(find.byType(SiteMediaViewerPage), findsNothing);
      expect(find.text('open viewer'), findsOneWidget);
    });

    testWidgets('closing hands the system bars back, on Android 8 and 9 too', (
      tester,
    ) async {
      final calls = recordSystemUiCalls(tester);
      await pushViewer(tester);
      expect(calls.last, contains('SystemUiMode.immersiveSticky'));

      final opened = calls.length;
      await tester.tap(find.byTooltip('Close photo viewer'));
      await tester.pumpAndSettle();

      // edgeToEdge alone is skipped below Android 10 (#5987).
      expect(calls.skip(opened), restoreSystemUiCalls);
    });

    testWidgets('a fast downward swipe pops the viewer route', (tester) async {
      await pushViewer(tester);

      final gesture = tester.widget<GestureDetector>(
        find
            .descendant(
              of: find.byType(SiteMediaViewerPage),
              matching: find.byType(GestureDetector),
            )
            .first,
      );
      gesture.onVerticalDragEnd!(_dragDown(900));
      await tester.pumpAndSettle();

      expect(find.byType(SiteMediaViewerPage), findsNothing);
    });

    testWidgets('a slow downward drag leaves the viewer open', (tester) async {
      await pushViewer(tester);

      final gesture = tester.widget<GestureDetector>(
        find
            .descendant(
              of: find.byType(SiteMediaViewerPage),
              matching: find.byType(GestureDetector),
            )
            .first,
      );
      // Below the 300 px/s threshold, an upward fling, and a drag whose
      // velocity was never resolved are all no-ops.
      gesture.onVerticalDragEnd!(_dragDown(120));
      gesture.onVerticalDragEnd!(_dragDown(-900));
      gesture.onVerticalDragEnd!(DragEndDetails());
      await tester.pumpAndSettle();

      expect(find.byType(SiteMediaViewerPage), findsOneWidget);
    });
  });

  group('share', () {
    /// Taps share against a resolution that is still in flight, so the
    /// blocking dialog gets a frame to itself before [gate] decides the
    /// outcome. Resolving synchronously would let the handler pop before
    /// the dialog was ever pushed.
    Future<void> tapShare(
      WidgetTester tester,
      Completer<ResolvedAssetResult> gate,
    ) async {
      await pumpViewer(
        tester,
        extraOverrides: [
          exportBytesProvider(first).overrideWith((ref) => gate.future),
        ],
      );

      await tester.tap(find.byTooltip('Share photo'));
      // No settle: the blocking dialog holds a looping progress indicator.
      await tester.pump();
      expect(
        find.byType(CircularProgressIndicator),
        findsOneWidget,
        reason: 'share should block behind a progress dialog while resolving',
      );
    }

    /// Lets the snack bar run its full auto-dismiss so no timer outlives
    /// the test.
    Future<void> drainSnackBar(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    testWidgets('an unresolvable item reports that it cannot be shared', (
      tester,
    ) async {
      final gate = Completer<ResolvedAssetResult>();
      await tapShare(tester, gate);

      gate.complete(
        const ResolvedAssetResult(status: ResolutionStatus.unavailable),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Dialog dismissed, failure announced, viewer still open behind it.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Cannot share this photo'), findsOneWidget);
      expect(find.byType(PhotoViewGallery), findsOneWidget);

      await drainSnackBar(tester);
    });

    testWidgets('a failure after resolution is reported, not swallowed', (
      tester,
    ) async {
      final gate = Completer<ResolvedAssetResult>();
      await tapShare(tester, gate);

      // Bytes resolve, so the handler proceeds to the temp-file write --
      // which fails here because path_provider has no platform
      // implementation under `flutter test`. That is the catch branch.
      gate.complete(
        ResolvedAssetResult(
          bytes: onePixelPng(),
          status: ResolutionStatus.resolved,
        ),
      );
      // The temp-file write is real async I/O, so the fake clock has to step
      // aside for it to fail.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('Failed to share:'), findsOneWidget);
      expect(find.byType(PhotoViewGallery), findsOneWidget);

      await drainSnackBar(tester);
    });
  });

  group('fullscreen mode (#1087)', () {
    final exitButton = find.byTooltip('Exit full screen');

    /// The viewer pushed over a host page, so Back and Esc have somewhere to
    /// go.
    Future<void> pumpOverHost(WidgetTester tester) async {
      await tester.pumpWidget(
        await mediaTestApp(
          overrides: [
            mediaForSiteProvider(
              'site-1',
            ).overrideWith((ref) async => [first, second]),
          ],
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SiteMediaViewerPage(
                    siteId: 'site-1',
                    initialMediaId: 'm1',
                    scope: SiteViewerScope.attachments,
                  ),
                ),
              ),
              child: const Text('Open viewer'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open viewer'));
      await tester.pumpAndSettle();
    }

    Future<void> tapPhoto(WidgetTester tester) async {
      await tester.tapAt(tester.getCenter(find.byType(PhotoViewGallery)));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
    }

    Future<void> enterFullscreen(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Full screen'));
      await tester.pump();
    }

    testWidgets('the Full screen button hides every overlay', (tester) async {
      await pumpViewer(tester);
      await enterFullscreen(tester);
      expect(find.text('1 / 2'), findsNothing);
      expect(find.text('Mooring line'), findsNothing);
      expect(find.byTooltip('Next media'), findsNothing);
      expect(find.byTooltip('Full screen'), findsNothing);
      expect(exitButton, findsNothing);
    });

    testWidgets('a tap reveals the exit button, which hides after 3 s', (
      tester,
    ) async {
      await pumpViewer(tester);
      await enterFullscreen(tester);
      await tapPhoto(tester);
      expect(exitButton, findsOneWidget);
      expect(find.text('1 / 2'), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      expect(exitButton, findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(exitButton, findsNothing);
    });

    testWidgets('the exit button returns to the normal viewer', (tester) async {
      await pumpViewer(tester);
      await enterFullscreen(tester);
      await tapPhoto(tester);
      await tester.tap(exitButton);
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('Mooring line'), findsOneWidget);
    });

    testWidgets('Esc and Back each leave fullscreen before closing', (
      tester,
    ) async {
      await pumpOverHost(tester);
      await enterFullscreen(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SiteMediaViewerPage), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);

      await enterFullscreen(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SiteMediaViewerPage), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SiteMediaViewerPage), findsNothing);
    });

    testWidgets('an emptied list leaves fullscreen by itself', (tester) async {
      final shrink = await pumpShrinkableViewer(tester, [
        first,
        second,
      ], initialMediaId: 'm1');
      await enterFullscreen(tester);

      shrink(const []);
      await tester.pumpAndSettle();
      expect(find.text('No photos available'), findsOneWidget);
      // Fullscreen's scope and the lock's guard both let Back through.
      final scopes = tester.widgetList<PopScope<Object?>>(
        find.byWidgetPredicate((w) => w is PopScope),
      );
      expect(scopes, isNotEmpty);
      expect(scopes.every((s) => s.canPop), isTrue);
    });
  });
}

/// A downward flick whose [DragEndDetails.primaryVelocity] and velocity
/// vector agree, as the framework asserts they must.
DragEndDetails _dragDown(double pixelsPerSecond) => DragEndDetails(
  velocity: Velocity(pixelsPerSecond: Offset(0, pixelsPerSecond)),
  primaryVelocity: pixelsPerSecond,
);

/// The overlay's timestamp line, built from the default unit preferences the
/// test harness installs: 'MMM d, yyyy' dates and 12-hour times.
///
/// The connector is hard-coded rather than read from l10n because both hosts
/// above pin `Locale('en')`, whose `formatter_connector_at` is the literal
/// "at"; a translated connector would mean a different expected string, not a
/// different assertion. The date and time patterns are spelled out for the
/// same reason UnitFormatter spells them out: `DateFormat.jm()` puts a narrow
/// no-break space before the meridiem, and UnitFormatter's pattern-derived
/// time does not.
String _metadataLine(DateTime takenAt) =>
    '${DateFormat('MMM d, yyyy').format(takenAt)} at '
    '${DateFormat('h:mm a').format(takenAt)}';
