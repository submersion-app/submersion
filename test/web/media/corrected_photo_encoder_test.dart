@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/core/platform/compute/compute_worker_client.dart';
import 'package:submersion/features/media/data/services/corrected_photo_encoder.dart';
import 'package:submersion/features/media/domain/color/color_matrix.dart';

import '../web_test_assets.dart';

/// Correcting a shared photo in a browser (issue #4169): the browser's own
/// codec decodes it and the real compute worker writes the copy.
void main() {
  final previousAssetBase = ComputeWorkerClient.assetBase;
  setUpAll(() => ComputeWorkerClient.assetBase = kWebTestAssetBase);
  tearDownAll(() => ComputeWorkerClient.assetBase = previousAssetBase);

  test('corrects a JPEG and keeps its capture time', () async {
    final source = img.Image(width: 40, height: 20)
      ..clear(img.ColorRgb8(30, 100, 160));
    source.exif.exifIfd['DateTimeOriginal'] = img.IfdValueAscii(
      '2026:07:01 10:20:00',
    );
    final out = await encodeCorrectedPhoto(
      bytes: Uint8List.fromList(img.encodeJpg(source, quality: 95)),
      matrix: ColorMatrix.warmth(1),
      filename: 'reef.jpg',
      mime: 'image/jpeg',
    );
    expect(out, isNotNull);
    final decoded = img.decodeJpg(out!.bytes)!;
    expect((decoded.width, decoded.height), (40, 20));
    expect(decoded.getPixel(20, 10).r, greaterThan(35));
    expect(
      decoded.exif.exifIfd['DateTimeOriginal']?.toString(),
      '2026:07:01 10:20:00',
    );
  });

  test('corrects a PNG, whose EXIF the browser build cannot read', () async {
    final source = img.Image(width: 8, height: 8)
      ..clear(img.ColorRgb8(30, 100, 160));
    final out = await encodeCorrectedPhoto(
      bytes: Uint8List.fromList(img.encodePng(source)),
      matrix: ColorMatrix.warmth(1),
      filename: 'IMG_0042.png',
      mime: 'image/png',
    );
    expect(out?.filename, 'IMG_0042.jpg');
  });
}
