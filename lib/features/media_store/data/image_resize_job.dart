import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Decode / resize / re-encode, on a background isolate.
///
/// [ThumbnailGenerator] and [ImageCompressor] both used to run
/// `img.decodeImage` + `img.copyResize` + `img.encodeJpg` inline. Those are
/// pure Dart, so they ran on whichever isolate called them -- and every caller
/// is the media store's upload worker, which lives on the UI isolate. A single
/// 24 MP frame is seconds of uninterrupted CPU there, and the worker drains
/// its queue in a loop, so a backlog froze the app for as long as it took to
/// clear. That is the Windows hang in #1175: a store-backed grid tile
/// constructs the store runtime, the runtime kicks `worker.drain()`, and the
/// drain starts decoding.
///
/// Desktop is the worst case and the platform the bug was reported on: a
/// gallery photo arrives from photo_manager already sized and JPEG-encoded, so
/// mobile often skips the decode entirely, while a local-file original never
/// does.
///
/// Following the codebase's existing convention (`ExifExtractor`,
/// `PhotoPickerServiceDesktop`), the hop is `compute` with a single sendable
/// argument. Prefer [ImageResizeRequest.fromFile]: reading the source inside
/// the isolate keeps multi-megabyte originals off the message channel
/// altogether. The result is written straight to [destinationPath] for the
/// same reason -- only a small record comes back.
@immutable
class ImageResizeRequest {
  /// Reads the source inside the isolate. Preferred: no bytes cross the
  /// message channel.
  const ImageResizeRequest.fromFile({
    required this.sourcePath,
    required this.destinationPath,
    required this.maxDimension,
    required this.jpegQuality,
    this.declaredName,
    this.skipWhenUnderCeiling = false,
    this.keepMetadata = false,
    this.probeUnknownExtensions = true,
  }) : sourceBytes = null;

  /// For callers that already hold the bytes and have no file to point at
  /// (a resolver that returned `BytesData`). The bytes are copied to the
  /// isolate, which is still far cheaper than decoding them here.
  const ImageResizeRequest.fromBytes({
    required Uint8List bytes,
    required this.destinationPath,
    required this.maxDimension,
    required this.jpegQuality,
    this.declaredName,
    this.skipWhenUnderCeiling = false,
    this.keepMetadata = false,
    this.probeUnknownExtensions = true,
  }) : sourcePath = null,
       sourceBytes = bytes;

  final String? sourcePath;
  final Uint8List? sourceBytes;

  /// Where the JPEG lands. Written only on [ImageResizeOutcome.written], so a
  /// caller that staged a path can leave it untouched otherwise.
  final String destinationPath;

  /// Longest edge of the output, in pixels.
  final int maxDimension;

  final int jpegQuality;

  /// Filename whose extension picks the decoder. Decoding by declared
  /// extension matters: package:image's generic probe tries every format and
  /// the permissive ones (TGA) accept arbitrary bytes. An extension it does
  /// not know goes to the probe only when [probeUnknownExtensions] allows.
  final String? declaredName;

  /// When true, a source already within [maxDimension] reports
  /// [ImageResizeOutcome.underCeiling] instead of being re-encoded, so the
  /// caller can upload the untouched original rather than a lossy round-trip.
  /// Thumbnails want the opposite: a small source is still copied out, because
  /// the point is to strip EXIF, not to shrink.
  final bool skipWhenUnderCeiling;

  /// Whether the source's EXIF (capture time, location, camera) goes into
  /// the output, less its orientation, which the decode has applied to the
  /// pixels. package:image's re-encode always kept it; the engine's decode
  /// keeps it only when asked (issue #4699), and reads it from a JPEG or a
  /// HEIC (issue #5985). An upload rendition wants it; a thumbnail must not
  /// carry it.
  final bool keepMetadata;

  /// Whether a [declaredName] whose extension package:image does not know
  /// (HEIC, camera RAW) still goes to its generic probe.
  ///
  /// A thumbnail wants the probe: where the engine has no RAW codec, a RAW
  /// built on TIFF (DNG, NEF, CR2) gives up the preview it opens with. A
  /// compressed upload must not guess, since its rendition stands in for the
  /// original and the probe can read a RAW or a HEIC as garbage (issue
  /// #5985); the source then reports [ImageResizeOutcome.undecodable] and the
  /// original uploads.
  final bool probeUnknownExtensions;
}

/// What [resizeToJpegFile] did.
enum ImageResizeOutcome {
  /// A JPEG was written to `destinationPath`.
  written,

  /// package:image could not decode the source (HEIC on desktop, a video, a
  /// truncated file).
  undecodable,

  /// The source was already within `maxDimension` and
  /// `skipWhenUnderCeiling` was set. Nothing was written.
  underCeiling,
}

@immutable
class ImageResizeResult {
  const ImageResizeResult(this.outcome, {this.sizeBytes = 0, this.error});

  final ImageResizeOutcome outcome;

  /// Length of the written JPEG; 0 for the other outcomes.
  final int sizeBytes;

  /// Why the source could not be decoded, when the decoder said so out loud.
  ///
  /// Carried back as a STRING rather than by letting the exception escape the
  /// isolate. package:image throws for a malformed source of a known
  /// extension (`decodeNamedImage` on a truncated JPEG raises "Start Of Image
  /// marker not found") and returns null for one it merely does not
  /// recognise; both are the same fact to a caller, so the job normalises
  /// them into [ImageResizeOutcome.undecodable] and keeps the detail here for
  /// the log.
  final String? error;
}

/// Runs [request] on a background isolate.
Future<ImageResizeResult> resizeToJpegFile(ImageResizeRequest request) =>
    compute(runImageResizeRequest, request);

/// The isolate body. Top-level and public so a test can exercise the work
/// itself without paying for an isolate spawn per case.
@visibleForTesting
ImageResizeResult runImageResizeRequest(ImageResizeRequest request) {
  final path = request.sourcePath;
  final bytes = path != null
      ? File(path).readAsBytesSync()
      : request.sourceBytes!;

  final name = request.declaredName;
  final img.Image? decoded;
  try {
    final named = name != null && name.contains('.')
        ? _decoderForName(name)
        : null;
    if (named != null) {
      decoded = named.decode(bytes);
    } else if (name == null ||
        !name.contains('.') ||
        request.probeUnknownExtensions) {
      // What img.decodeNamedImage does for a name it does not know. For a
      // thumbnail it finds the preview a RAW built on TIFF opens with.
      decoded = img.decodeImage(bytes);
    } else {
      // A compressed upload: the probe can read a camera RAW or a HEIC as
      // garbage, which would then be stored instead of the original
      // (issue #5985).
      decoded = null;
    }
  } on Exception catch (e) {
    // A malformed source of a known extension throws instead of returning
    // null. Left to escape, it would cross the isolate boundary and reach the
    // caller as a bare exception, losing the outcome the caller switches on.
    return ImageResizeResult(
      ImageResizeOutcome.undecodable,
      error: e.toString(),
    );
  }
  if (decoded == null) {
    return const ImageResizeResult(ImageResizeOutcome.undecodable);
  }

  final longest = decoded.width > decoded.height
      ? decoded.width
      : decoded.height;
  if (request.skipWhenUnderCeiling && longest <= request.maxDimension) {
    return const ImageResizeResult(ImageResizeOutcome.underCeiling);
  }

  // Width only: passing both dimensions resizes to exact bounds and distorts
  // the aspect ratio.
  final resized = longest > request.maxDimension
      ? img.copyResize(
          decoded,
          width: decoded.width >= decoded.height ? request.maxDimension : null,
          height: decoded.height > decoded.width ? request.maxDimension : null,
        )
      : decoded;

  final jpeg = img.encodeJpg(resized, quality: request.jpegQuality);
  File(request.destinationPath).writeAsBytesSync(jpeg, flush: true);
  return ImageResizeResult(ImageResizeOutcome.written, sizeBytes: jpeg.length);
}

/// Extensions that name a JPEG but that package:image, which knows only
/// `.jpg` and `.jpeg`, does not recognise. The generic probe used to find
/// the JPEG behind them; the named lookup needs telling.
const _jpegAliases = ['.jfif', '.jpe', '.jif'];

/// package:image's decoder for the format [name]'s extension declares, or
/// null for one it does not know.
img.Decoder? _decoderForName(String name) {
  final lower = name.toLowerCase();
  if (_jpegAliases.any(lower.endsWith)) return img.JpegDecoder();
  return img.findDecoderForNamedImage(name);
}
