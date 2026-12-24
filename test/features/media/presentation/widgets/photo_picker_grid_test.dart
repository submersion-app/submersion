// Issue #5178: the Select Photos grid showed every photo squashed into a
// square. It now lays the gallery out in justified rows, as the media library
// does, each tile at the shape of the photo or video it shows.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/widgets/photo_picker_grid.dart';
import 'package:submersion/features/media/presentation/widgets/photo_picker_thumbnail.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A gallery whose thumbnails are [thumbnails] by asset id, or none.
class _ThumbnailService implements PhotoPickerService {
  _ThumbnailService([this.thumbnails = const {}]);

  final Map<String, Uint8List> thumbnails;

  /// Every size a thumbnail was asked for at, in order.
  final List<int> requestedSizes = [];

  @override
  Future<Uint8List?> getThumbnail(String assetId, {int size = 200}) async {
    requestedSizes.add(size);
    return thumbnails[assetId];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AssetInfo _asset(
  String id,
  int width,
  int height, {
  int orientation = 0,
  AssetType type = AssetType.image,
  int? durationSeconds,
}) => AssetInfo(
  id: id,
  type: type,
  durationSeconds: durationSeconds,
  createDateTime: DateTime.utc(2024, 1, 1, 10),
  width: width,
  height: height,
  orientation: orientation,
);

Uint8List _png(int width, int height) =>
    Uint8List.fromList(img.encodePng(img.Image(width: width, height: height)));

Future<void> _pumpGrid(
  WidgetTester tester,
  List<AssetInfo> assets, {
  Map<String, Uint8List> thumbnails = const {},
  ValueChanged<int>? onItemTap,
  Set<String> alreadyLinkedIds = const {},
  Key? gridKey,
  bool settle = true,
  _ThumbnailService? service,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        photoPickerServiceProvider.overrideWithValue(
          service ?? _ThumbnailService(thumbnails),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 800,
            child: PhotoPickerGrid(
              gridKey: gridKey,
              assets: assets,
              selectedIds: const {},
              alreadyLinkedIds: alreadyLinkedIds,
              onSelectionChanged: (_) {},
              onItemTap: onItemTap ?? (_) {},
            ),
          ),
        ),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

/// Gives the real image decode real time, until [assetId]'s tile turns
/// portrait or a limit far beyond a loaded runner's decode.
Future<void> _waitForPortrait(WidgetTester tester, String assetId) async {
  for (var i = 0; i < 200; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    if (_tileAspect(tester, assetId) < 1) break;
  }
  await tester.pumpAndSettle();
}

/// The width over height of the tile showing [assetId].
double _tileAspect(WidgetTester tester, String assetId) {
  final size = tester.getSize(
    find.byWidgetPredicate(
      (w) => w is PhotoPickerThumbnail && w.asset.id == assetId,
    ),
  );
  return size.width / size.height;
}

void main() {
  testWidgets('lays each photo out at its own shape, not a square', (
    tester,
  ) async {
    await _pumpGrid(tester, [
      _asset('landscape', 4000, 3000),
      _asset('portrait', 3000, 4000),
      _asset('square', 3000, 3000),
    ]);

    expect(_tileAspect(tester, 'landscape'), closeTo(4 / 3, 0.01));
    expect(_tileAspect(tester, 'portrait'), closeTo(3 / 4, 0.01));
    expect(_tileAspect(tester, 'square'), closeTo(1, 0.01));
  });

  testWidgets('a phone-width pane rows about as many photos as the old '
      'four squares', (tester) async {
    await _pumpGrid(tester, [
      for (var i = 0; i < 12; i++) _asset('s$i', 3000, 3000),
    ]);

    final tops = [
      for (final element in find.byType(PhotoPickerThumbnail).evaluate())
        (element.renderObject! as RenderBox)
            .localToGlobal(Offset.zero)
            .dy
            .roundToDouble(),
    ];
    // Square photos across a 400 px pane: four to a row, as before.
    expect(tops.where((top) => top == tops.first).length, 4);
  });

  test('rows stop growing at the cap on a wide pane', () {
    expect(photoPickerRowHeight(2000), kPhotoPickerRowHeight);
    expect(photoPickerRowHeight(392), closeTo(95, 0.5));
  });

  testWidgets('fills each closed row to the pane width', (tester) async {
    await _pumpGrid(tester, [
      for (var i = 0; i < 12; i++) _asset('p$i', 4000, 3000),
    ]);

    // 4 px of padding on each side of a 400 px pane.
    final first = tester.getTopLeft(find.byType(PhotoPickerThumbnail).first);
    expect(first.dx, closeTo(4, 0.5));
    final rowTops = <double>{};
    var rightmost = 0.0;
    for (final element in find.byType(PhotoPickerThumbnail).evaluate()) {
      final box = element.renderObject! as RenderBox;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.top.roundToDouble() == first.dy.roundToDouble()) {
        rightmost = rect.right > rightmost ? rect.right : rightmost;
      }
      rowTops.add(rect.top.roundToDouble());
    }
    expect(rowTops.length, greaterThan(1));
    expect(rightmost, closeTo(396, 0.5));
  });

  testWidgets('a photo stored sideways lays out turned', (tester) async {
    await _pumpGrid(tester, [_asset('turned', 4000, 3000, orientation: 90)]);

    expect(_tileAspect(tester, 'turned'), closeTo(3 / 4, 0.01));
  });

  testWidgets('asks the gallery for thumbnails as large as a tall row needs', (
    tester,
  ) async {
    final service = _ThumbnailService();
    await _pumpGrid(tester, [_asset('a', 4000, 3000)], service: service);

    expect(service.requestedSizes, [kPhotoPickerGridThumbnailEdge]);
  });

  testWidgets('decodes the thumbnail keeping its shape', (tester) async {
    await _pumpGrid(
      tester,
      [_asset('landscape', 4000, 3000)],
      thumbnails: {'landscape': _png(40, 30)},
    );

    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image as ResizeImage;
    expect(provider.policy, ResizeImagePolicy.fit);
    expect(provider.allowUpscaling, isFalse);
  });

  testWidgets('learns the shape of a thumbnail that disagrees with the '
      'stored size', (tester) async {
    // A container size with no rotation applied, as a desktop file dialog
    // reports a portrait phone photo: the decoded thumbnail is the truth.
    await _pumpGrid(
      tester,
      [_asset('rotated', 4000, 3000)],
      thumbnails: {'rotated': _png(30, 40)},
    );
    expect(_tileAspect(tester, 'rotated'), closeTo(4 / 3, 0.01));

    await _waitForPortrait(tester, 'rotated');

    expect(_tileAspect(tester, 'rotated'), closeTo(3 / 4, 0.01));
  });

  testWidgets('a tile that is gone holds on to no pixels', (tester) async {
    await _pumpGrid(
      tester,
      [_asset('rotated', 4000, 3000)],
      thumbnails: {'rotated': _png(30, 40)},
    );
    await _waitForPortrait(tester, 'rotated');
    final mine = tester
        .widgetList<RawImage>(find.byType(RawImage))
        .singleWhere((raw) => raw.image != null)
        .image!
        .clone();
    addTearDown(mine.dispose);

    await tester.pumpWidget(const SizedBox.shrink());
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await tester.pump();
    await tester.pump();

    // Only this test's own.
    expect(mine.debugGetOpenHandleStackTraces(), hasLength(1));
  });

  testWidgets('a tap outside selection mode reports the tapped index', (
    tester,
  ) async {
    final taps = <int>[];
    await _pumpGrid(tester, [
      _asset('a', 4000, 3000),
      _asset('b', 3000, 4000),
    ], onItemTap: taps.add);

    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is PhotoPickerThumbnail && w.asset.id == 'b',
      ),
    );
    expect(taps, [1]);
  });

  testWidgets('a video keeps its camera mark and running time', (tester) async {
    await _pumpGrid(tester, [
      _asset('clip', 1920, 1080, type: AssetType.video, durationSeconds: 65),
    ]);

    expect(find.byIcon(Icons.videocam), findsOneWidget);
    expect(find.text('1:05'), findsOneWidget);
    expect(_tileAspect(tester, 'clip'), closeTo(16 / 9, 0.01));
  });

  testWidgets('an asset already on the dive is marked as linked', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pumpGrid(
      tester,
      [_asset('linked', 4000, 3000)],
      alreadyLinkedIds: {'linked'},
    );

    expect(find.byIcon(Icons.link), findsOneWidget);
    expect(
      find.bySemanticsLabel('Photo already linked to this dive'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('a learned shape is kept when the album changes', (tester) async {
    final assets = [_asset('rotated', 4000, 3000)];
    final thumbnails = {'rotated': _png(30, 40)};
    await _pumpGrid(
      tester,
      assets,
      thumbnails: thumbnails,
      gridKey: const ValueKey('all'),
    );
    await _waitForPortrait(tester, 'rotated');
    expect(_tileAspect(tester, 'rotated'), closeTo(3 / 4, 0.01));

    // A fresh drag-select grid, as an album switch gives: its first frame
    // already has the learned shape, with no relayout after the decode.
    await _pumpGrid(
      tester,
      assets,
      thumbnails: thumbnails,
      gridKey: const ValueKey('GoPro'),
      settle: false,
    );
    expect(_tileAspect(tester, 'rotated'), closeTo(3 / 4, 0.01));
  });
}
