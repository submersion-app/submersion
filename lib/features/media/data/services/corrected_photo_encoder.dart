import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/compute/compute_jobs.dart';
import 'package:submersion/core/services/images/platform_image_decoder.dart';
import 'package:submersion/features/media/data/services/corrected_jpeg.dart';
import 'package:submersion/features/media/data/services/local_exif_loader.dart';
import 'package:submersion/features/media_store/data/image_resize_job.dart';
import 'package:submersion/features/media_store/data/native_image_resize.dart';
import 'package:submersion/features/media/domain/color/color_matrix.dart';

export 'package:submersion/features/media/data/services/corrected_jpeg.dart'
    show PhotoOverlaySprite, applyColorMatrixInPlace, blendSpritesInPlace;

/// A photo re-encoded with its colour correction, for the share sheet.
class CorrectedPhoto {
  const CorrectedPhoto({required this.bytes, required this.filename});

  final Uint8List bytes;
  final String filename;
}

/// Encodes a copy of the photo in [bytes] with [matrix] applied to every
/// pixel (issue #3520), so a shared photo looks as it does in the app.
///
/// Only a copy for the share sheet: the original and every cached copy are
/// untouched. The engine's codec decodes it (HEIC included, upright per its
/// EXIF orientation); the copy is a JPEG carrying the original's capture
/// time, location and camera details, with orientation 1 because its pixels
/// are already upright. Null on any failure, and the caller shares the
/// original instead.
///
/// With an [overlay] (issue #5143), it is asked for the images to draw
/// over the corrected photo once the upright size is known, and they are
/// blended in after the correction.
Future<CorrectedPhoto?> encodeCorrectedPhoto({
  required Uint8List bytes,
  required ColorMatrix matrix,
  required String filename,
  required String mime,
  Future<List<PhotoOverlaySprite>> Function(int width, int height)? overlay,
}) async {
  if (kIsWeb) {
    // Nothing in a browser exports a photo with drawings over it yet.
    if (overlay != null) return null;
    return _encodeInBrowser(bytes, matrix, filename: filename, mime: mime);
  }
  try {
    final decoded = await _decodeForIsolate(bytes);
    if (decoded == null) return null;
    final sprites = overlay == null
        ? const <PhotoOverlaySprite>[]
        : await overlay(decoded.width, decoded.height);
    final exif = await _readExif(bytes, mime);
    final jpeg = await compute(
      _encodeCorrected,
      _EncodeJob(
        rgba: decoded.rgba,
        width: decoded.width,
        height: decoded.height,
        matrix: matrix.values,
        exif: exif,
        overlay: sprites,
      ),
    );
    return CorrectedPhoto(
      bytes: jpeg,
      filename: '${p.basenameWithoutExtension(filename)}.jpg',
    );
  } catch (_) {
    return null;
  }
}

/// The largest photo a browser corrects. Its pixels are held several times
/// over on the way (400 MB each at this size), and a tab that runs out of
/// memory takes the app with it; a larger photo is shared as it is.
const _maxBrowserPixels = 100 * 1000 * 1000;

/// [encodeCorrectedPhoto] in a browser (issue #4169), where the compute
/// worker takes the isolate's place. Only a JPEG's EXIF is carried: the
/// readers for other kinds need a file.
Future<CorrectedPhoto?> _encodeInBrowser(
  Uint8List bytes,
  ColorMatrix matrix, {
  required String filename,
  required String mime,
}) async {
  try {
    // Not decodeWithFlutterCodec: the browser's engine will not measure an
    // image the way it asks.
    final decoded = await decodeWithPlatformCodec(bytes, _maxBrowserPixels);
    final jpeg = await ComputeJobs.correctedJpeg(
      rgba: decoded.rgba,
      width: decoded.width,
      height: decoded.height,
      matrix: matrix.values,
      exif: mime == 'image/jpeg' ? _jpegExif(bytes) : null,
    );
    return CorrectedPhoto(
      bytes: jpeg,
      filename: '${p.basenameWithoutExtension(filename)}.jpg',
    );
  } catch (_) {
    return null;
  }
}

/// [bytes] decoded upright by the engine's codec (the shared decoder, at
/// full size) and packed for the isolate. Its own function so the decoded
/// buffer goes out of scope here: a large photo is ~100 MB of RGBA, and the
/// caller must not keep that copy alive beside the packed one while the
/// isolate works.
Future<({TransferableTypedData rgba, int width, int height})?>
_decodeForIsolate(Uint8List bytes) async {
  final decoded = await decodeWithFlutterCodec(
    ImageResizeRequest.fromBytes(
      bytes: bytes,
      // Decode only: nothing is written, and nothing is shrunk.
      destinationPath: '',
      maxDimension: 1 << 30,
      jpegQuality: 92,
    ),
  );
  final rgba = decoded.rgba;
  if (rgba == null) return null;
  return (
    // Copied once into a buffer the isolate takes over without another.
    rgba: TransferableTypedData.fromList([rgba]),
    width: decoded.width,
    height: decoded.height,
  );
}

img.ExifData? _jpegExif(Uint8List bytes) {
  try {
    return img.decodeJpgExif(bytes);
  } catch (_) {
    return null;
  }
}

Future<img.ExifData?> _readExif(Uint8List bytes, String mime) async {
  if (mime == 'image/jpeg') return _jpegExif(bytes);
  // Anything else through the shared loader, which decides what it can
  // read (HEIC today). It walks a file; this scratch copy lives only for
  // the read.
  final dir = await Directory.systemTemp.createTemp('share_exif');
  try {
    final file = File(p.join(dir.path, 'source'));
    await file.writeAsBytes(bytes);
    return readLocalExif(file, mime);
  } finally {
    await dir.delete(recursive: true);
  }
}

class _EncodeJob {
  const _EncodeJob({
    required this.rgba,
    required this.width,
    required this.height,
    required this.matrix,
    required this.exif,
    this.overlay = const [],
  });

  final List<PhotoOverlaySprite> overlay;
  final TransferableTypedData rgba;
  final int width;
  final int height;
  final List<double> matrix;
  final img.ExifData? exif;
}

Uint8List _encodeCorrected(_EncodeJob job) => correctedJpeg(
  // Handed over, not copied: unreferenced once the image has its own copy.
  rgba: job.rgba.materialize().asUint8List(),
  width: job.width,
  height: job.height,
  matrix: job.matrix,
  exif: job.exif,
  overlay: job.overlay,
);
