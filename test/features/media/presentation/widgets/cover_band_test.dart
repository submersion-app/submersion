import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/media/presentation/widgets/cover_band.dart';
import 'package:submersion/features/media/presentation/widgets/cover_chooser_sheet.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';

import '../support/media_widget_harness.dart';

/// The cover band and the chooser (issue #2023).
void main() {
  final photo = testMediaItem(id: 'm1', siteId: 's1');

  Future<void> pumpBand(
    WidgetTester tester, {
    MediaItem? item,
    String? title = 'Salt Pier',
    VoidCallback? onTap,
    List<Widget> actions = const [],
    double width = 390,
    int titleMaxLines = 1,
  }) async {
    tester.view.physicalSize = Size(width * 2, 900 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      await mediaTestApp(
        home: Scaffold(
          body: Column(
            children: [
              CoverBand(
                item: item ?? photo,
                title: title,
                onTap: onTap,
                actions: actions,
                titleMaxLines: titleMaxLines,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('band shows the title over the photo', (tester) async {
    await pumpBand(tester);
    expect(find.byType(MediaItemView), findsOneWidget);
    expect(find.text('Salt Pier'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Cover photo')), findsWidgets);
  });

  // A video resolves to its raw file unless a thumbnail is asked for, and
  // the raw file draws only the video placeholder (issue #5767): the band
  // must ask for the poster frame. A photo keeps its sharper original.
  testWidgets('a video band draws the poster frame, a photo the original', (
    tester,
  ) async {
    await pumpBand(tester);
    expect(
      tester.widget<MediaItemView>(find.byType(MediaItemView)).thumbnail,
      isFalse,
    );
    await pumpBand(
      tester,
      item: testMediaItem(id: 'v1', mediaType: MediaType.video),
    );
    expect(
      tester.widget<MediaItemView>(find.byType(MediaItemView)).thumbnail,
      isTrue,
    );
  });

  // A resize (a window or pane dragged on desktop) must not resolve the
  // cover again on every pixel: for a video that is a fresh poster request
  // each frame (issue #5767). The decode width moves in steps.
  testWidgets('the decode size moves in steps as the band widens', (
    tester,
  ) async {
    Size? target() =>
        tester.widget<MediaItemView>(find.byType(MediaItemView)).targetSize;
    final video = testMediaItem(id: 'v1', mediaType: MediaType.video);
    await pumpBand(tester, item: video, width: 390);
    final narrow = target();
    await pumpBand(tester, item: video, width: 400);
    expect(target(), narrow);
    await pumpBand(tester, item: video, width: 700);
    expect(target()!.width, greaterThan(narrow!.width));
    expect(target()!.width, greaterThanOrEqualTo(700));
  });

  testWidgets('a long title stays on one line at 320 px', (tester) async {
    await pumpBand(
      tester,
      width: 320,
      title: 'The Lesser Antilles Marine Park Northern Reef Wall Mooring 14',
    );
    expect(tester.takeException(), isNull);
    final text = tester.widget<Text>(find.textContaining('Lesser Antilles'));
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
  });

  // A title allowed a second line (Site Details beside the map, issue
  // #5906) starts higher up the band: the scrim reaches up with it, so its
  // top line is as dark behind it as a one-line title's is.
  testWidgets('the scrim reaches up to a two-line title', (tester) async {
    const long =
        'The Lesser Antilles Marine Park Northern Reef Wall Mooring 14';

    /// The scrim's alpha behind the title's top edge.
    double alphaAtTitleTop() {
      final band = tester.getRect(find.byType(CoverBand));
      final title = tester.getRect(find.textContaining('Lesser Antilles'));
      final scrim =
          tester
                  .widgetList<DecoratedBox>(
                    find.descendant(
                      of: find.byType(CoverBand),
                      matching: find.byType(DecoratedBox),
                    ),
                  )
                  .map((d) => d.decoration)
                  .whereType<BoxDecoration>()
                  .firstWhere((d) => d.gradient is LinearGradient)
                  .gradient!
              as LinearGradient;
      final reach = scrim.stops!.last * band.height;
      final up = band.bottom - title.top;
      final bottomAlpha = scrim.colors.first.a;
      return up >= reach ? 0 : bottomAlpha * (1 - up / reach);
    }

    await pumpBand(tester, title: long);
    final oneLine = alphaAtTitleTop();
    await pumpBand(tester, title: long, titleMaxLines: 2);
    expect(
      tester.getSize(find.textContaining('Lesser Antilles')).height,
      greaterThan(30),
      reason: 'the title wraps to two lines',
    );
    expect(alphaAtTitleTop(), greaterThanOrEqualTo(oneLine - 0.02));
  });

  testWidgets('tapping the band calls onTap', (tester) async {
    var taps = 0;
    await pumpBand(tester, onTap: () => taps++);
    await tester.tap(find.byType(CoverBand));
    expect(taps, 1);
  });

  testWidgets('the band is a fixed height whatever the photo', (tester) async {
    await pumpBand(tester);
    final phone = tester.getSize(find.byType(CoverBand)).height;
    await pumpBand(tester, width: 1200);
    final desktop = tester.getSize(find.byType(CoverBand)).height;
    expect(phone, greaterThanOrEqualTo(120));
    expect(desktop, greaterThan(phone));
    expect(desktop, lessThanOrEqualTo(240));
  });

  testWidgets('edit actions offer choose, and remove only with a cover', (
    tester,
  ) async {
    var chose = 0;
    var removed = 0;
    Future<void> pumpActions(bool hasCover) async => tester.pumpWidget(
      await mediaTestApp(
        home: Scaffold(
          body: CoverEditActions(
            hasCover: hasCover,
            onChoose: () => chose++,
            onRemove: () => removed++,
          ),
        ),
      ),
    );
    await pumpActions(false);
    expect(find.text('Choose cover photo'), findsOneWidget);
    expect(find.text('Remove cover photo'), findsNothing);

    await pumpActions(true);
    await tester.tap(find.text('Choose cover photo'));
    await tester.tap(find.text('Remove cover photo'));
    expect((chose, removed), (1, 1));
  });

  group('chooser', () {
    Future<String?> open(
      WidgetTester tester,
      List<String> ids, {
      Set<String> videos = const {},
      String? currentId,
      Future<void> Function()? then,
      bool fails = false,
    }) async {
      String? picked = 'unset';
      await tester.pumpWidget(
        await mediaTestApp(
          overrides: [
            coverCandidatesProvider((
              owner: CoverOwner.site,
              ownerId: 's1',
            )).overrideWith((ref) async {
              if (fails) throw StateError('database is locked');
              return [
                for (final id in ids)
                  testMediaItem(
                    id: id,
                    mediaType: videos.contains(id)
                        ? MediaType.video
                        : MediaType.photo,
                  ),
              ];
            }),
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => picked = await showCoverChooserSheet(
                  context,
                  owner: CoverOwner.site,
                  ownerId: 's1',
                  currentId: currentId,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await then?.call();
      await tester.pumpAndSettle();
      return picked;
    }

    testWidgets('picking a photo returns its id', (tester) async {
      final picked = await open(tester, [
        'm1',
        'm2',
      ], then: () => tester.tap(find.byKey(const ValueKey('cover-choice-m2'))));
      expect(picked, 'm2');
    });

    // Videos can be covers (issue #5767).
    testWidgets('picking a video returns its id', (tester) async {
      final picked = await open(
        tester,
        ['m1', 'v1'],
        videos: {'v1'},
        then: () => tester.tap(find.byKey(const ValueKey('cover-choice-v1'))),
      );
      expect(picked, 'v1');
    });

    // The badge tells a video's poster frame from a photo, as the media
    // grid does.
    testWidgets('only video choices show the video badge', (tester) async {
      await open(tester, ['m1', 'v1'], videos: {'v1'});
      Finder badgeIn(String id) => find.descendant(
        of: find.byKey(ValueKey('cover-choice-$id')),
        matching: find.byIcon(Icons.videocam),
      );
      expect(badgeIn('v1'), findsOneWidget);
      expect(badgeIn('m1'), findsNothing);
    });

    // A screen reader hears which tiles are videos and which is the cover.
    testWidgets('tiles name their type and mark the current cover', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester, ['m1', 'v1'], videos: {'v1'}, currentId: 'v1');
      expect(
        tester.getSemantics(find.byKey(const ValueKey('cover-choice-v1'))),
        matchesSemantics(
          label: 'Video',
          isSelected: true,
          hasSelectedState: true,
          isButton: true,
          hasTapAction: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      expect(
        tester.getSemantics(find.byKey(const ValueKey('cover-choice-m1'))),
        matchesSemantics(
          label: 'Photo',
          hasSelectedState: true,
          isButton: true,
          hasTapAction: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('no photos shows the empty state', (tester) async {
      await open(tester, const []);
      expect(find.text('Choose a cover photo'), findsOneWidget);
      expect(
        find.text('Add photos or videos to choose a cover photo'),
        findsOneWidget,
      );
    });

    // A failed read is not an empty site: telling the diver to add photos
    // would send them to import duplicates.
    testWidgets('a failed read says so, not that there are no photos', (
      tester,
    ) async {
      await open(tester, const [], fails: true);
      expect(find.text('Error loading media'), findsOneWidget);
      expect(
        find.text('Add photos or videos to choose a cover photo'),
        findsNothing,
      );
    });
  });
}
