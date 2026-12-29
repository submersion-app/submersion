import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/picker_copy_relinker.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';

import '../../../../helpers/fake_photo_picker_service.dart';

/// A library to search by file name, counting the searches.
class _FakeNames implements GalleryNameSearch {
  _FakeNames(this.assets);

  final List<GalleryNamedAsset> assets;
  final searched = <String>[];

  @override
  Future<List<GalleryNamedAsset>> assetsNamed(String fileName) async {
    searched.add(fileName);
    return [
      for (final a in assets)
        if (a.name == fileName) a,
    ];
  }
}

/// A row whose Android picker cache copy is gone is moved onto the library
/// photo it came from, found by its file name (issue #5400).
void main() {
  // The row's capture time is when recording STARTED (issue #5063); Android
  // dates the video in the library by when it was saved, 106 s later.
  final start = DateTime.utc(2026, 12, 3, 10);
  final saved = DateTime(2026, 12, 3, 11, 1, 46);

  MediaItem row({
    String? name = 'VID_20261203_100000.mp4',
    int? width = 1920,
    int? height = 1080,
    int? durationSeconds = 106,
  }) => MediaItem(
    id: 'v1',
    mediaType: MediaType.video,
    sourceType: MediaSourceType.localFile,
    localPath: '/data/user/0/app.submersion/cache/file_picker/1733/VID_1.mp4',
    originalFilename: name,
    width: width,
    height: height,
    durationSeconds: durationSeconds,
    takenAt: start,
    createdAt: start,
    updatedAt: start,
  );

  late FakePhotoPickerService library;
  late List<(String, String)> moves;

  setUp(() {
    library = FakePhotoPickerService(
      assets: [
        FakeGalleryAsset(
          id: '42',
          bytes: Uint8List.fromList([1, 2]),
          takenAt: saved,
        ),
      ],
    );
    moves = [];
  });

  PickerCopyRelinker relinker(
    _FakeNames names, {
    PhotoPermissionStatus permission = PhotoPermissionStatus.authorized,
    Object? moveThrows,
    bool moved = true,
  }) => PickerCopyRelinker(
    search: names,
    permission: () async => permission,
    reader: library,
    relink: (item, assetId) async {
      moves.add((item.id, assetId));
      if (moveThrows != null) throw moveThrows;
      return moved;
    },
  );

  GalleryNamedAsset named(
    String id,
    DateTime at, {
    String? name,
    bool isPhotoOrVideo = true,
    int width = 1920,
    int height = 1080,
    int durationSeconds = 106,
  }) => GalleryNamedAsset(
    id: id,
    name: name ?? 'VID_20261203_100000.mp4',
    createDateTime: at,
    isPhotoOrVideo: isPhotoOrVideo,
    width: width,
    height: height,
    durationSeconds: durationSeconds,
  );

  group('a file of that name and day must also have its shape', () {
    // A pre-#5400 row keeps no record of where it was picked from: the same
    // cache path holds a Drive or document pick. A different file of the
    // same name is told apart by its pixels and its length.
    test('other dimensions are another file', () async {
      final data = await relinker(
        _FakeNames([named('42', saved, width: 1280, height: 720)]),
      ).relink(row());

      expect(data, isNull);
      expect(moves, isEmpty);
    });

    test('another length is another clip', () async {
      final data = await relinker(
        _FakeNames([named('42', saved, durationSeconds: 30)]),
      ).relink(row());

      expect(data, isNull);
      expect(moves, isEmpty);
    });

    test('a turned photo and a second of rounding still match', () async {
      final data = await relinker(
        _FakeNames([
          named('42', saved, width: 1080, height: 1920, durationSeconds: 107),
        ]),
      ).relink(row());

      expect(data, isA<BytesData>());
      expect(moves, [('v1', '42')]);
    });

    test('a row that never read its shape is matched by name', () async {
      final data = await relinker(
        _FakeNames([named('42', saved, width: 1280, height: 720)]),
      ).relink(row(width: null, height: null, durationSeconds: null));

      expect(data, isA<BytesData>());
    });
  });

  test('the photo with its name is served and the row moved onto it', () async {
    // Minutes apart (the clip's length, the time zone): still the one.
    final data = await relinker(_FakeNames([named('42', saved)])).relink(row());

    expect(data, isA<BytesData>());
    expect(moves, [('v1', '42')]);
  });

  test('a name the library does not hold is a miss, asked once', () async {
    final names = _FakeNames(const []);
    final r = relinker(names);

    expect(await r.relink(row()), isNull);
    expect(await r.relink(row()), isNull);
    expect(names.searched, hasLength(1));
    expect(moves, isEmpty);
  });

  test('a file of that name from another day is not the one', () async {
    final data = await relinker(
      _FakeNames([named('42', saved.add(const Duration(days: 3)))]),
    ).relink(row());

    expect(data, isNull);
    expect(moves, isEmpty);
  });

  test(
    'a file of that name that is no photo or video is not the one',
    () async {
      // MediaStore holds audio and documents too, under the same names.
      final data = await relinker(
        _FakeNames([
          named('7', saved, isPhotoOrVideo: false),
          named('42', saved),
        ]),
      ).relink(row());

      expect(data, isA<BytesData>());
      expect(moves, [('v1', '42')]);
    },
  );

  test('only a non-media file of that name is a miss', () async {
    final data = await relinker(
      _FakeNames([named('7', saved, isPhotoOrVideo: false)]),
    ).relink(row());

    expect(data, isNull);
    expect(moves, isEmpty);
  });

  test('two files of that name are not guessed between', () async {
    final data = await relinker(
      _FakeNames([
        named('42', saved),
        named('43', saved.add(const Duration(hours: 2))),
      ]),
    ).relink(row());

    expect(data, isNull);
    expect(moves, isEmpty);
  });

  test('a row with no file name is not searched', () async {
    final names = _FakeNames([named('42', saved)]);

    expect(await relinker(names).relink(row(name: null)), isNull);
    expect(names.searched, isEmpty);
  });

  test('no photo access is inconclusive, and asked again later', () async {
    final names = _FakeNames([named('42', saved)]);
    final r = relinker(names, permission: PhotoPermissionStatus.denied);

    final data = await r.relink(row());

    expect((data! as UnavailableData).kind, UnavailableKind.accessDenied);
    expect(names.searched, isEmpty);
    expect(moves, isEmpty);
  });

  test('a miss through a limited selection is inconclusive', () async {
    final data = await relinker(
      _FakeNames(const []),
      permission: PhotoPermissionStatus.limited,
    ).relink(row());

    final unavailable = data! as UnavailableData;
    expect(unavailable.kind, UnavailableKind.accessDenied);
    expect(unavailable.limitedAccess, isTrue);
  });

  test('a found asset that no longer reads moves nothing', () async {
    final data = await relinker(
      _FakeNames([named('gone', saved)]),
    ).relink(row());

    expect(data, isNull);
    expect(moves, isEmpty);
  });

  test('a refused move serves nothing, asked once', () async {
    // The dive already has the photo again: the dead row stays as it is
    // rather than show it twice.
    final names = _FakeNames([named('42', saved)]);
    final r = relinker(names, moved: false);

    expect(await r.relink(row()), isNull);
    expect(await r.relink(row()), isNull);
    expect(names.searched, hasLength(1));
  });

  test('a failed move still serves the photo', () async {
    final data = await relinker(
      _FakeNames([named('42', saved)]),
      moveThrows: StateError('database closed'),
    ).relink(row());

    expect(data, isA<BytesData>());
  });
}
