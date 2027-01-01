import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/services/capture_match.dart';

final _taken = DateTime.utc(2026, 7, 1, 10, 30);

Capture _capture({
  String? name = 'IMG_1.JPG',
  DateTime? takenAt,
  bool isVideo = false,
  int? width,
  int? height,
}) => Capture(
  isVideo: isVideo,
  takenAt: takenAt ?? _taken,
  fileName: name,
  width: width,
  height: height,
);

void main() {
  group('matchCaptures', () {
    final cases = <(String, Capture, Capture, CaptureMatch)>[
      ('one name, one second', _capture(), _capture(), CaptureMatch.same),
      (
        'a name in another case, a fraction of a second on',
        _capture(name: 'img_1.jpg'),
        _capture(takenAt: _taken.add(const Duration(milliseconds: 999))),
        CaptureMatch.same,
      ),
      (
        'a full second apart',
        _capture(),
        _capture(takenAt: _taken.add(const Duration(seconds: 1))),
        CaptureMatch.possible,
      ),
      (
        'one name, an hour apart',
        _capture(),
        _capture(takenAt: _taken.add(const Duration(hours: 1))),
        CaptureMatch.possible,
      ),
      (
        'two names in one second',
        _capture(),
        _capture(name: 'IMG_2.JPG'),
        CaptureMatch.none,
      ),
      (
        'a raw file beside its JPEG',
        _capture(),
        _capture(name: 'IMG_1.CR3'),
        CaptureMatch.none,
      ),
      (
        'a photo and a video',
        _capture(),
        _capture(isVideo: true),
        CaptureMatch.none,
      ),
      (
        'no name on one side',
        _capture(name: null),
        _capture(),
        CaptureMatch.possible,
      ),
      (
        'an empty name counts as none',
        _capture(name: ' '),
        _capture(),
        CaptureMatch.possible,
      ),
      (
        'no name, another time',
        _capture(name: null),
        _capture(takenAt: _taken.add(const Duration(seconds: 5))),
        CaptureMatch.none,
      ),
      (
        'no name, another size',
        _capture(name: null, width: 4000, height: 3000),
        _capture(width: 2000, height: 1500),
        CaptureMatch.none,
      ),
      (
        'one name, another size',
        _capture(width: 4000, height: 3000),
        _capture(width: 2000, height: 1500),
        CaptureMatch.possible,
      ),
      (
        'the size turned on its side',
        _capture(width: 4000, height: 3000),
        _capture(width: 3000, height: 4000),
        CaptureMatch.same,
      ),
      (
        'a size known on one side, or not a size',
        _capture(width: 4000, height: 3000),
        _capture(width: 0, height: 0),
        CaptureMatch.same,
      ),
    ];
    for (final (name, a, b, expected) in cases) {
      test('$name: ${expected.name}, either way round', () {
        expect(matchCaptures(a, b), expected);
        expect(matchCaptures(b, a), expected);
      });
    }
  });

  group('matchLibraryCapture', () {
    Capture asset(Duration shift, {String? name = 'IMG_1.JPG', int? width}) =>
        _capture(
          name: name,
          takenAt: _taken.add(shift),
          width: width,
          height: width,
        );

    // The library dates a photo on the clock the device is on now.
    for (final shift in const [
      Duration.zero,
      Duration(hours: -2),
      Duration(hours: 5, minutes: 45),
      Duration(hours: 26),
      Duration(hours: -2, milliseconds: 400),
    ]) {
      test('one photo dated $shift off is the same', () {
        expect(
          matchLibraryCapture(_capture(), asset(shift)),
          CaptureMatch.same,
        );
      });
    }

    for (final shift in const [
      Duration(minutes: 5),
      Duration(hours: 2, seconds: 3),
      Duration(hours: 27),
    ]) {
      test('$shift is no time zone', () {
        expect(
          matchLibraryCapture(_capture(), asset(shift)),
          CaptureMatch.possible,
        );
      });
    }

    test('another name, or another size, is not made one by it', () {
      const shift = Duration(hours: 2);
      expect(
        matchLibraryCapture(_capture(), asset(shift, name: 'IMG_2.JPG')),
        CaptureMatch.none,
      );
      expect(
        matchLibraryCapture(
          _capture(width: 4000, height: 4000),
          asset(shift, width: 2000),
        ),
        CaptureMatch.possible,
      );
    });

    test('without a name it is one to look up', () {
      expect(
        matchLibraryCapture(
          _capture(),
          asset(const Duration(hours: 2), name: ''),
        ),
        CaptureMatch.possible,
      );
    });
  });

  group('sameMoment', () {
    for (final (title, other, expected) in [
      ('the same second', _capture(), true),
      (
        'the same second under another name and size',
        _capture(name: 'IMG_2.JPG', width: 20, height: 10),
        true,
      ),
      (
        'a time zone apart',
        _capture(takenAt: _taken.add(const Duration(hours: -5, minutes: -30))),
        true,
      ),
      (
        'five minutes apart',
        _capture(takenAt: _taken.add(const Duration(minutes: 5))),
        false,
      ),
      ('a photo and a video', _capture(isVideo: true), false),
    ]) {
      test('$title: $expected, either way round', () {
        expect(sameMoment(_capture(width: 40, height: 30), other), expected);
        expect(sameMoment(other, _capture(width: 40, height: 30)), expected);
      });
    }
  });

  group('captureOf', () {
    MediaItem item({String? name, String? localPath, String? filePath}) =>
        MediaItem(
          id: 'm1',
          mediaType: MediaType.photo,
          originalFilename: name,
          localPath: localPath,
          filePath: filePath,
          takenAt: _taken,
          createdAt: _taken,
          updatedAt: _taken,
        );

    test('a row that kept no name is known by its file, whichever system '
        'wrote the path', () {
      for (final row in [
        item(localPath: '/dives/IMG_1.JPG'),
        item(name: '', localPath: r'C:\dives\IMG_1.JPG'),
        item(filePath: 'dives/IMG_1.JPG'),
      ]) {
        expect(matchCaptures(captureOf(row), _capture()), CaptureMatch.same);
      }
    });

    test('the name the row kept goes before its file', () {
      expect(
        matchCaptures(
          captureOf(item(name: 'IMG_1.JPG', localPath: '/cache/8812.jpg')),
          _capture(),
        ),
        CaptureMatch.same,
      );
    });
  });
}
