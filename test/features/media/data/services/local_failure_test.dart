import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/local_failure.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';

void main() {
  FileSystemException io(int code) =>
      FileSystemException('open', 'reef.jpg', OSError('', code));
  PlatformException read({
    String code = 'READ_FAILED',
    Map<String, Object?>? details,
  }) => PlatformException(code: code, details: details);
  PlatformException cocoa(int code, {int? posix}) => read(
    details: {
      'domain': 'NSCocoaErrorDomain',
      'code': code,
      'posixCode': ?posix,
    },
  );

  group('a file system error', () {
    for (final (code, isWindows, expected) in [
      (2, false, LocalFailure.noSuchFile),
      (20, false, LocalFailure.noSuchFile),
      (1, false, LocalFailure.denied),
      (13, false, LocalFailure.denied),
      (3, false, LocalFailure.other),
      (5, false, LocalFailure.other),
      (32, false, LocalFailure.other),
      (57, false, LocalFailure.other),
      (60, false, LocalFailure.other),
      (64, false, LocalFailure.other),
      (70, false, LocalFailure.other),
      (2, true, LocalFailure.noSuchFile),
      (3, true, LocalFailure.noSuchFile),
      (5, true, LocalFailure.denied),
      (1, true, LocalFailure.other),
      (20, true, LocalFailure.other),
      (32, true, LocalFailure.other),
    ]) {
      test('$code on ${isWindows ? 'Windows' : 'POSIX'} is $expected', () {
        expect(localFailureOf(io(code), isWindows: isWindows), expected);
      });
    }

    // Dart raises PathNotFoundException for an unreachable network path too,
    // so the type says nothing (issue #5589).
    for (final code in [53, 67]) {
      test('an unreachable network path ($code) on Windows is other', () {
        final error = PathNotFoundException('reef.jpg', OSError('', code));
        expect(localFailureOf(error, isWindows: true), LocalFailure.other);
      });
    }

    test('with no error code is other', () {
      expect(
        localFailureOf(const FileSystemException('open')),
        LocalFailure.other,
      );
    });
  });

  group('a bookmark read', () {
    for (final (code, expected) in [
      (4, LocalFailure.noSuchFile),
      (260, LocalFailure.noSuchFile),
      (257, LocalFailure.denied),
      (513, LocalFailure.denied),
      (256, LocalFailure.other),
    ]) {
      test('Cocoa $code is $expected', () {
        expect(localFailureOf(cocoa(code)), expected);
      });
    }

    test('the underlying POSIX code wins over the Cocoa one', () {
      expect(localFailureOf(cocoa(260, posix: 60)), LocalFailure.other);
      expect(localFailureOf(cocoa(256, posix: 2)), LocalFailure.noSuchFile);
      expect(localFailureOf(cocoa(256, posix: 13)), LocalFailure.denied);
    });

    test('a POSIX error of its own is read as one', () {
      final error = read(details: {'domain': 'NSPOSIXErrorDomain', 'code': 2});
      expect(localFailureOf(error), LocalFailure.noSuchFile);
    });

    test('a code of another domain is not mistaken for Cocoa\'s', () {
      final error = read(details: {'domain': 'NSURLErrorDomain', 'code': 4});
      expect(localFailureOf(error), LocalFailure.other);
    });

    test('without details is other', () {
      expect(localFailureOf(read()), LocalFailure.other);
    });

    test('with malformed details is other', () {
      expect(
        localFailureOf(read(details: {'domain': 7, 'code': 'four'})),
        LocalFailure.other,
      );
      expect(
        localFailureOf(PlatformException(code: 'READ_FAILED', details: 'x')),
        LocalFailure.other,
      );
    });

    test('refused by the system is denied', () {
      expect(localFailureOf(read(code: 'ACCESS_DENIED')), LocalFailure.denied);
      expect(
        localFailureOf(read(code: 'PERMISSION_DENIED')),
        LocalFailure.denied,
      );
    });

    test('is classified through BookmarkReadFailure', () {
      final wrapped = BookmarkReadFailure(
        cocoa(4),
        refreshedBookmark: Uint8List(1),
      );
      expect(localFailureOf(wrapped), LocalFailure.noSuchFile);
    });
  });

  group('an Android content URI', () {
    test('gone from the device\'s own storage is noSuchFile', () {
      final error = read(code: 'NOT_FOUND', details: {'deviceStorage': true});
      expect(localFailureOf(error), LocalFailure.noSuchFile);
    });

    test('refused by any other provider is other', () {
      expect(
        localFailureOf(
          read(code: 'NOT_FOUND', details: {'deviceStorage': false}),
        ),
        LocalFailure.other,
      );
      expect(localFailureOf(read(code: 'NOT_FOUND')), LocalFailure.other);
    });
  });

  test('anything else is other', () {
    expect(localFailureOf(StateError('no bytes')), LocalFailure.other);
    expect(localFailureOf('boom'), LocalFailure.other);
  });

  group('bookmarkPlaceOf', () {
    test('reads what the bookmark stored', () {
      final place = bookmarkPlaceOf(
        BookmarkReadFailure(
          read(
            details: {
              'path': '/Volumes/NAS/reef.jpg',
              'volumePath': '/Volumes/NAS',
              'volumeIsInternal': false,
              'volumeIsLocal': false,
              'volumeIsMounted': true,
            },
          ),
        ),
      )!;

      expect(place.path, '/Volumes/NAS/reef.jpg');
      expect(place.volumePath, '/Volumes/NAS');
      expect(place.internal, isFalse);
      expect(place.local, isFalse);
      expect(place.mounted, isTrue);
      expect(place.onSystemVolume(isIOS: false), isFalse);
      expect(place.onSystemVolume(isIOS: true), isFalse);
    });

    test('is null without a stored path', () {
      expect(bookmarkPlaceOf(read()), isNull);
      expect(bookmarkPlaceOf(read(details: {'path': 3})), isNull);
      expect(bookmarkPlaceOf(StateError('x')), isNull);
    });

    test('the startup volume is the system one', () {
      const place = BookmarkPlace(path: '/Users/a/reef.jpg', volumePath: '/');
      expect(place.onSystemVolume(isIOS: false), isTrue);
    });

    // iOS keeps the device's files on a volume that is not "/".
    test('an internal local volume is the system one on iOS only', () {
      const place = BookmarkPlace(
        path: '/private/var/mobile/reef.jpg',
        volumePath: '/private/var',
        internal: true,
        local: true,
      );
      expect(place.onSystemVolume(isIOS: true), isTrue);
      expect(place.onSystemVolume(isIOS: false), isFalse);
    });

    test('a volume nothing is known about is not the system one', () {
      const place = BookmarkPlace(path: '/a/reef.jpg');
      expect(place.onSystemVolume(isIOS: true), isFalse);
      expect(place.onSystemVolume(isIOS: false), isFalse);
    });
  });
}
