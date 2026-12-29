import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/widgets/dive_media_section.dart';
import 'package:submersion/features/media/presentation/widgets/media_hover_region.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/drag_select_grid_view.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

MediaItem _item(String id) => MediaItem(
  id: id,
  diveId: 'dive-1',
  originalFilename: '$id.jpg',
  mediaType: MediaType.photo,
  takenAt: DateTime(2026, 3, 15),
  createdAt: DateTime(2026, 3, 15),
  updatedAt: DateTime(2026, 3, 15),
);

/// Mutable media list, so a test can take an item away the way an unlink
/// does.
final _mediaProvider = StateProvider<List<MediaItem>>((ref) => const []);

/// Issue #5217: a touch long press on a thumbnail is reported through
/// [DiveMediaSection.onHoverMedia], exactly as a mouse hover is.
void main() {
  Widget host(
    List<MediaItem> media, {
    void Function(MediaItem? item)? onHoverMedia,
  }) {
    return testApp(
      locale: const Locale('en'),
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        _mediaProvider.overrideWith((ref) => media),
        mediaForDiveProvider(
          'dive-1',
        ).overrideWith((ref) => ref.watch(_mediaProvider)),
      ],
      child: SingleChildScrollView(
        child: DiveMediaSection(diveId: 'dive-1', onHoverMedia: onHoverMedia),
      ),
    );
  }

  Finder thumbnails() => find.descendant(
    of: find.byType(DragSelectGridView<MediaItem>),
    matching: find.byType(MediaHoverRegion),
  );

  /// Puts a finger on the [index]th thumbnail and holds it until the press
  /// is accepted.
  Future<TestGesture> press(WidgetTester tester, int index) async {
    final finger = await tester.startGesture(
      tester.getCenter(thumbnails().at(index)),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    return finger;
  }

  List<String?> ids(List<MediaItem?> reported) => [
    for (final item in reported) item?.id,
  ];

  group('DiveMediaSection press', () {
    testWidgets('a long press reports the item and lifting reports null', (
      tester,
    ) async {
      final reported = <MediaItem?>[];
      await tester.pumpWidget(
        host([_item('a'), _item('b')], onHoverMedia: reported.add),
      );
      await tester.pumpAndSettle();

      final finger = await press(tester, 0);
      expect(ids(reported), ['a']);

      await finger.up();
      await tester.pump();
      expect(ids(reported), ['a', null]);
    });

    testWidgets('sweeping to the next thumbnail ends the first before '
        'reporting the next', (tester) async {
      final reported = <MediaItem?>[];
      await tester.pumpWidget(
        host([_item('a'), _item('b')], onHoverMedia: reported.add),
      );
      await tester.pumpAndSettle();

      final finger = await press(tester, 0);
      await finger.moveTo(tester.getCenter(thumbnails().at(1)));
      await tester.pump();
      await finger.up();
      await tester.pump();

      expect(ids(reported), ['a', null, 'b', null]);
    });

    testWidgets('unlinking the pressed item mid-press still ends on null', (
      tester,
    ) async {
      final a = _item('a');
      final reported = <MediaItem?>[];
      await tester.pumpWidget(
        host([a, _item('b')], onHoverMedia: reported.add),
      );
      await tester.pumpAndSettle();

      final finger = await press(tester, 1);
      expect(ids(reported), ['b']);

      ProviderScope.containerOf(
        tester.element(find.byType(DiveMediaSection)),
      ).read(_mediaProvider.notifier).state = [
        a,
      ];
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle();

      expect(reported.last, isNull);
      expect(ids(reported).skipWhile((id) => id != 'b'), isNot(contains('a')));
    });

    testWidgets('a pressed item whose data changes is reported again', (
      tester,
    ) async {
      final a = _item('a');
      final reported = <MediaItem?>[];
      await tester.pumpWidget(host([a], onHoverMedia: reported.add));
      await tester.pumpAndSettle();

      final finger = await press(tester, 0);
      // Its enrichment arrives, say: same item, new data.
      final updated = a.copyWith(originalFilename: 'a-renamed.jpg');
      ProviderScope.containerOf(
        tester.element(find.byType(DiveMediaSection)),
      ).read(_mediaProvider.notifier).state = [
        updated,
      ];
      await tester.pump();
      await tester.pump();

      expect(reported, [a, null, updated]);
      await finger.up();
      await tester.pump();
      expect(reported.last, isNull);
    });

    testWidgets('without the callback a hold registers no press', (
      tester,
    ) async {
      await tester.pumpWidget(host([_item('a')]));
      await tester.pumpAndSettle();

      final grid = tester.widget<DragSelectGridView<MediaItem>>(
        find.byType(DragSelectGridView<MediaItem>),
      );
      expect(grid.onItemPressHover, isNull);
    });

    // A touchscreen laptop or a tablet with a trackpad has both pointers:
    // lifting the finger must hand the mark back to what the mouse rests on,
    // not clear it under a mouse that never moved.
    testWidgets('lifting a press returns the mark to a resting mouse', (
      tester,
    ) async {
      final reported = <MediaItem?>[];
      await tester.pumpWidget(
        host([_item('a'), _item('b')], onHoverMedia: reported.add),
      );
      await tester.pumpAndSettle();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(thumbnails().at(0)));
      addTearDown(mouse.removePointer);
      await tester.pump();
      expect(ids(reported), ['a']);

      final finger = await press(tester, 1);
      await finger.up();
      await tester.pump();

      expect(ids(reported), ['a', null, 'b', null, 'a']);
    });

    testWidgets('lifting a press on the thumbnail the mouse rests on keeps '
        'the mark', (tester) async {
      final reported = <MediaItem?>[];
      await tester.pumpWidget(host([_item('a')], onHoverMedia: reported.add));
      await tester.pumpAndSettle();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(thumbnails().at(0)));
      addTearDown(mouse.removePointer);
      await tester.pump();

      final finger = await press(tester, 0);
      await finger.up();
      await tester.pump();

      expect(reported.last?.id, 'a');
    });
  });
}
