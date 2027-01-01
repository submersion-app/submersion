import 'dart:io';

import 'package:android_file_picker/android_file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/picked_media_gallery_link.dart';
import 'package:submersion/features/media/presentation/helpers/picked_media_links.dart';

import '../../../../helpers/fake_photo_picker_service.dart';
import '../../../../helpers/mock_file_picker_platform.dart';

class _FakeTitles implements GalleryTitleLookup {
  _FakeTitles(this.titles);

  final Map<String, String> titles;

  @override
  Future<String?> titleOf(String assetId) async => titles[assetId];
}

/// A copy in file_picker's Android cache folder. Android paths are POSIX
/// whatever the host running the test.
///
/// A pick does not report this string back unchanged on every host: its
/// `path` goes through `Uri.file` and `toFilePath`, which follow the host's
/// rules, so on Windows the separators come back as `\` (#5777). Tests that
/// check a path is passed through compare against the pick's own `path`.
String _copy(String name) =>
    p.posix.join('/data/user/0/app.submersion/cache/file_picker', '1733', name);

/// An Android pick as file_picker reports it with SAF options: the cache
/// copy's path and the content URI it came from.
AndroidPlatformFile _androidPick(String name, String contentUri) =>
    AndroidPlatformFile.fromMap({
      'path': _copy(name),
      'name': name,
      'uri': contentUri,
      'safHandle': {'uri': contentUri, 'access': 'readOnly'},
    });

/// Each pick reports a path to its own file, so a test that expects the
/// picks' own paths still checks the right files were passed through.
void _expectNames(List<PlatformFile> picks, List<String> names) {
  expect([for (final pick in picks) p.basename(pick.path!)], names);
}

/// A pick on a platform whose picker hands back the file itself.
final _desktopPath = p.join(Directory.systemTemp.path, 'VID_1.mp4');

void main() {
  group('pickedContentUri', () {
    test('is the content URI of an Android pick', () {
      final pick = _androidPick(
        'VID_1.mp4',
        'content://media/external/video/media/42',
      );
      expect(
        pickedContentUri(pick),
        Uri.parse('content://media/external/video/media/42'),
      );
    });

    test('is null for an Android pick made without SAF options', () {
      final pick = AndroidPlatformFile.fromMap({
        'path': _copy('VID_1.mp4'),
        'name': 'VID_1.mp4',
      });
      expect(pickedContentUri(pick), isNull);
    });

    test('is null for a pick on any other platform', () {
      expect(pickedContentUri(FakePlatformFile(_desktopPath)), isNull);
    });
  });

  test('the picker is asked for the content URIs', () {
    // Without SAF options android_file_picker sends no handle at all.
    expect(pickedMediaAndroidOptions, isA<FilePickerAndroidOptions>());
  });

  group('linkPicksToGallery', () {
    final link = PickedMediaGalleryLink(
      _FakeTitles({'42': 'VID_1.mp4', '43': 'IMG_2.jpg'}),
    );

    test('maps each library pick to its asset and keeps every path', () async {
      final video = _androidPick(
        'VID_1.mp4',
        'content://media/external/video/media/42',
      );
      final image = _androidPick(
        'IMG_2.jpg',
        'content://com.android.providers.media.documents/document/image%3A43',
      );
      // Not in the library: keeps its file, as before.
      final drive = _androidPick(
        'clip.mp4',
        'content://com.google.android.apps.docs.storage/document/x',
      );

      final result = await linkPicksToGallery([
        video,
        image,
        drive,
      ], link: link);

      _expectNames(
        [video, image, drive],
        ['VID_1.mp4', 'IMG_2.jpg', 'clip.mp4'],
      );
      expect(result.paths, [video.path, image.path, drive.path]);
      expect(result.assetIds, {video.path: '42', image.path: '43'});
      expect(result.alreadyLinked, 0);
    });

    test('drops a pick whose asset the dive already links', () async {
      final image = _androidPick(
        'IMG_2.jpg',
        'content://media/external/images/media/43',
      );

      final result = await linkPicksToGallery(
        [
          _androidPick('VID_1.mp4', 'content://media/external/video/media/42'),
          image,
        ],
        link: link,
        alreadyLinkedIds: () async => {'42'},
      );

      _expectNames([image], ['IMG_2.jpg']);
      expect(result.paths, [image.path]);
      expect(result.assetIds, {image.path: '43'});
      expect(result.alreadyLinked, 1);
    });

    test(
      'reads the dive\'s links only once a pick is in the library',
      () async {
        // Reading them resolves every gallery row on the dive: no pick from a
        // platform without content URIs, or from Drive, needs that.
        var reads = 0;
        Future<Set<String>> linked() async {
          reads++;
          return {'42'};
        }

        await linkPicksToGallery(
          [
            FakePlatformFile(_desktopPath),
            _androidPick(
              'clip.mp4',
              'content://com.google.android.apps.docs.storage/document/x',
            ),
          ],
          link: link,
          alreadyLinkedIds: linked,
        );
        expect(reads, 0);

        await linkPicksToGallery(
          [
            _androidPick(
              'VID_1.mp4',
              'content://media/external/video/media/42',
            ),
            _androidPick(
              'IMG_2.jpg',
              'content://media/external/images/media/43',
            ),
          ],
          link: link,
          alreadyLinkedIds: linked,
        );
        expect(reads, 1);
      },
    );

    test('a pick with no path is skipped, as before', () async {
      final result = await linkPicksToGallery([
        FakePlatformFile.contentUri(
          Uri.parse('content://media/external/video/media/42'),
          name: 'VID_1.mp4',
        ),
      ], link: link);

      expect(result.paths, isEmpty);
      expect(result.assetIds, isEmpty);
    });

    test('desktop and iOS picks pass through untouched', () async {
      final result = await linkPicksToGallery([
        FakePlatformFile(_desktopPath),
      ], link: link);

      expect(result.paths, [_desktopPath]);
      expect(result.assetIds, isEmpty);
    });
  });

  group('photo access (#5400)', () {
    final link = PickedMediaGalleryLink(_FakeTitles({'42': 'VID_1.mp4'}));

    test('is asked for once, before a library pick is looked up', () async {
      final calls = <String>[];
      final titles = _OrderedTitles(calls, {'42': 'VID_1.mp4'});

      await linkPicksToGallery(
        [
          _androidPick('VID_1.mp4', 'content://media/external/video/media/42'),
          _androidPick('IMG_2.jpg', 'content://media/external/images/media/43'),
        ],
        link: PickedMediaGalleryLink(titles),
        ensureAccess: () async => calls.add('access'),
      );

      expect(calls.first, 'access');
      expect(calls.where((c) => c == 'access'), hasLength(1));
    });

    test('is not asked for when no pick is in the library', () async {
      var asked = 0;

      await linkPicksToGallery(
        [
          FakePlatformFile(_desktopPath),
          _androidPick(
            'clip.mp4',
            'content://com.google.android.apps.docs.storage/document/x',
          ),
        ],
        link: link,
        ensureAccess: () async => asked++,
      );

      expect(asked, 0);
    });

    test('ensurePhotoAccess prompts only without access', () async {
      for (final (status, prompts) in [
        (PhotoPermissionStatus.notDetermined, 1),
        (PhotoPermissionStatus.denied, 1),
        (PhotoPermissionStatus.authorized, 0),
        (PhotoPermissionStatus.limited, 0),
      ]) {
        final photos = FakePhotoPickerService(permission: status);

        await ensurePhotoAccess(photos);

        expect(photos.prompts, prompts, reason: '$status');
      }
    });

    test('a refused or failed prompt is not an error', () async {
      await ensurePhotoAccess(_ThrowingPhotos());
    });
  });
}

/// A library that records each title asked, in order with [calls].
class _OrderedTitles implements GalleryTitleLookup {
  _OrderedTitles(this.calls, this.titles);

  final List<String> calls;
  final Map<String, String> titles;

  @override
  Future<String?> titleOf(String assetId) async {
    calls.add('title $assetId');
    return titles[assetId];
  }
}

/// A photo service whose permission calls fail, as a missing plugin does.
class _ThrowingPhotos extends FakePhotoPickerService {
  _ThrowingPhotos() : super(permission: PhotoPermissionStatus.denied);

  @override
  Future<PhotoPermissionStatus> requestPermission() async =>
      throw StateError('no plugin');
}
