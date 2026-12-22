import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/data/services/pdf_page_renderer.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media_store/data/image_resize_job.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/data/native_image_resize.dart';

/// How many times [ThumbnailGenerator] asks a source that answers
/// [UnavailableKind.stillFetching] before it gives up on the thumbnail.
///
/// A tile settles for "still loading" once a request outlives its budget
/// (30 s), and a thumbnail made off a slow network share can take longer
/// (issue #5587). The upload is not a tile and is not watched: going up
/// without a thumbnail leaves every other device a placeholder for good, so
/// it waits through several budgets. Each ask joins the request still
/// running rather than starting another.
const int kThumbnailStillFetchingAttempts = 10;

/// Best-effort thumbnail production for the upload pipeline (design spec
/// section 9 step 4). Only the gallery source hands back genuinely
/// pre-compressed thumbnail bytes; everything else (including bookmark
/// reads, which return full originals as bytes) is decoded and resized
/// here. Re-encoding drops EXIF (including GPS) from the thumb. Failure
/// never blocks the original's upload: every error path returns null.
class ThumbnailGenerator {
  ThumbnailGenerator({
    required MediaSourceResolverRegistry registry,
    required MediaCacheStore cache,
    PdfThumbRenderer? pdfRenderer,
    int stillFetchingAttempts = kThumbnailStillFetchingAttempts,
  }) : assert(stillFetchingAttempts > 0),
       _stillFetchingAttempts = stillFetchingAttempts,
       _registry = registry,
       _cache = cache,
       _pdfRenderer = pdfRenderer ?? PdfPageRenderer.renderFirstPageJpeg;

  final MediaSourceResolverRegistry _registry;
  final MediaCacheStore _cache;
  final PdfThumbRenderer _pdfRenderer;
  final int _stillFetchingAttempts;
  final _log = LoggerService.forClass(ThumbnailGenerator);

  static const int maxDimension = 512;
  static const int jpegQuality = 80;

  Future<File?> generateFor(MediaItem item) async {
    try {
      final resolver = _registry.resolverFor(item.sourceType);
      final target = Size(maxDimension.toDouble(), maxDimension.toDouble());
      var data = await resolver.resolveThumbnail(item, target: target);
      for (
        var asked = 1;
        asked < _stillFetchingAttempts &&
            data is UnavailableData &&
            data.kind == UnavailableKind.stillFetching;
        asked++
      ) {
        data = await resolver.resolveThumbnail(item, target: target);
      }
      if (item.isDocument) {
        // Opaque documents have no thumbnail; PDFs get a page-1 render.
        if (!item.isPdf) return null;
        return await switch (data) {
          FileData(file: final f) => _stagePdfThumb(file: f),
          BytesData(bytes: final b) => _stagePdfThumb(bytes: b),
          NetworkData() || UnavailableData() => null,
        };
      }
      switch (data) {
        case BytesData(bytes: final b)
            when item.sourceType == MediaSourceType.platformGallery:
          // photo_manager thumbnails are already sized and compressed.
          final staged = await _cache.stagingFile();
          await staged.writeAsBytes(b, flush: true);
          return staged;
        case BytesData(bytes: final b)
            when item.sourceType == MediaSourceType.serviceConnector:
          // Connector renditions are always JPEG regardless of the
          // original's filename: a video row carries a .mp4 name but its
          // rendition is a JPEG poster frame, and decoding by that name
          // would always fail.
          return await _resizeToJpeg(b, 'rendition.jpg');
        case BytesData(bytes: final b):
          // Non-gallery BytesData is the original (e.g. a bookmark read on
          // iOS/macOS): resize and re-encode so full-size bytes and their
          // EXIF/GPS never masquerade as a thumb.
          return await _resizeToJpeg(b, item.originalFilename);
        case FileData(isPoster: false) when item.isVideo:
          // The video itself, not a frame of it (issue #5587): no decoder
          // reads it, and trying would read all of it, off a network share
          // perhaps. A poster comes back marked as one.
          return null;
        case FileData(file: final f):
          // Pass the PATH, not the bytes: the isolate reads the file itself,
          // so a 40 MB original never crosses the message channel and is
          // never resident on the UI isolate at all.
          return await _resizeFileToJpeg(f, item.originalFilename);
        case NetworkData():
        case UnavailableData():
          return null;
      }
    } on Exception catch (e) {
      _log.warning('Thumbnail generation failed for ${item.id}: $e');
      return null;
    }
  }

  Future<File?> _stagePdfThumb({File? file, Uint8List? bytes}) async {
    final jpeg = await _pdfRenderer(
      file: file,
      bytes: bytes,
      maxDimension: maxDimension,
      quality: jpegQuality,
    );
    if (jpeg == null) return null;
    final staged = await _cache.stagingFile();
    await staged.writeAsBytes(jpeg, flush: true);
    return staged;
  }

  /// Decode, resize and re-encode [bytes] as a thumbnail JPEG.
  ///
  /// Decoded by the engine's own codecs and encoded on a background isolate
  /// (issue #3337), so nothing heavy runs on the caller's isolate -- and the
  /// caller is the upload worker on the UI isolate, where one 24 MP frame
  /// decoded in Dart was seconds of frozen app (#1175). A source the engine
  /// rejects goes to the package:image job, where decoding by declared
  /// extension is preserved: the generic decoder probes every format and
  /// permissive ones (TGA) accept arbitrary bytes.
  Future<File?> _resizeToJpeg(Uint8List bytes, String? name) async {
    final staged = await _cache.stagingFile();
    final result = await resizeToJpegFileNative(
      ImageResizeRequest.fromBytes(
        bytes: bytes,
        destinationPath: staged.path,
        declaredName: name,
        maxDimension: maxDimension,
        jpegQuality: jpegQuality,
      ),
    );
    return _staged(staged, result);
  }

  /// [_resizeToJpeg] for a source that is already a file on disk.
  Future<File?> _resizeFileToJpeg(File source, String? name) async {
    final staged = await _cache.stagingFile();
    final result = await resizeToJpegFileNative(
      ImageResizeRequest.fromFile(
        sourcePath: source.path,
        destinationPath: staged.path,
        declaredName: name,
        maxDimension: maxDimension,
        jpegQuality: jpegQuality,
      ),
    );
    return _staged(staged, result);
  }

  /// The staged file on success, null otherwise.
  ///
  /// The job normalises a decoder throw into an outcome, so the reason it
  /// gives is the only record left of a source package:image cannot read;
  /// without this the class would go silent where it used to log. Nothing to
  /// clean up on failure: `stagingFile()` mints a path without creating it,
  /// and the job writes only on success.
  File? _staged(File staged, ImageResizeResult result) {
    if (result.outcome == ImageResizeOutcome.written) return staged;
    final error = result.error;
    if (error != null) _log.warning('Thumbnail source not decodable: $error');
    return null;
  }
}
