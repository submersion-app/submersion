import 'dart:io';
import 'dart:math' show min;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/features/media/data/services/carried_exif.dart';
import 'package:submersion/features/media/data/services/local_exif_loader.dart';
import 'package:submersion/features/media_store/data/image_resize_job.dart';

/// A source decoded and scaled by [NativeImageDecoder], as straight RGBA.
@immutable
class DecodedRgba {
  const DecodedRgba({
    required Uint8List this.rgba,
    required this.width,
    required this.height,
  }) : underCeiling = false;

  /// The source was already within the request's ceiling and the request
  /// asked for such a source to be left alone. Nothing was decoded.
  const DecodedRgba.underCeiling()
    : rgba = null,
      width = 0,
      height = 0,
      underCeiling = true;

  final Uint8List? rgba;
  final int width;
  final int height;
  final bool underCeiling;
}

/// Decodes a request's source to pixels no larger than its ceiling. Throws
/// when it cannot read the source.
typedef NativeImageDecoder =
    Future<DecodedRgba> Function(ImageResizeRequest request);

/// [resizeToJpegFile] with the decode done by Flutter's own codecs
/// (issue #3337).
///
/// The Dart decoder behind [resizeToJpegFile] is slow and holds the whole
/// full-resolution bitmap in memory: about 96 MB for a 24 MP photo, to make
/// a 512px thumbnail. The engine decodes off the UI thread with the
/// platform's codecs and scales as it goes, so only the small result ever
/// reaches Dart. It also reads formats the Dart library cannot, HEIC on
/// Apple platforms among them.
///
/// Flutter cannot encode JPEG, so the small result is still encoded by the
/// Dart library, on a background isolate. And the Dart decoder stays as the
/// [fallback] for whatever the engine rejects (TIFF, for one), so the set of
/// readable formats only grows.
Future<ImageResizeResult> resizeToJpegFileNative(
  ImageResizeRequest request, {
  NativeImageDecoder decode = decodeWithFlutterCodec,
  Future<ImageResizeResult> Function(ImageResizeRequest request) fallback =
      resizeToJpegFile,
}) async {
  final DecodedRgba decoded;
  try {
    decoded = await decode(request);
  } on Object {
    // Whatever the engine made of it, the Dart decoder gets its turn and
    // its verdict is the one reported.
    return fallback(request);
  }
  if (decoded.underCeiling) {
    return const ImageResizeResult(ImageResizeOutcome.underCeiling);
  }
  final sizeBytes = await compute(
    _encodeRgbaToJpegFile,
    _RgbaEncodeJob(
      rgba: decoded.rgba!,
      width: decoded.width,
      height: decoded.height,
      maxDimension: request.maxDimension,
      jpegQuality: request.jpegQuality,
      destinationPath: request.destinationPath,
      exifPath: request.keepMetadata ? request.sourcePath : null,
      exifBytes: request.keepMetadata ? _head(request.sourceBytes) : null,
    ),
  );
  return ImageResizeResult(ImageResizeOutcome.written, sizeBytes: sizeBytes);
}

/// The production [NativeImageDecoder]: the engine's image codecs.
Future<DecodedRgba> decodeWithFlutterCodec(ImageResizeRequest request) async {
  final path = request.sourcePath;
  // From the path where there is one, so the encoded original is never
  // copied onto the Dart heap.
  final buffer = path != null
      ? await ui.ImmutableBuffer.fromFilePath(path)
      : await ui.ImmutableBuffer.fromUint8List(request.sourceBytes!);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final width = descriptor.width;
    final height = descriptor.height;
    final longest = width > height ? width : height;
    if (request.skipWhenUnderCeiling && longest <= request.maxDimension) {
      return const DecodedRgba.underCeiling();
    }
    // One dimension only: the codec keeps the aspect ratio for the other.
    // Neither for a source already small enough, which is never enlarged.
    final shrink = longest > request.maxDimension;
    codec = await descriptor.instantiateCodec(
      targetWidth: shrink && width >= height ? request.maxDimension : null,
      targetHeight: shrink && height > width ? request.maxDimension : null,
    );
    image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (data == null) {
      throw StateError('the decoded image has no pixel data');
    }
    return DecodedRgba(
      rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      width: image.width,
      height: image.height,
    );
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

@immutable
class _RgbaEncodeJob {
  const _RgbaEncodeJob({
    required this.rgba,
    required this.width,
    required this.height,
    required this.maxDimension,
    required this.jpegQuality,
    required this.destinationPath,
    this.exifPath,
    this.exifBytes,
  });

  final Uint8List rgba;
  final int width;
  final int height;
  final int maxDimension;
  final int jpegQuality;
  final String destinationPath;

  /// The source whose JPEG EXIF goes into the output, by path or bytes, or
  /// neither when the request did not keep it.
  final String? exifPath;
  final Uint8List? exifBytes;
}

/// How much of a source file is read for its EXIF: the APP1 segment that
/// holds it sits at the head of a JPEG and is at most 64 KB, so the rest of a
/// multi-megabyte original never needs to be read.
const int _exifHeadBytes = 1 << 20;

/// The first [_exifHeadBytes] of [bytes], as a view: only those can hold
/// the EXIF, and the rest of the original need not cross to the isolate.
Uint8List? _head(Uint8List? bytes) => bytes == null
    ? null
    : Uint8List.sublistView(bytes, 0, min(bytes.length, _exifHeadBytes));

/// [job]'s source EXIF, made safe for the rendition by [carriedExif], or
/// null when it has none to carry: not asked for, neither a JPEG nor a
/// HEIC, or unreadable.
///
/// The format is told from the bytes, not the name, which can be wrong. A
/// JPEG's EXIF sits in its head; a HEIC's is an item the `meta` box points
/// at, so [readLocalExif] walks the file for it (issue #5985). A source
/// handed over as bytes is only read as a JPEG: the compressed upload, the
/// one caller that keeps metadata, always hands over a path.
img.ExifData? _sourceExif(_RgbaEncodeJob job) {
  try {
    final path = job.exifPath;
    var head = job.exifBytes;
    if (head == null && path != null) {
      final file = File(path).openSync();
      try {
        head = file.readSync(_exifHeadBytes);
      } finally {
        file.closeSync();
      }
    }
    if (head == null) return null;
    final img.ExifData? exif;
    if (_isJpeg(head)) {
      exif = img.decodeJpgExif(head);
    } else if (path != null && _isIsoBmff(head)) {
      exif = readLocalExif(File(path), 'image/heic');
    } else {
      return null;
    }
    return carriedExif(exif);
  } on Object {
    // Metadata is a nicety: a source whose head cannot be parsed still
    // gets its rendition, without it.
    return null;
  }
}

/// A JPEG opens with its SOI marker.
bool _isJpeg(Uint8List head) =>
    head.length >= 2 && head[0] == 0xff && head[1] == 0xd8;

/// An ISO-BMFF file (HEIC, HEIF, AVIF) opens with its `ftyp` box.
bool _isIsoBmff(Uint8List head) =>
    head.length >= 8 &&
    head[4] == 0x66 && // f
    head[5] == 0x74 && // t
    head[6] == 0x79 && // y
    head[7] == 0x70; // p

/// The isolate body: JPEG-encodes already-small pixels and writes the file.
/// Returns the file's length.
int _encodeRgbaToJpegFile(_RgbaEncodeJob job) {
  var image = img.Image.fromBytes(
    width: job.width,
    height: job.height,
    bytes: job.rgba.buffer,
    bytesOffset: job.rgba.offsetInBytes,
    numChannels: 4,
  );
  // The ceiling was asked of the codec on the dimensions the file declares.
  // A photo stored rotated declares them one way round and decodes the
  // other, and can come back over the ceiling on its long edge. Cheap to
  // put right here, since the image is already small.
  final longest = image.width > image.height ? image.width : image.height;
  if (longest > job.maxDimension) {
    image = img.copyResize(
      image,
      width: image.width >= image.height ? job.maxDimension : null,
      height: image.height > image.width ? job.maxDimension : null,
    );
  }
  final exif = _sourceExif(job);
  if (exif != null) image.exif = exif;
  final jpeg = img.encodeJpg(image, quality: job.jpegQuality);
  File(job.destinationPath).writeAsBytesSync(jpeg, flush: true);
  return jpeg.length;
}
