import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/features/buddies/presentation/providers/buddy_tagged_photo_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_tagged_photo_sheet.dart';
import 'package:submersion/features/media/data/repositories/media_color_adjustment_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/color/color_adjustment.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/color_correction_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/core/providers/provider.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../media/presentation/support/capturing_media_repository.dart';
import '../../../media_store/support/fake_local_file_resolver.dart';

/// Dive data for the automatic colour fix that cannot be read.
class _BrokenColours implements MediaColorAdjustmentRepository {
  @override
  Future<MediaEnrichment?> enrichmentFor(String mediaId) async =>
      throw StateError('no dive data');

  @override
  Stream<void> watchEnrichmentChanges() => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaItem _photo(String id, {ColorAdjustment? adjustment}) => MediaItem(
  id: id,
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.localFile,
  takenAt: DateTime(2026),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  colorAdjustment: adjustment,
);

void main() {
  const unavailable =
      'This photo is not available on this device. Try another one.';
  const stillLoading = 'Still loading. Tap to retry.';

  /// What each photo's read is waiting for, by media id.
  late Map<String, Completer<TaggedPhotoRead>> reads;
  late List<TaggedPhoto?> results;

  setUp(() {
    reads = {};
    results = [];
  });

  Finder tile(String id) => find.byKey(ValueKey('tagged-photo-$id'));
  Finder spinnerOn(String id) => find.descendant(
    of: tile(id),
    matching: find.byType(CircularProgressIndicator),
  );
  TaggedPhoto photo(int byte) =>
      (bytes: Uint8List.fromList([byte]), startFrame: null);

  /// Ends the read of [id] with [photo], or without one.
  void finish(String id, TaggedPhoto? photo, {bool stillLoading = false}) =>
      reads[id]!.complete((photo: photo, stillLoading: stillLoading));

  Future<void> open(
    WidgetTester tester,
    List<MediaItem> items, {
    FakeLocalFileResolver? resolver,
    MediaRepository? repository,
    bool settles = true,
  }) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          mediaSourceResolverRegistryProvider.overrideWithValue(
            MediaSourceResolverRegistry({
              MediaSourceType.localFile: resolver ?? FakeLocalFileResolver(),
            }),
          ),
          mediaStoreRuntimeProvider.overrideWith((ref) async => null),
          if (repository != null)
            mediaRepositoryProvider.overrideWithValue(repository),
          mediaColorAdjustmentRepositoryProvider.overrideWithValue(
            _BrokenColours(),
          ),
          buddyTaggedPhotosProvider(
            'b1',
          ).overrideWithValue(AsyncValue.data(items)),
          buddyTaggedPhotoReaderProvider.overrideWithValue(
            (buddyId, item) => (reads[item.id] = Completer()).future,
          ),
        ],
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async => results.add(
              await showBuddyTaggedPhotoSheet(
                context,
                buddyId: 'b1',
                name: 'Sam',
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    if (settles) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  testWidgets('it is titled with the name and shows every photo', (
    tester,
  ) async {
    await open(tester, [_photo('p1'), _photo('p2')]);

    expect(find.text('Photos of Sam'), findsOneWidget);
    expect(tile('p1'), findsOneWidget);
    expect(tile('p2'), findsOneWidget);
  });

  testWidgets('a tapped photo shows progress, then closes the sheet with it', (
    tester,
  ) async {
    await open(tester, [_photo('p1'), _photo('p2')]);

    await tester.tap(tile('p1'));
    await tester.pump();
    expect(spinnerOn('p1'), findsOneWidget);
    expect(spinnerOn('p2'), findsNothing);

    const frame = Rect.fromLTWH(0.1, 0.2, 0.3, 0.4);
    final read = (bytes: Uint8List.fromList([1]), startFrame: frame);
    finish('p1', read);
    await tester.pumpAndSettle();

    expect(find.text('Photos of Sam'), findsNothing);
    expect(results, [read]);
  });

  testWidgets(
    'a photo that cannot be read says so, and another can be picked',
    (tester) async {
      await open(tester, [_photo('p1'), _photo('p2')]);

      await tester.tap(tile('p1'));
      await tester.pump();
      finish('p1', null);
      await tester.pump();
      expect(find.text(unavailable), findsOneWidget);
      expect(spinnerOn('p1'), findsNothing);

      await tester.tap(tile('p2'));
      await tester.pump();
      expect(find.text(unavailable), findsNothing);
      final second = photo(2);
      finish('p2', second);
      await tester.pumpAndSettle();

      expect(results, [second]);
    },
  );

  testWidgets('a photo still on its way says so, and can be tapped again', (
    tester,
  ) async {
    await open(tester, [_photo('p1'), _photo('p2')]);

    await tester.tap(tile('p1'));
    await tester.pump();
    finish('p1', null, stillLoading: true);
    await tester.pump();
    expect(find.text(stillLoading), findsOneWidget);
    expect(find.text(unavailable), findsNothing);
    expect(spinnerOn('p1'), findsNothing);

    await tester.tap(tile('p1'));
    await tester.pump();
    expect(find.text(stillLoading), findsNothing);
    final arrived = photo(1);
    finish('p1', arrived);
    await tester.pumpAndSettle();

    expect(results, [arrived]);
  });

  testWidgets('tapping the message reads that photo again', (tester) async {
    await open(tester, [_photo('p1'), _photo('p2')]);
    final semantics = tester.ensureSemantics();

    await tester.tap(tile('p1'));
    await tester.pump();
    finish('p1', null, stillLoading: true);
    await tester.pump();
    expect(
      tester.getSemantics(find.text(stillLoading)),
      isSemantics(
        label: stillLoading,
        isLiveRegion: true,
        isButton: true,
        hasTapAction: true,
      ),
    );
    reads.clear();
    await tester.tap(find.text(stillLoading));
    await tester.pump();
    expect(reads.keys, ['p1']);
    expect(find.text(stillLoading), findsNothing);
    expect(spinnerOn('p1'), findsOneWidget);
    final arrived = photo(1);
    finish('p1', arrived);
    await tester.pumpAndSettle();

    expect(results, [arrived]);
    semantics.dispose();
  });

  testWidgets('a photo that cannot be had is not offered again', (
    tester,
  ) async {
    await open(tester, [_photo('p1'), _photo('p2')]);

    await tester.tap(tile('p1'));
    await tester.pump();
    finish('p1', null);
    await tester.pump();
    reads.clear();
    await tester.tap(find.text(unavailable), warnIfMissed: false);
    await tester.pump();

    expect(reads, isEmpty);
    expect(find.text(unavailable), findsOneWidget);
  });

  testWidgets(
    'Page Down on a keyboard scrolls the photos',
    (tester) async {
      await open(tester, [for (var i = 0; i < 200; i++) _photo('p$i')]);
      final grid = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(GridView),
          matching: find.byType(Scrollable),
        ),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(grid.position.pixels, greaterThan(0));
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  for (final (what, size) in [
    ('small phone', const Size(375, 667)),
    ('small phone on its side', const Size(667, 375)),
  ]) {
    testWidgets('at the largest text on a $what, a photo that cannot be read '
        'says so and leaves the grid in reach', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 3.1;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, [for (var i = 0; i < 20; i++) _photo('p$i')]);

      await tester.tap(tile('p0'));
      await tester.pump();
      finish('p0', null);
      // The message is brought into view in the frame after it is laid out.
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      final message = tester.getTopLeft(find.text(unavailable));
      expect(
        tester
            .hitTestOnBinding(message + const Offset(20, 20))
            .path
            .any(
              (entry) =>
                  entry.target == tester.renderObject(find.text(unavailable)),
            ),
        isTrue,
        reason: 'the message starts in view',
      );
      await tester.tap(tile('p1'));
      await tester.pump();
      expect(reads.keys, contains('p1'));
    });
  }

  testWidgets('the last of two taps wins', (tester) async {
    await open(tester, [_photo('p1'), _photo('p2')]);

    await tester.tap(tile('p1'));
    await tester.pump();
    await tester.tap(tile('p2'));
    await tester.pump();
    expect(spinnerOn('p1'), findsNothing);

    finish('p1', photo(1));
    await tester.pump();
    expect(find.text('Photos of Sam'), findsOneWidget);
    final second = photo(2);
    finish('p2', second);
    await tester.pumpAndSettle();

    expect(results, [second]);
  });

  testWidgets('a photo tapped again after another waits for its latest '
      'read', (tester) async {
    await open(tester, [_photo('p1'), _photo('p2')]);

    await tester.tap(tile('p1'));
    await tester.pump();
    final first = reads['p1']!;
    await tester.tap(tile('p2'));
    await tester.pump();
    await tester.tap(tile('p1'));
    await tester.pump();

    first.complete((photo: null, stillLoading: false));
    await tester.pump();
    expect(find.text(unavailable), findsNothing);
    expect(spinnerOn('p1'), findsOneWidget);
    final latest = photo(1);
    finish('p1', latest);
    await tester.pumpAndSettle();

    expect(results, [latest]);
  });

  testWidgets('looking at the photos writes nothing about them', (
    tester,
  ) async {
    // Not where its row says it is: a gallery tile would record that.
    final repository = CapturingMediaRepository();
    await open(tester, [_photo('p1')], repository: repository);
    expect(find.byType(MediaItemView), findsOneWidget);

    expect(repository.writes, isEmpty);
  });

  testWidgets('closed while a photo loads, it returns nothing', (tester) async {
    await open(tester, [_photo('p1')]);

    await tester.tap(tile('p1'));
    await tester.pump();
    await tester.tapAt(const Offset(5, 5));
    // Not settled: the tile's progress indicator never stops turning.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    finish('p1', photo(1));
    await tester.pumpAndSettle();

    expect(results, [null]);
    expect(find.text('open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a photo that arrives while the sheet closes leaves the page '
      'under it', (tester) async {
    await open(tester, [_photo('p1')]);

    await tester.tap(tile('p1'));
    await tester.pump();
    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tile('p1'), findsOneWidget, reason: 'still on its way out');
    finish('p1', photo(1));
    await tester.pumpAndSettle();

    expect(results, [null]);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a photo that arrives under a dialog can be tapped again', (
    tester,
  ) async {
    await open(tester, [_photo('p1')]);

    await tester.tap(tile('p1'));
    await tester.pump();
    unawaited(
      showDialog<void>(
        context: tester.element(find.byType(BuddyTaggedPhotoSheet)),
        builder: (_) => const AlertDialog(content: Text('cover')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    finish('p1', photo(1));
    await tester.pump();
    expect(find.text('cover'), findsOneWidget);
    expect(spinnerOn('p1'), findsNothing);
    expect(results, isEmpty);

    Navigator.of(tester.element(find.text('cover'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(tile('p1'));
    await tester.pump();
    final second = photo(2);
    finish('p1', second);
    await tester.pumpAndSettle();

    expect(results, [second]);
  });

  testWidgets('a photo whose thumbnail is slow to arrive can be picked', (
    tester,
  ) async {
    await open(
      tester,
      [_photo('p1')],
      resolver: FakeLocalFileResolver(
        const UnavailableData(kind: UnavailableKind.stillFetching),
      ),
      settles: false,
    );

    await tester.tap(tile('p1'));
    await tester.pump();

    expect(reads.keys, ['p1']);
    expect(spinnerOn('p1'), findsOneWidget);
  });

  testWidgets('a colour corrected photo is handed over as it is shown', (
    tester,
  ) async {
    final blue = Uint8List.fromList(
      img.encodeJpg(
        img.Image(width: 8, height: 8)..clear(img.ColorRgb8(60, 100, 160)),
      ),
    );
    const frame = Rect.fromLTWH(0.1, 0.2, 0.3, 0.4);
    await open(tester, [
      _photo('p1', adjustment: const ColorAdjustment(warmth: 1)),
    ]);

    await tester.tap(tile('p1'));
    await tester.pump();
    finish('p1', (bytes: blue, startFrame: frame));
    for (var i = 0; i < 100 && results.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }

    int red(Uint8List bytes) => img.decodeJpg(bytes)!.getPixel(4, 4).r.toInt();
    expect(red(results.single!.bytes), greaterThan(red(blue)));
    expect(results.single!.startFrame, frame);
  });

  testWidgets('a photo whose colours cannot be worked out comes as it is', (
    tester,
  ) async {
    await open(tester, [
      _photo(
        'p1',
        adjustment: const ColorAdjustment(autoOverride: true),
      ).copyWith(diveId: 'd1'),
    ]);

    await tester.tap(tile('p1'));
    await tester.pump();
    final original = photo(1);
    finish('p1', original);
    await tester.pumpAndSettle();

    expect(results, [original]);
  });

  testWidgets('hundreds of photos are built as they scroll in', (tester) async {
    await open(tester, [for (var i = 0; i < 500; i++) _photo('p$i')]);

    final built = find.byWidgetPredicate(
      (w) => switch (w.key) {
        ValueKey<String>(:final value) => value.startsWith('tagged-photo-'),
        _ => false,
      },
    );
    expect(built.evaluate().length, inInclusiveRange(1, 99));
  });
}
