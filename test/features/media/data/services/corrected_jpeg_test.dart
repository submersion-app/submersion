import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/core/platform/compute/compute_jobs.dart';
import 'package:submersion/core/platform/compute/compute_jobs_shared.dart';
import 'package:submersion/core/platform/compute/compute_protocol.dart';
import 'package:submersion/features/media/data/services/corrected_jpeg.dart';

/// Red and blue swapped.
const _swap = <double>[
  0, 0, 1, 0, 0, //
  0, 1, 0, 0, 0, //
  1, 0, 0, 0, 0, //
  0, 0, 0, 1, 0, //
];

/// Two by two pixels of pure red.
Uint8List _red() => Uint8List.fromList([
  for (var i = 0; i < 4; i++) ...[255, 0, 0, 255],
]);

img.ExifData _exif() => img.ExifData()
  ..imageIfd.orientation = 6
  ..exifIfd['DateTimeOriginal'] = img.IfdValueAscii('2026:07:01 10:20:00');

/// The correction of a shared photo, shared by the installed apps and the
/// browser's compute worker (issue #4169).
void main() {
  test('applies the matrix to every pixel', () {
    final jpeg = correctedJpeg(
      rgba: _red(),
      width: 2,
      height: 2,
      matrix: _swap,
    );
    final pixel = img.decodeJpg(jpeg)!.getPixel(1, 1);
    expect(pixel.b, greaterThan(240));
    expect(pixel.r, lessThan(15));
  });

  test('reads pixels that start part-way into their buffer', () {
    final padded = Uint8List.fromList([9, 9, 9, 9, ..._red()]);
    expect(
      correctedJpeg(
        rgba: Uint8List.sublistView(padded, 4),
        width: 2,
        height: 2,
        matrix: _swap,
      ),
      correctedJpeg(rgba: _red(), width: 2, height: 2, matrix: _swap),
    );
  });

  test('keeps the capture time and stores the pixels as upright', () {
    final jpeg = correctedJpeg(
      rgba: _red(),
      width: 2,
      height: 2,
      matrix: _swap,
      exif: _exif(),
    );
    final exif = img.decodeJpgExif(jpeg)!;
    expect(exif.exifIfd['DateTimeOriginal']?.toString(), '2026:07:01 10:20:00');
    expect(exif.imageIfd.orientation, 1);
  });

  test('the worker job makes the same file', () async {
    for (final exif in [null, _exif()]) {
      expect(
        await runComputeJobInline(
          ComputeJob.correctedJpeg,
          correctedJpegArgs(
            rgba: _red(),
            width: 2,
            height: 2,
            matrix: _swap,
            exif: exif,
          ),
        ),
        correctedJpeg(
          rgba: _red(),
          width: 2,
          height: 2,
          matrix: _swap,
          exif: exif,
        ),
      );
    }
  });

  test('the job facade makes the same file, on an isolate or not', () async {
    for (final minBytes in [0, 1 << 20]) {
      expect(
        await ComputeJobs.correctedJpeg(
          rgba: _red(),
          width: 2,
          height: 2,
          matrix: _swap,
          exif: _exif(),
          minBytes: minBytes,
        ),
        correctedJpeg(
          rgba: _red(),
          width: 2,
          height: 2,
          matrix: _swap,
          exif: _exif(),
        ),
      );
    }
  });
}
