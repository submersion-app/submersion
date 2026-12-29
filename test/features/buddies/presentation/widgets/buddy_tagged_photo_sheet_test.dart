import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_tagged_photo_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_tagged_photo_sheet.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/core/providers/provider.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../media_store/support/fake_local_file_resolver.dart';

MediaItem _photo(String id) => MediaItem(
  id: id,
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.localFile,
  takenAt: DateTime(2026),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  const unavailable =
      'This photo is not available on this device. Try another one.';

  /// What each photo's read is waiting for, by media id.
  late Map<String, Completer<TaggedPhoto?>> reads;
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

  Future<void> open(WidgetTester tester, List<MediaItem> items) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          mediaSourceResolverRegistryProvider.overrideWithValue(
            MediaSourceResolverRegistry({
              MediaSourceType.localFile: FakeLocalFileResolver(),
            }),
          ),
          mediaStoreRuntimeProvider.overrideWith((ref) async => null),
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
    await tester.pumpAndSettle();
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
    reads['p1']!.complete(read);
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
      reads['p1']!.complete(null);
      await tester.pump();
      expect(find.text(unavailable), findsOneWidget);
      expect(spinnerOn('p1'), findsNothing);

      await tester.tap(tile('p2'));
      await tester.pump();
      expect(find.text(unavailable), findsNothing);
      final second = photo(2);
      reads['p2']!.complete(second);
      await tester.pumpAndSettle();

      expect(results, [second]);
    },
  );

  testWidgets('the last of two taps wins', (tester) async {
    await open(tester, [_photo('p1'), _photo('p2')]);

    await tester.tap(tile('p1'));
    await tester.pump();
    await tester.tap(tile('p2'));
    await tester.pump();
    expect(spinnerOn('p1'), findsNothing);

    reads['p1']!.complete(photo(1));
    await tester.pump();
    expect(find.text('Photos of Sam'), findsOneWidget);
    final second = photo(2);
    reads['p2']!.complete(second);
    await tester.pumpAndSettle();

    expect(results, [second]);
  });

  testWidgets('closed while a photo loads, it returns nothing', (tester) async {
    await open(tester, [_photo('p1')]);

    await tester.tap(tile('p1'));
    await tester.pump();
    await tester.tapAt(const Offset(5, 5));
    // Not settled: the tile's progress indicator never stops turning.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    reads['p1']!.complete(photo(1));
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
    reads['p1']!.complete(photo(1));
    await tester.pumpAndSettle();

    expect(results, [null]);
    expect(find.text('open'), findsOneWidget);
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
