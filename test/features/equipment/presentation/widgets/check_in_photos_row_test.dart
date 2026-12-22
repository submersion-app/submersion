import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/presentation/editing/photo_viewer_unlink.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_page.dart';
import 'package:submersion/features/media/presentation/widgets/media_grid.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/features/equipment/presentation/providers/gear_photo_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/check_in_photos_row.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/media_unlink_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';

import '../../../media/presentation/support/media_widget_harness.dart';

class _FailingUnlink extends MediaUnlinkService {
  _FailingUnlink()
    : super(repository: MediaRepository(), deleteMedia: (_) async {});

  @override
  Future<EquipmentUnlinkOutcome> unlinkFromEquipment(
    List<String> mediaIds, {
    String? equipmentId,
  }) => Future.error(StateError('database is locked'));
}

class _RecordingUnlink extends MediaUnlinkService {
  _RecordingUnlink(this.calls)
    : super(repository: MediaRepository(), deleteMedia: (_) async {});

  final List<List<String>> calls;

  @override
  Future<EquipmentUnlinkOutcome> unlinkFromEquipment(
    List<String> mediaIds, {
    String? equipmentId,
  }) async {
    calls.add(mediaIds);
    return EquipmentUnlinkOutcome(deleted: mediaIds.length, keptLinked: 0);
  }
}

/// The check-in editor's photos (issue #3355).
void main() {
  final photo = testMediaItem(
    id: 'm1',
  ).copyWith(equipmentId: 'reg-1', observationId: 'obs-1');

  Future<Widget> host({
    List<MediaItem> photos = const [],
    List<List<String>>? calls,
    MediaUnlinkService? unlink,
    DeviceCapabilities? capabilities,
    Widget? row,
  }) => mediaTestApp(
    overrides: [
      observationPhotosProvider('obs-1').overrideWith((ref) async => photos),
      if (calls != null)
        mediaUnlinkServiceProvider.overrideWithValue(_RecordingUnlink(calls)),
      if (unlink != null) mediaUnlinkServiceProvider.overrideWithValue(unlink),
      if (capabilities != null)
        deviceCapabilitiesProvider.overrideWithValue(capabilities),
    ],
    home: Scaffold(
      body:
          row ??
          const CheckInPhotosRow(equipmentId: 'reg-1', observationId: 'obs-1'),
    ),
  );

  testWidgets('a photo opens the viewer unlinking from its gear (#5126)', (
    tester,
  ) async {
    await tester.pumpWidget(await host(photos: [photo]));
    await tester.pumpAndSettle();

    // The tile's own tap, called directly: a simulated tap does not reach
    // it through this harness.
    tester
        .widget<GestureDetector>(
          find
              .ancestor(
                of: find.byType(MediaThumbnailTile).first,
                matching: find.byType(GestureDetector),
              )
              .first,
        )
        .onTap!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      tester.widget<MediaViewerPage>(find.byType(MediaViewerPage)).unlinkScope,
      ViewerUnlinkScope.gear,
    );
  });

  testWidgets('the remove control is easy to hit yet leaves the tile', (
    tester,
  ) async {
    await tester.pumpWidget(await host(photos: [photo]));
    await tester.pumpAndSettle();

    final target = tester.getSize(
      find.byKey(const ValueKey('remove_checkin_photo_m1')),
    );
    // At least the WCAG 2.2 AA target size, and well short of the 56dp
    // tile, whose tap opens the photo.
    expect(target.width, inInclusiveRange(24, 36));
    expect(target.height, inInclusiveRange(24, 36));
    // The visible badge stays small.
    final badge = tester.getSize(
      find.byKey(const ValueKey('remove_checkin_badge_m1')),
    );
    expect(badge, const Size(22, 22));
  });

  testWidgets('a failed remove says so', (tester) async {
    await tester.pumpWidget(
      await host(photos: [photo], unlink: _FailingUnlink()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('remove_checkin_photo_m1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.textContaining('database is locked'), findsOneWidget);
  });

  testWidgets('remove asks first and unlinks only when confirmed', (
    tester,
  ) async {
    final calls = <List<String>>[];
    await tester.pumpWidget(await host(photos: [photo], calls: calls));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('remove_checkin_photo_m1')));
    await tester.pumpAndSettle();
    expect(find.text('Remove 1 photo?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);

    await tester.tap(find.byKey(const ValueKey('remove_checkin_photo_m1')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(calls, [
      ['m1'],
    ]);
  });

  // A check-in held in an item page's sitting (issue #4527, phase 3).
  testWidgets('held, a remove asks nothing and unlinks nothing', (
    tester,
  ) async {
    final calls = <List<String>>[];
    final held = <(List<int>, Set<String>)>[];
    await tester.pumpWidget(
      await host(
        photos: [photo],
        calls: calls,
        row: CheckInPhotosRow(
          equipmentId: 'reg-1',
          observationId: 'obs-1',
          onHeldChanged: (added, removed) =>
              held.add(([for (final _ in added) 0], removed)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('remove_checkin_photo_m1')));
    await tester.pumpAndSettle();

    expect(find.text('Remove 1 photo?'), findsNothing);
    expect(calls, isEmpty);
    expect(held.single.$2, {'m1'});
  });

  testWidgets('held, a photo the sitting removed is not shown', (tester) async {
    await tester.pumpWidget(
      await host(
        photos: [photo],
        row: CheckInPhotosRow(
          equipmentId: 'reg-1',
          observationId: 'obs-1',
          heldRemoved: const {'m1'},
          onHeldChanged: (_, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('remove_checkin_photo_m1')), findsNothing);
  });

  testWidgets('no photos and no attach shows nothing', (tester) async {
    await tester.pumpWidget(await host(capabilities: DeviceCapabilities.web));
    await tester.pumpAndSettle();

    expect(find.text('Photos'), findsNothing);
  });
}
