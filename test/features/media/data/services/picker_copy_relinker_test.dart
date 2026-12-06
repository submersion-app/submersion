import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/picker_copy_relinker.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';

import '../../../../helpers/fake_photo_picker_service.dart';

/// A row whose Android picker cache copy is gone is moved onto the library
/// photo it came from, when a search finds it (issue #5400).
void main() {
  final taken = DateTime(2026, 12, 3, 10);
  final item = MediaItem(
    id: 'v1',
    mediaType: MediaType.video,
    sourceType: MediaSourceType.localFile,
    localPath: '/data/user/0/app.submersion/cache/file_picker/1733/VID_1.mp4',
    originalFilename: 'VID_1.mp4',
    takenAt: taken,
    createdAt: taken,
    updatedAt: taken,
  );

  late FakePhotoPickerService library;
  late List<(String, String)> moves;

  setUp(() {
    library = FakePhotoPickerService(
      assets: [
        FakeGalleryAsset(
          id: '42',
          bytes: Uint8List.fromList([1, 2]),
          takenAt: taken,
        ),
      ],
    );
    moves = [];
  });

  PickerCopyRelinker relinker(ResolutionResult found, {Object? moveThrows}) =>
      PickerCopyRelinker(
        find: (_) async => found,
        reader: library,
        relink: (mediaId, assetId) async {
          moves.add((mediaId, assetId));
          if (moveThrows != null) throw moveThrows;
        },
      );

  test(
    'a photo the search finds is served and the row moved onto it',
    () async {
      final data = await relinker(
        const ResolutionResult(
          localAssetId: '42',
          status: ResolutionStatus.resolved,
        ),
      ).relink(item);

      expect(data, isNot(isA<UnavailableData>()));
      expect(data, isNotNull);
      expect(moves, [('v1', '42')]);
    },
  );

  test('a search that found nothing moves nothing', () async {
    final data = await relinker(
      const ResolutionResult(status: ResolutionStatus.unavailable),
    ).relink(item);

    expect(data, isNull);
    expect(moves, isEmpty);
  });

  test('a search that could not look is inconclusive', () async {
    // No photo access: the copy is gone, but the photo may well be there.
    final data = await relinker(
      const ResolutionResult(status: ResolutionStatus.accessDenied),
    ).relink(item);

    expect((data! as UnavailableData).kind, UnavailableKind.accessDenied);
    expect(moves, isEmpty);
  });

  test('a found asset that no longer reads moves nothing', () async {
    final data = await relinker(
      const ResolutionResult(
        localAssetId: 'gone',
        status: ResolutionStatus.resolved,
      ),
    ).relink(item);

    expect(data, isNull);
    expect(moves, isEmpty);
  });

  test('a failed move still serves the photo', () async {
    // The search is cached, so the next read finds it again and retries.
    final data = await relinker(
      const ResolutionResult(
        localAssetId: '42',
        status: ResolutionStatus.resolved,
      ),
      moveThrows: StateError('database closed'),
    ).relink(item);

    expect(data, isNotNull);
    expect(data, isNot(isA<UnavailableData>()));
  });
}
