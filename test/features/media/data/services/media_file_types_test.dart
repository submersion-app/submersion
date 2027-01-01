import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/media/data/services/media_file_types.dart';

/// A folder that may not be opened, as Windows reports it: the error names
/// the pattern it searched for, not the folder.
class _LockedOnWindows extends Fake implements Directory {
  _LockedOnWindows(this.path);

  @override
  final String path;

  @override
  bool existsSync() => true;

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) => Stream.error(
    FileSystemException('Directory listing failed', p.join(path, '*')),
  );
}

void main() {
  group('isLinkableMediaPath', () {
    test('accepts photo and video extensions in any case', () {
      for (final name in [
        'P4204060.jpg',
        'shot.JPEG',
        'scan.png',
        'iphone.HEIC',
        'burst.heif',
        'web.webp',
        'anim.gif',
        'GX010100.MP4',
        'clip.mov',
        'clip.m4v',
      ]) {
        expect(isLinkableMediaPath(p.join('pics', name)), isTrue, reason: name);
      }
    });

    test('rejects dive logs and extensionless files', () {
      for (final name in ['dive.fit', 'log.uddf', 'export.csv', 'README']) {
        expect(
          isLinkableMediaPath(p.join('logs', name)),
          isFalse,
          reason: name,
        );
      }
    });
  });

  group('scanFolderForMediaFiles', () {
    late Directory root;

    setUp(() {
      root = Directory.systemTemp.createTempSync('media_file_types_test');
    });

    tearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    test('returns photos and videos from nested folders, sorted', () async {
      final nested = Directory(p.join(root.path, 'dive 2'))..createSync();
      File(p.join(root.path, 'b.jpg')).writeAsStringSync('x');
      File(p.join(nested.path, 'a.mp4')).writeAsStringSync('x');
      File(p.join(root.path, 'dive.fit')).writeAsStringSync('x');

      final found = await scanFolderForMediaFiles(root.path);

      expect(
        found,
        [p.join(root.path, 'b.jpg'), p.join(nested.path, 'a.mp4')]..sort(),
      );
    });

    test('skips hidden files and folders', () async {
      // AppleDouble sidecars on exFAT camera cards carry the photo's own
      // extension but no image, and would be staged as junk photos.
      final trash = Directory(p.join(root.path, '.Trashes'))..createSync();
      File(p.join(root.path, 'P1.jpg')).writeAsStringSync('x');
      File(p.join(root.path, '._P1.jpg')).writeAsStringSync('x');
      File(p.join(trash.path, 'old.jpg')).writeAsStringSync('x');

      final found = await scanFolderForMediaFiles(root.path);

      expect(found, [p.join(root.path, 'P1.jpg')]);
    });

    // A folder's rights cannot be taken away this way on Windows.
    final noChmod = Platform.isWindows ? 'needs chmod' : null;

    void lock(Directory folder) {
      Process.runSync('chmod', ['000', folder.path]);
      addTearDown(() => Process.runSync('chmod', ['755', folder.path]));
    }

    test('skips a subfolder it may not open', () async {
      // Such as the Photos library inside a Mac's Pictures (issue #5694).
      final locked = Directory(p.join(root.path, 'locked'))..createSync();
      final open = Directory(p.join(root.path, 'open'))..createSync();
      File(p.join(locked.path, 'a.jpg')).writeAsStringSync('x');
      File(p.join(open.path, 'b.jpg')).writeAsStringSync('x');
      lock(locked);

      final found = await scanFolderForMediaFiles(root.path);

      expect(found, [p.join(open.path, 'b.jpg')]);
    }, skip: noChmod);

    test('throws when the folder itself may not be opened', () async {
      lock(root);
      await expectLater(
        scanFolderForMediaFiles(root.path),
        throwsA(isA<FileSystemException>()),
      );
    }, skip: noChmod);

    test('throws when Windows may not open the folder itself', () async {
      await IOOverrides.runZoned(
        () => expectLater(
          scanFolderForMediaFiles(root.path),
          throwsA(isA<FileSystemException>()),
        ),
        createDirectory: _LockedOnWindows.new,
      );
    });

    test('returns nothing for a folder that does not exist', () async {
      final found = await scanFolderForMediaFiles(p.join(root.path, 'gone'));

      expect(found, isEmpty);
    });
  });
}
