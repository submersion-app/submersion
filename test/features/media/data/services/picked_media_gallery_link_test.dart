import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/data/services/picked_media_gallery_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

/// A photo library holding [titles] by asset id.
class _FakeTitles implements GalleryTitleLookup {
  _FakeTitles(this.titles, {this.throws = false});

  final Map<String, String> titles;
  final bool throws;
  final asked = <String>[];

  @override
  Future<String?> titleOf(String assetId) async {
    asked.add(assetId);
    if (throws) throw StateError('no library');
    return titles[assetId];
  }
}

void main() {
  group('mediaStoreIdFromContentUri', () {
    String? idOf(String uri) => mediaStoreIdFromContentUri(Uri.parse(uri));

    test('reads the media documents provider (the Files app)', () {
      expect(
        idOf(
          'content://com.android.providers.media.documents/document/'
          'video%3A1234',
        ),
        '1234',
      );
      expect(
        idOf(
          'content://com.android.providers.media.documents/document/'
          'image:77',
        ),
        '77',
      );
    });

    test('reads a MediaStore URI on any volume', () {
      expect(idOf('content://media/external/video/media/42'), '42');
      expect(idOf('content://media/external_primary/images/media/9'), '9');
      expect(idOf('content://media/external/file/5'), '5');
    });

    test('reads the system photo picker for a photo on the device', () {
      expect(
        idOf(
          'content://media/picker/0/'
          'com.android.providers.media.photopicker/media/1000000033',
        ),
        '1000000033',
      );
      expect(
        idOf(
          'content://media/picker_get_content/0/'
          'com.android.providers.media.photopicker/media/88',
        ),
        '88',
      );
    });

    test('reads a Downloads pick that MediaStore indexes (msf:)', () {
      expect(
        idOf(
          'content://com.android.providers.downloads.documents/document/'
          'msf%3A321',
        ),
        '321',
      );
    });

    test('refuses ids that are not MediaStore ids', () {
      // The Downloads provider's own row id, a raw path, a cloud photo in
      // the picker and another app's provider all name something else, and
      // a wrong id would link the dive to a different photo.
      expect(
        idOf(
          'content://com.android.providers.downloads.documents/document/'
          '321',
        ),
        isNull,
      );
      expect(
        idOf(
          'content://com.android.providers.downloads.documents/document/'
          'raw%3A%2Fstorage%2Femulated%2F0%2FDownload%2Fa.mp4',
        ),
        isNull,
      );
      expect(
        idOf(
          'content://media/picker/0/'
          'com.google.android.apps.photos.cloudpicker/media/12',
        ),
        isNull,
      );
      expect(
        idOf(
          'content://com.google.android.apps.docs.storage/document/'
          'acc%3D1%3Bdoc%3Dencoded%3Dabc',
        ),
        isNull,
      );
      expect(
        idOf(
          'content://com.android.providers.media.documents/document/'
          'audio%3A5',
        ),
        isNull,
      );
      expect(idOf('content://media/external/video/media/abc'), isNull);
      // FileType.media admits audio, which is no photo or video.
      expect(idOf('content://media/external/audio/media/5'), isNull);
    });

    test('refuses a file URI', () {
      expect(idOf('file:///data/user/0/app/cache/file_picker/1/a.mp4'), isNull);
    });
  });

  group('PickedMediaGalleryLink.assetIdFor', () {
    final uri = Uri.parse('content://media/external/video/media/42');

    test('links a pick whose library asset carries its name', () async {
      final titles = _FakeTitles({'42': 'VID_20261203.mp4'});
      final link = PickedMediaGalleryLink(titles);
      expect(await link.assetIdFor(uri, name: 'VID_20261203.mp4'), '42');
    });

    test('compares names without case', () async {
      final link = PickedMediaGalleryLink(_FakeTitles({'42': 'GX01.MP4'}));
      expect(await link.assetIdFor(uri, name: 'gx01.mp4'), '42');
    });

    test('refuses an asset with another name', () async {
      // The id can be reused for a different file after the original is
      // deleted; a dive must never link a stranger's photo.
      final link = PickedMediaGalleryLink(_FakeTitles({'42': 'other.jpg'}));
      expect(await link.assetIdFor(uri, name: 'VID_1.mp4'), isNull);
    });

    test('refuses an asset the library does not return', () async {
      // No photo access, or a "Select photos" grant that left it out: a
      // gallery row would read nothing, so the pick keeps its file.
      final link = PickedMediaGalleryLink(_FakeTitles(const {}));
      expect(await link.assetIdFor(uri, name: 'VID_1.mp4'), isNull);
    });

    test('a failing library is a miss, not an error', () async {
      final link = PickedMediaGalleryLink(_FakeTitles(const {}, throws: true));
      expect(await link.assetIdFor(uri, name: 'VID_1.mp4'), isNull);
    });

    test('asks nothing without a MediaStore URI', () async {
      final titles = _FakeTitles({'42': 'a.mp4'});
      final link = PickedMediaGalleryLink(titles);
      expect(await link.assetIdFor(null, name: 'a.mp4'), isNull);
      expect(
        await link.assetIdFor(
          Uri.parse('content://com.example.cloud/document/42'),
          name: 'a.mp4',
        ),
        isNull,
      );
      expect(titles.asked, isEmpty);
    });
  });

  group('asGalleryRow', () {
    test('points the row at the asset and drops the cache copy', () {
      final item = MediaItem(
        id: 'm1',
        diveId: 'd1',
        mediaType: MediaType.video,
        sourceType: MediaSourceType.localFile,
        localPath: '/data/user/0/app/cache/file_picker/1/VID_1.mp4',
        filePath: '/data/user/0/app/cache/file_picker/1/VID_1.mp4',
        bookmarkRef: 'ref',
        originalFilename: 'VID_1.mp4',
        takenAt: DateTime.utc(2026, 12, 3, 10),
        createdAt: DateTime.utc(2026, 12, 3),
        updatedAt: DateTime.utc(2026, 12, 3),
      );

      final row = asGalleryRow(item, '42');

      expect(row.sourceType, MediaSourceType.platformGallery);
      expect(row.platformAssetId, '42');
      expect(row.localPath, isNull);
      expect(row.bookmarkRef, isNull);
      expect(row.filePath, isEmpty);
      expect(row.diveId, 'd1');
      expect(row.originalFilename, 'VID_1.mp4');
      expect(row.mediaType, MediaType.video);
    });
  });

  group('isPickerCacheCopy', () {
    test('knows file_picker cache copies', () {
      expect(
        isPickerCacheCopy(
          '/data/user/0/app.submersion/cache/file_picker/1733/VID_1.mp4',
        ),
        isTrue,
      );
    });

    test('leaves every other path alone', () {
      expect(isPickerCacheCopy('/storage/emulated/0/DCIM/VID_1.mp4'), isFalse);
      expect(isPickerCacheCopy('/data/user/0/app/cache/picked/a.zip'), isFalse);
      expect(isPickerCacheCopy('/Users/me/file_picker/a.mp4'), isFalse);
    });
  });
}
