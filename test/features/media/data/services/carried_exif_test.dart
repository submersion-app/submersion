import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/features/media/data/services/carried_exif.dart';

/// A 40x20 JPEG stamped with a capture time, GPS and [orientation].
Uint8List jpegWithExif({int orientation = 1}) {
  final im = img.Image(width: 40, height: 20);
  im.exif.imageIfd.orientation = orientation;
  im.exif.exifIfd['DateTimeOriginal'] = img.IfdValueAscii(
    '2026:07:01 10:20:00',
  );
  im.exif.gpsIfd['GPSLatitudeRef'] = img.IfdValueAscii('N');
  return Uint8List.fromList(img.encodeJpg(im, quality: 95));
}

/// The EXIF a re-encoded copy of a photo carries: the share sheet's
/// colour-corrected copy (issue #3520) and a compressed upload (#5985).
void main() {
  img.ExifData source() {
    final exif = img.decodeJpgExif(jpegWithExif(orientation: 6))!;
    // An embedded thumbnail's pointers and a maker note: offsets into
    // bytes the re-encoded copy no longer has.
    exif['ifd1'][0x0201] = img.IfdValueLong(4096);
    exif['ifd1'][0x0202] = img.IfdValueLong(9000);
    exif.exifIfd[0x927c] = img.IfdValueUndefined.list(List.filled(40, 1));
    return exif;
  }

  test('keeps the capture details, uprights, drops the dead offsets', () {
    final out = carriedExif(source())!;
    expect(out.imageIfd.orientation, 1);
    expect(out.exifIfd['DateTimeOriginal']?.toString(), '2026:07:01 10:20:00');
    expect(out.gpsIfd['GPSLatitudeRef']?.toString(), 'N');
    expect(out.containsKey('ifd1'), isFalse);
    expect(out.exifIfd.containsKey(0x927c), isFalse);
  });

  test('EXIF too big for one JPEG segment is left out', () {
    final big = source();
    big.imageIfd[0x010e] = img.IfdValueAscii('x' * 70000);
    expect(carriedExif(big), isNull);
  });

  test('none in, none out', () {
    expect(carriedExif(null), isNull);
    expect(carriedExif(img.ExifData()), isNull);
  });
}
