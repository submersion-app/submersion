import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/widgets/color_corrected.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/media/presentation/widgets/media_viewer_photo.dart';
import 'package:submersion/features/media/presentation/widgets/media_viewer_still_loading.dart';
import 'package:submersion/features/media/presentation/widgets/unavailable_media_placeholder.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../support/media_widget_harness.dart';

/// Answers only when told to, so a test can stop a photo mid-load.
class _HeldResolver implements MediaSourceResolver {
  Completer<MediaSourceData> full = Completer();
  Completer<MediaSourceData> thumbnail = Completer();
  int fullCalls = 0;
  int thumbnailCalls = 0;

  @override
  MediaSourceType get sourceType => MediaSourceType.localFile;
  @override
  bool canResolveOnThisDevice(MediaItem item) => true;
  @override
  Future<MediaSourceData> resolve(MediaItem item) {
    fullCalls++;
    return full.future;
  }

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) {
    thumbnailCalls++;
    return thumbnail.future;
  }

  @override
  Future<VerifyResult> verify(MediaItem item) async => VerifyResult.available;
}

Uint8List _png(int width, int height) =>
    Uint8List.fromList(img.encodePng(img.Image(width: width, height: height)));

BytesData _bytes(int width, int height) =>
    BytesData(bytes: _png(width, height));

/// A photo in the full-size viewer shows its thumbnail while the full image
/// loads (issue #3338).
void main() {
  late Directory dir;
  late _HeldResolver resolver;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('viewer_photo_test');
    resolver = _HeldResolver();
  });

  tearDown(() async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await dir.delete(recursive: true);
  });

  File pngFile(String name, int width, int height) =>
      File(p.join(dir.path, name))..writeAsBytesSync(_png(width, height));

  Future<void> show(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(),
          mediaSourceResolverRegistryProvider.overrideWithValue(
            MediaSourceResolverRegistry({MediaSourceType.localFile: resolver}),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: child),
        ),
      ),
    );
  }

  /// Lets answers land and images decode, which is real I/O. How long that
  /// takes depends on the machine, so a test that needs a result on screen
  /// says which with [until].
  Future<void> settle(
    WidgetTester tester, {
    bool Function(WidgetTester tester)? until,
  }) async {
    for (var i = 0; i < 400; i++) {
      if (i >= 8 && (until == null || until(tester))) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
  }

  final standIn = find.byKey(const ValueKey('viewer_stand_in'));

  Finder within(Finder of, Type type) =>
      find.descendant(of: of, matching: find.byType(type));

  /// The images drawn under [of], decoded ones only.
  List<RawImage> drawnIn(WidgetTester tester, Finder of) => tester
      .widgetList<RawImage>(within(of, RawImage))
      .where((raw) => raw.image != null)
      .toList();

  double standInOpacity(WidgetTester tester) =>
      tester.widget<Opacity>(within(standIn, Opacity).first).opacity;

  final photo = find.byType(MediaViewerPhoto);

  bool tileDrawn(WidgetTester tester) =>
      drawnIn(tester, find.byType(MaterialApp)).isNotEmpty;

  bool thumbnailShown(WidgetTester tester) =>
      drawnIn(tester, standIn).isNotEmpty &&
      (within(standIn, Opacity).evaluate().isEmpty ||
          standInOpacity(tester) == 1);

  bool photoShown(WidgetTester tester) =>
      standIn.evaluate().isEmpty && drawnIn(tester, photo).isNotEmpty;

  bool messageShown(WidgetTester tester) =>
      within(photo, UnavailableMediaPlaceholder).evaluate().isNotEmpty;

  bool labelShown(WidgetTester tester) =>
      within(photo, MediaViewerStillLoading).evaluate().isNotEmpty;

  testWidgets('a thumbnail in memory shows on the first frame', (tester) async {
    final item = testMediaItem();
    resolver.thumbnail.complete(FileData(file: pngFile('t.png', 40, 30)));
    await show(
      tester,
      Center(
        child: SizedBox.square(
          dimension: 100,
          child: MediaItemView(
            item: item,
            thumbnail: true,
            targetSize: const Size(200, 200),
          ),
        ),
      ),
    );
    await settle(tester, until: tileDrawn);
    expect(resolver.thumbnailCalls, 1);
    await show(tester, const SizedBox.shrink());

    await show(tester, MediaViewerPhoto(item: item));

    expect(drawnIn(tester, standIn), hasLength(1));
    await settle(tester);
    expect(resolver.thumbnailCalls, 1, reason: 'memory had it');
  });

  testWidgets('with none in memory it asks for one, unseen until decoded', (
    tester,
  ) async {
    await show(tester, MediaViewerPhoto(item: testMediaItem()));
    await settle(tester);

    expect(resolver.thumbnailCalls, 1);
    expect(standInOpacity(tester), 0);

    resolver.thumbnail.complete(_bytes(40, 30));
    await settle(tester, until: thumbnailShown);

    expect(drawnIn(tester, standIn), hasLength(1));
    expect(standInOpacity(tester), 1);
  });

  testWidgets('the full image replaces the stand-in', (tester) async {
    resolver.thumbnail.complete(_bytes(40, 30));
    await show(tester, MediaViewerPhoto(item: testMediaItem()));
    await settle(tester, until: thumbnailShown);
    expect(standIn, findsOneWidget);

    resolver.full.complete(_bytes(120, 90));
    await settle(tester, until: photoShown);

    expect(standIn, findsNothing);
    expect(drawnIn(tester, photo).single.image!.width, 120);
  });

  testWidgets('a full image already in memory asks for no thumbnail', (
    tester,
  ) async {
    final item = testMediaItem();
    resolver.full.complete(FileData(file: pngFile('f.png', 120, 90)));
    await show(tester, MediaViewerPhoto(item: item));
    await settle(tester, until: photoShown);
    expect(drawnIn(tester, photo), hasLength(1));
    final before = resolver.thumbnailCalls;
    await show(tester, const SizedBox.shrink());
    resolver.full = Completer();

    await show(tester, MediaViewerPhoto(item: item));
    await settle(tester, until: photoShown);

    expect(drawnIn(tester, photo), hasLength(1));
    expect(resolver.thumbnailCalls, before);
  });

  testWidgets('a thumbnail that cannot be had leaves the page black', (
    tester,
  ) async {
    resolver.thumbnail.complete(
      const UnavailableData(kind: UnavailableKind.notFound),
    );
    await show(tester, MediaViewerPhoto(item: testMediaItem()));
    await settle(tester);

    expect(standInOpacity(tester), 0);
  });

  testWidgets('a full image that cannot be had shows its message alone', (
    tester,
  ) async {
    resolver.thumbnail.complete(_bytes(40, 30));
    await show(tester, MediaViewerPhoto(item: testMediaItem()));
    await settle(tester, until: thumbnailShown);

    resolver.full.complete(
      const UnavailableData(kind: UnavailableKind.notFound),
    );
    await settle(
      tester,
      until: (t) => messageShown(t) && standIn.evaluate().isEmpty,
    );

    expect(standIn, findsNothing);
    expect(find.byType(UnavailableMediaPlaceholder), findsOneWidget);
  });

  for (final (name, item) in [
    ('an orphaned row', testMediaItem(isOrphaned: true)),
    ('a video', testMediaItem(mediaType: MediaType.video)),
    ('a document', testMediaItem(mediaType: MediaType.document)),
  ]) {
    testWidgets('$name gets no stand-in', (tester) async {
      resolver.thumbnail.complete(_bytes(40, 30));
      await show(tester, MediaViewerPhoto(item: item));
      await settle(tester);

      expect(standIn, findsNothing);
      expect(resolver.thumbnailCalls, 0);
    });
  }

  group('when the full image is slow', () {
    const slow = UnavailableData(kind: UnavailableKind.stillFetching);
    final label = find.text('Still loading. Tap to retry.');
    final greyTile = find.byType(UnavailableMediaPlaceholder);

    testWidgets('the thumbnail stays, with a label below it', (tester) async {
      final semantics = tester.ensureSemantics();
      resolver
        ..thumbnail.complete(_bytes(160, 30))
        ..full.complete(slow);
      await show(tester, MediaViewerPhoto(item: testMediaItem()));
      await settle(tester, until: labelShown);

      expect(drawnIn(tester, standIn), hasLength(1));
      expect(standInOpacity(tester), 1);
      expect(greyTile, findsNothing);
      // Drawn 150 high in the middle of a page of 600, so it ends at 375.
      expect(tester.getRect(label).top, inInclusiveRange(375, 410));
      expect(tester.getCenter(label).dx, closeTo(400, 20));
      expect(
        tester.getSemantics(label),
        matchesSemantics(
          label: 'Still loading. Tap to retry.',
          isButton: true,
          hasTapAction: true,
        ),
      );
      semantics.dispose();
    });

    testWidgets('one that was in memory stays too', (tester) async {
      final item = testMediaItem();
      resolver.thumbnail.complete(FileData(file: pngFile('t.png', 160, 30)));
      await show(
        tester,
        MediaItemView(
          item: item,
          thumbnail: true,
          targetSize: const Size(200, 200),
        ),
      );
      await settle(tester, until: tileDrawn);
      resolver.full.complete(slow);

      await show(tester, MediaViewerPhoto(item: item));
      await settle(tester, until: labelShown);

      expect(drawnIn(tester, standIn), hasLength(1));
      expect(greyTile, findsNothing);
      expect(tester.getRect(label).top, inInclusiveRange(375, 410));
    });

    testWidgets('a tall photo has the label over its lower part', (
      tester,
    ) async {
      resolver
        ..thumbnail.complete(_bytes(30, 90))
        ..full.complete(slow);
      await show(tester, MediaViewerPhoto(item: testMediaItem()));
      await settle(tester, until: labelShown);

      expect(greyTile, findsNothing);
      // Clear of the date and tags the viewers show along the bottom.
      expect(tester.getRect(label).bottom, inInclusiveRange(300, 450));
    });

    testWidgets('a narrow page wraps a long label', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      resolver
        ..thumbnail.complete(_bytes(80, 30))
        ..full.complete(slow);
      await show(tester, MediaViewerPhoto(item: testMediaItem()));
      await settle(tester, until: labelShown);

      expect(tester.takeException(), isNull);
      expect(greyTile, findsNothing);
      expect(tester.getRect(label).left, greaterThanOrEqualTo(0));
      expect(tester.getRect(label).right, lessThanOrEqualTo(320));
    });

    testWidgets('with no thumbnail the grey tile shows', (tester) async {
      resolver.full.complete(slow);
      await show(tester, MediaViewerPhoto(item: testMediaItem()));
      await settle(tester, until: messageShown);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('viewer_full_image')),
          matching: greyTile,
        ),
        findsOneWidget,
      );

      // One that comes late takes the tile's place.
      resolver.thumbnail.complete(_bytes(40, 30));
      await settle(tester, until: labelShown);

      expect(greyTile, findsNothing);
      expect(label, findsOneWidget);
      expect(standInOpacity(tester), 1);
    });

    testWidgets('a tap on the label tries again', (tester) async {
      resolver
        ..thumbnail.complete(_bytes(40, 30))
        ..full.complete(slow);
      await show(tester, MediaViewerPhoto(item: testMediaItem()));
      await settle(tester, until: labelShown);
      resolver.full = Completer();

      await tester.tap(label);
      await settle(tester);

      // Gone while it tries, so the tap is seen to have done something.
      expect(resolver.fullCalls, 2);
      expect(label, findsNothing);
      expect(standInOpacity(tester), 1);

      resolver.full.complete(_bytes(120, 90));
      await settle(tester, until: photoShown);
      expect(standIn, findsNothing);
      expect(drawnIn(tester, photo).single.image!.width, 120);
    });
  });

  testWidgets('only the full image reports a size', (tester) async {
    final sizes = <Size>[];
    resolver.thumbnail.complete(_bytes(40, 30));
    await show(
      tester,
      MediaViewerPhoto(item: testMediaItem(), onImageSize: sizes.add),
    );
    await settle(tester, until: thumbnailShown);
    expect(drawnIn(tester, standIn), hasLength(1));
    expect(sizes, isEmpty);

    resolver.full.complete(_bytes(120, 90));
    await settle(tester, until: (_) => sizes.isNotEmpty);

    expect(sizes, [const Size(120, 90)]);
  });

  testWidgets('the stand-in fills the rectangle the full image will', (
    tester,
  ) async {
    /// Where the one decoded image under [of] lands on screen.
    Rect drawnRect(Finder of) {
      final image = find.descendant(
        of: of,
        matching: find.byWidgetPredicate(
          (w) => w is RawImage && w.image != null,
        ),
      );
      final raw = tester.widget<RawImage>(image);
      final pixels = Size(
        raw.image!.width.toDouble(),
        raw.image!.height.toDouble(),
      );
      final box = tester.getRect(image);
      final fitted = applyBoxFit(raw.fit!, pixels, box.size);
      return Alignment.center.inscribe(fitted.destination, box);
    }

    resolver.thumbnail.complete(_bytes(30, 90));
    await show(tester, MediaViewerPhoto(item: testMediaItem()));
    await settle(tester, until: thumbnailShown);
    final thumbnail = drawnRect(standIn);

    resolver.full.complete(_bytes(300, 900));
    await settle(tester, until: photoShown);

    expect(drawnRect(photo), thumbnail);
    expect(thumbnail.height, 600);
  });

  for (final key in ['viewer_full_image', 'viewer_stand_in']) {
    testWidgets('a web image in $key does not fade', (tester) async {
      // Made here, not in setUp, so pumping alone delivers the answer and no
      // real time passes for the image to be fetched in.
      final web = NetworkData(
        url: Uri.parse('https://example.invalid/photo.jpg'),
      );
      resolver
        ..full = (Completer()..complete(web))
        ..thumbnail = (Completer()..complete(web));
      await show(tester, MediaViewerPhoto(item: testMediaItem()));
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }

      // Either is shown, or uncovered, once it has decoded. The photo fading
      // in then would start from the black page, and a tile's placeholder
      // fading out would cover it.
      final image = tester.widget<CachedNetworkImage>(
        within(find.byKey(ValueKey(key)), CachedNetworkImage),
      );
      expect(image.fadeInDuration, Duration.zero);
      expect(image.fadeOutDuration, Duration.zero);
    });
  }

  testWidgets('a page that is gone holds on to no pixels', (tester) async {
    resolver.full.complete(_bytes(120, 90));
    await show(tester, MediaViewerPhoto(item: testMediaItem()));
    await settle(tester, until: photoShown);
    final mine = drawnIn(tester, photo).single.image!.clone();
    addTearDown(mine.dispose);

    await show(tester, const SizedBox.shrink());
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await settle(tester);

    // This test's handle and the one Flutter's image stream keeps, which a
    // bare Image leaves too.
    expect(mine.debugGetOpenHandleStackTraces()!.length, lessThanOrEqualTo(2));
  });

  testWidgets('a row re-linked mid-load drops the old picture', (tester) async {
    final item = testMediaItem();
    resolver.thumbnail.complete(FileData(file: pngFile('old.png', 40, 30)));
    await show(
      tester,
      MediaItemView(
        item: item,
        thumbnail: true,
        targetSize: const Size(200, 200),
      ),
    );
    await settle(tester, until: tileDrawn);
    await show(tester, MediaViewerPhoto(item: item));
    expect(drawnIn(tester, standIn), hasLength(1));

    resolver.thumbnail = Completer();
    await show(
      tester,
      MediaViewerPhoto(item: item.copyWith(localPath: p.join(dir.path, 'new'))),
    );
    expect(drawnIn(tester, photo), isEmpty);

    await settle(tester);
    expect(resolver.thumbnailCalls, 2, reason: 'the new file has its own');
  });

  testWidgets('a thumbnail asked for goes when the row is re-linked', (
    tester,
  ) async {
    final item = testMediaItem();
    resolver.thumbnail.complete(_bytes(40, 30));
    await show(tester, MediaViewerPhoto(item: item));
    await settle(tester, until: thumbnailShown);
    expect(standInOpacity(tester), 1);

    resolver.thumbnail = Completer();
    await show(
      tester,
      MediaViewerPhoto(item: item.copyWith(localPath: p.join(dir.path, 'new'))),
    );
    expect(drawnIn(tester, photo), isEmpty);

    // Its own cannot be had: the page stays black, with no tile saying so.
    resolver.thumbnail.complete(
      const UnavailableData(kind: UnavailableKind.notFound),
    );
    await settle(tester);
    expect(standInOpacity(tester), 0);
  });

  testWidgets('another photo on the same page starts afresh', (tester) async {
    resolver.thumbnail.complete(_bytes(40, 30));
    await show(tester, MediaViewerPhoto(item: testMediaItem(id: 'a')));
    await settle(tester, until: thumbnailShown);
    expect(drawnIn(tester, photo), hasLength(1));

    resolver.thumbnail = Completer();
    await show(tester, MediaViewerPhoto(item: testMediaItem(id: 'b')));
    await settle(tester);

    expect(drawnIn(tester, photo), isEmpty);
    expect(resolver.thumbnailCalls, 2, reason: 'b asks for its own');
  });

  testWidgets('a page gone before its thumbnail arrives does not throw', (
    tester,
  ) async {
    await show(tester, MediaViewerPhoto(item: testMediaItem()));
    // Gone before the first frame's end is acted on, then again mid-request.
    await show(tester, const SizedBox.shrink());
    await show(tester, MediaViewerPhoto(item: testMediaItem()));
    await settle(tester);
    await show(tester, const SizedBox.shrink());

    resolver.thumbnail.complete(_bytes(40, 30));
    resolver.full.complete(_bytes(120, 90));
    await settle(tester);

    expect(tester.takeException(), isNull);
  });

  testWidgets('the hidden thumbnail takes no taps and is not read out', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    resolver.thumbnail.complete(
      const UnavailableData(kind: UnavailableKind.stillFetching),
    );
    await show(tester, MediaViewerPhoto(item: testMediaItem()));
    await settle(tester, until: messageShown);
    // The tile under there would fetch again on a tap.
    expect(within(standIn, UnavailableMediaPlaceholder), findsOneWidget);

    await tester.tapAt(tester.getCenter(photo));
    await settle(tester);

    expect(resolver.thumbnailCalls, 1);
    expect(
      find.descendant(
        of: standIn,
        matching: find.bySemanticsLabel(RegExp('.+')),
      ),
      findsNothing,
    );
    semantics.dispose();
  });

  testWidgets('the stand-in is drawn with the row\'s colour adjustment', (
    tester,
  ) async {
    final item = testMediaItem();
    resolver.thumbnail.complete(_bytes(40, 30));
    await show(tester, MediaViewerPhoto(item: item));
    await settle(tester, until: thumbnailShown);

    final corrected = tester.widget<ColorCorrected>(
      within(standIn, ColorCorrected),
    );
    expect(corrected.item, same(item));
  });
}
