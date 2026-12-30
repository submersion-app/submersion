import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_edit_fields.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_header_card_editor.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_tagged_photo_providers.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/media_people_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_avatar.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../media_store/support/fake_local_file_resolver.dart';

Buddy _buddy({Uint8List? photo}) => Buddy(
  id: 'b1',
  name: 'John Doe',
  photo: photo,
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);

MediaItem _media(String id, {MediaType type = MediaType.photo}) => MediaItem(
  id: id,
  mediaType: type,
  sourceType: MediaSourceType.localFile,
  takenAt: DateTime(2026),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

/// The header editor of [buddy] in a sitting.
///
/// [tagged] is the media the buddy is tagged in, and [read] what reading one
/// of them gives.
Future<EditSession<Buddy>> _pumpEditor(
  WidgetTester tester,
  Buddy buddy, {
  List<MediaItem> tagged = const [],
  TaggedPhoto? read,
}) async {
  tester.view.physicalSize = const Size(700, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final session = EditSession(buddy);
  addTearDown(session.dispose);
  final overrides = await getBaseOverrides();
  await tester.pumpWidget(
    testApp(
      overrides: [
        ...overrides,
        mediaForBuddyProvider(buddy.id).overrideWith((ref) async => tagged),
        buddyTaggedPhotoReaderProvider.overrideWithValue(
          (_, _) async => (photo: read, stillLoading: false),
        ),
        mediaSourceResolverRegistryProvider.overrideWithValue(
          MediaSourceResolverRegistry({
            MediaSourceType.localFile: FakeLocalFileResolver(),
          }),
        ),
        mediaStoreRuntimeProvider.overrideWith((ref) async => null),
      ],
      child: Scaffold(
        body: SingleChildScrollView(
          child: BuddyHeaderCardEditor(session: session),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return session;
}

/// The buddy header block's editor (issue #4527, phase 3): the photo the
/// old form's avatar picker held.
void main() {
  final l = AppLocalizationsEn();
  final photo = Uint8List.fromList(
    img.encodeJpg(img.Image(width: 4, height: 4), quality: 80),
  );
  final photoButton = find.byKey(const ValueKey('buddy-edit-photo'));

  ProfileAvatar avatar(WidgetTester tester) => tester.widget<ProfileAvatar>(
    find.descendant(of: photoButton, matching: find.byType(ProfileAvatar)),
  );

  testWidgets('a stored photo shows, with the camera badge on it', (
    tester,
  ) async {
    await _pumpEditor(tester, _buddy(photo: photo));

    expect(avatar(tester).photo, photo);
    expect(
      find.descendant(of: photoButton, matching: find.byIcon(Icons.camera_alt)),
      findsOneWidget,
    );
  });

  testWidgets('with no photo it shows the initials and the sheet offers no '
      'Remove', (tester) async {
    await _pumpEditor(tester, _buddy());

    expect(avatar(tester).photo, isNull);
    expect(
      find.descendant(of: photoButton, matching: find.text('JD')),
      findsOneWidget,
    );
    await tester.tap(photoButton);
    await tester.pumpAndSettle();
    expect(find.text(l.profilePhoto_sheet_title), findsOneWidget);
    expect(find.text(l.profilePhoto_action_remove), findsNothing);
  });

  testWidgets('Remove Photo clears the photo in the sitting', (tester) async {
    final session = await _pumpEditor(tester, _buddy(photo: photo));

    await tester.tap(photoButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.profilePhoto_action_remove));
    await tester.pumpAndSettle();

    expect(session.valueOf(buddyPhotoField), isNull);
    expect(session.changedCardIds, {'header'});
    expect(avatar(tester).photo, isNull);
  });

  group('choosing from tagged photos', () {
    final grid = find.text('Photos of John Doe');
    final row = find.text(l.profilePhoto_source_tagged);

    testWidgets('is not offered to a buddy tagged in nothing', (tester) async {
      await _pumpEditor(tester, _buddy());
      await tester.tap(photoButton);
      await tester.pumpAndSettle();
      expect(find.text(l.profilePhoto_sheet_title), findsOneWidget);
      expect(row, findsNothing);
    });

    testWidgets('is not offered to a buddy tagged in videos only', (
      tester,
    ) async {
      await _pumpEditor(
        tester,
        _buddy(),
        tagged: [_media('v1', type: MediaType.video)],
      );
      await tester.tap(photoButton);
      await tester.pumpAndSettle();
      expect(row, findsNothing);
    });

    testWidgets('holds the cropped photo in the sitting', (tester) async {
      final source = Uint8List.fromList(
        img.encodeJpg(img.Image(width: 400, height: 300), quality: 80),
      );
      final session = await _pumpEditor(
        tester,
        _buddy(),
        tagged: [_media('p1')],
        read: (bytes: source, startFrame: null),
      );
      await tester.tap(photoButton);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(grid, findsOneWidget);

      Future<void> settle(int rounds) async {
        for (var i = 0; i < rounds; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 30));
        }
      }

      await tester.tap(find.byKey(const ValueKey('tagged-photo-p1')));
      await settle(25);
      await tester.tap(find.text(l.common_action_save));
      await settle(30);

      final stored = img.decodeImage(session.valueOf(buddyPhotoField)!)!;
      expect((stored.width, stored.height), (300, 300));
      expect(session.changedCardIds, {'header'});
    });

    testWidgets('closing the grid leaves the photo as it was', (tester) async {
      final session = await _pumpEditor(
        tester,
        _buddy(photo: photo),
        tagged: [_media('p1')],
      );
      await tester.tap(photoButton);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      expect(grid, findsNothing);
      expect(session.valueOf(buddyPhotoField), photo);
      expect(session.isDirty, isFalse);
    });

    testWidgets('names the grid by the saved name while the field is empty', (
      tester,
    ) async {
      final session = await _pumpEditor(
        tester,
        _buddy(),
        tagged: [_media('p1')],
      );
      session.set(buddyNameField, ' ');
      await tester.pumpAndSettle();
      await tester.tap(photoButton);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(grid, findsOneWidget);
    });
  });
}
