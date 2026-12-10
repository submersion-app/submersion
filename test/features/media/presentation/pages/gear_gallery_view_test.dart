import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/presentation/editing/photo_viewer_unlink.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_page.dart';
import 'package:submersion/features/equipment/data/repositories/gear_photo_repository.dart';
import 'package:submersion/features/equipment/presentation/providers/gear_photo_providers.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/media_unlink_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/pages/gear_gallery_view.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_grid.dart';

import '../support/media_widget_harness.dart';

class _RecordingUnlink extends MediaUnlinkService {
  _RecordingUnlink(this.calls, [this.labelled])
    : super(repository: MediaRepository(), deleteMedia: (_) async {});

  final List<List<String>> calls;

  /// The calls that came through the Gear tab's labelled Remove.
  final List<List<String>>? labelled;

  @override
  Future<EquipmentUnlinkOutcome> removeGearPhotos(
    List<String> mediaIds, {
    String? equipmentId,
  }) {
    labelled?.add(mediaIds);
    return unlinkFromEquipment(mediaIds);
  }

  @override
  Future<EquipmentUnlinkOutcome> unlinkFromEquipment(
    List<String> mediaIds, {
    String? equipmentId,
  }) async {
    calls.add(mediaIds);
    return EquipmentUnlinkOutcome(deleted: mediaIds.length, keptLinked: 0);
  }
}

/// Media's Gear gallery (issue #3355): every gear photo, grouped by item.
void main() {
  MediaItem photo(String id, {String? observationId}) => testMediaItem(
    id: id,
    originalFilename: '$id.jpg',
  ).copyWith(equipmentId: 'reg-1', observationId: observationId);

  final groups = [
    GearPhotoGroup(
      equipmentId: 'reg-1',
      name: 'XTX50 regulator',
      items: [
        photo('m1'),
        photo('m2', observationId: 'obs-1'),
      ],
    ),
  ];

  Future<Widget> host({
    Object? error,
    List<GearPhotoGroup> data = const [],
    List<List<String>>? unlinkCalls,
    List<List<String>>? labelledCalls,
    void Function(String)? onOpenItem,
  }) => mediaTestApp(
    overrides: [
      gearGalleryProvider.overrideWith((ref) async {
        if (error != null) throw error;
        return data;
      }),
      if (unlinkCalls != null)
        mediaUnlinkServiceProvider.overrideWithValue(
          _RecordingUnlink(unlinkCalls, labelledCalls),
        ),
    ],
    home: Scaffold(body: GearGalleryView(onOpenItem: onOpenItem)),
  );

  testWidgets('gear tab is offered and shows groups', (tester) async {
    await tester.pumpWidget(await host(data: groups));
    await tester.pumpAndSettle();

    expect(find.text('XTX50 regulator'), findsOneWidget);
    expect(find.text('2 photos'), findsOneWidget);
    expect(find.byType(MediaThumbnailTile), findsNWidgets(2));
  });

  testWidgets('a photo opens the viewer unlinking from its gear (#5126)', (
    tester,
  ) async {
    await tester.pumpWidget(await host(data: groups));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(MediaThumbnailTile).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      tester.widget<MediaViewerPage>(find.byType(MediaViewerPage)).unlinkScope,
      ViewerUnlinkScope.gear,
    );
  });

  testWidgets('check-in photos carry the badge', (tester) async {
    await tester.pumpWidget(await host(data: groups));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('checkin_badge_m2')), findsOneWidget);
    expect(find.byKey(const ValueKey('checkin_badge_m1')), findsNothing);
  });

  testWidgets('header tap navigates to the item', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(await host(data: groups, onOpenItem: opened.add));
    await tester.pumpAndSettle();

    await tester.tap(find.text('XTX50 regulator'));
    await tester.pumpAndSettle();

    expect(opened, ['reg-1']);
  });

  testWidgets('the header does not leave the page mid-selection', (
    tester,
  ) async {
    final opened = <String>[];
    await tester.pumpWidget(await host(data: groups, onOpenItem: opened.add));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('enter_selection')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MediaThumbnailTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('XTX50 regulator'));
    await tester.pumpAndSettle();

    expect(opened, isEmpty);
    expect(find.text('1 selected'), findsOneWidget);
  });

  testWidgets('a large gallery builds only the tiles in view', (tester) async {
    await tester.pumpWidget(
      await host(
        data: [
          GearPhotoGroup(
            equipmentId: 'reg-1',
            name: 'XTX50 regulator',
            items: [for (var i = 0; i < 300; i++) photo('p$i')],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MediaThumbnailTile).evaluate().length, lessThan(300));
  });

  testWidgets('remove unlinks selected photos', (tester) async {
    final calls = <List<String>>[];
    await tester.pumpWidget(await host(data: groups, unlinkCalls: calls));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('enter_selection')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MediaThumbnailTile).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('selection_action_remove')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();

    expect(calls, [
      ['m2'],
    ]);
  });

  // One labelled entry in History (issue #4527, media library plan 1).
  testWidgets('Remove goes through the gear tab\'s labelled remove', (
    tester,
  ) async {
    final calls = <List<String>>[];
    final labelled = <List<String>>[];
    await tester.pumpWidget(
      await host(data: groups, unlinkCalls: calls, labelledCalls: labelled),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('enter_selection')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MediaThumbnailTile).at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('selection_action_remove')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();

    expect(labelled, [
      ['m1'],
    ]);
  });

  testWidgets('a failed read says so', (tester) async {
    await tester.pumpWidget(await host(error: StateError('disk gone')));
    await tester.pumpAndSettle();

    expect(find.byType(MediaThumbnailTile), findsNothing);
    expect(find.textContaining('rror'), findsOneWidget);
  });

  testWidgets('an unnamed item gets the untitled name', (tester) async {
    await tester.pumpWidget(
      await host(
        data: [
          GearPhotoGroup(equipmentId: 'x', name: '', items: [photo('m1')]),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Untitled equipment'), findsOneWidget);
  });

  testWidgets('a tap in selection mode toggles the photo', (tester) async {
    await tester.pumpWidget(await host(data: groups));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('enter_selection')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MediaThumbnailTile).first);
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    await tester.tap(find.byType(MediaThumbnailTile).first);
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsNothing);
  });

  testWidgets('empty state', (tester) async {
    await tester.pumpWidget(await host());
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Photos you add to your equipment and its check-ins show up here.',
      ),
      findsOneWidget,
    );
  });
}
