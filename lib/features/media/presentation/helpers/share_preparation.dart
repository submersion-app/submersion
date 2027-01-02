import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:submersion_transcoder/submersion_transcoder.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/data/services/media_share_temp_file.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/helpers/connector_video_share.dart';
import 'package:submersion/features/media/presentation/helpers/share_color_matrix.dart';
import 'package:submersion/features/media/presentation/helpers/video_share_timeline.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/linux_ffmpeg_providers.dart';

final _log = LoggerService.forClass(VideoShareProgress);

/// This platform's colour encoder for shared and exported videos (issue
/// #3521); null where there is none. On Linux that is while no ffmpeg that
/// can write them is installed (issue #3606), looked for again each time
/// something starts watching this and when the app comes back to the front.
final colorEncoderProvider = Provider.autoDispose<ColorEncoder?>((ref) {
  if (ref.watch(isLinuxPlatformProvider)) {
    ref.watch(linuxFfmpegCheckProvider);
    if (!linuxFfmpegEncodes) return null;
  }
  return colorEncoderForThisPlatform();
});

/// The encoder for a share that needs one now. On Linux an ffmpeg installed
/// since the last look, which only a page watching [colorEncoderProvider]
/// repeats, is looked for before the answer is that there is none.
Future<ColorEncoder?> _encoderForShare(WidgetRef ref) async {
  final known = ref.read(colorEncoderProvider);
  if (known != null || !ref.read(isLinuxPlatformProvider)) return known;
  await ref.read(ffmpegProbeProvider)();
  ref.invalidate(colorEncoderProvider);
  return ref.read(colorEncoderProvider);
}

/// Where a share is in re-encoding its corrected videos: the [index]th of
/// [total] (1-based), [fraction] of the way through, or null while its
/// correction is still being worked out.
class VideoShareProgress {
  const VideoShareProgress({
    required this.index,
    required this.total,
    this.fraction,
  });

  final int index;
  final int total;
  final double? fraction;
}

/// How preparing a share ended.
sealed class SharePreparation {
  const SharePreparation();
}

/// The files to share, and the videos whose correction could not be
/// applied (left out of [files], for the diver to share as originals).
final class ShareReady extends SharePreparation {
  const ShareReady({
    required this.files,
    required this.failedVideos,
    required this.correctedCopies,
  });

  final List<XFile> files;
  final List<MediaItem> failedVideos;

  /// The corrected copies written, the linked videos copied, and the photo
  /// service originals downloaded and not replaced by one, to delete if the
  /// share is abandoned.
  final List<File> correctedCopies;
}

/// The diver cancelled; every corrected copy written was deleted.
final class ShareCancelled extends SharePreparation {
  const ShareCancelled();
}

/// The system stopped an encode (the app went into the background); every
/// corrected copy written was deleted.
final class ShareInterrupted extends SharePreparation {
  const ShareInterrupted();
}

/// Prepares [items] for the share sheet (issue #3521). Photos and videos
/// with nothing to correct are shared as today ([writeShareFileFor]); a
/// video with a correction is re-encoded into its share folder with the
/// colour timeline the viewer draws it with.
///
/// A video whose correction cannot be applied (no encoder, no file, an
/// encoder failure) is listed in [ShareReady.failedVideos] and the rest
/// carry on; a photo service video that cannot be downloaded is left out.
/// [cancel] stops it ([ShareCancelled]), a download under way included; a
/// failure or a stop the diver did not ask for during an encode in which
/// the app went into the background (the [backgroundEntries] count moved)
/// is [ShareInterrupted].
Future<SharePreparation> prepareShareFiles(
  WidgetRef ref,
  List<MediaItem> items, {
  required void Function(VideoShareProgress progress) onProgress,
  required ColorEncodeCancel cancel,
  int Function()? backgroundEntries,
}) async {
  final written = <File>[];
  try {
    return await _prepare(
      ref,
      items,
      onProgress: onProgress,
      cancel: cancel,
      backgroundEntries: backgroundEntries,
      written: written,
    );
  } catch (_) {
    // A resolve that throws part-way leaves no corrected copy behind.
    await deleteShareCopies(written);
    rethrow;
  }
}

Future<SharePreparation> _prepare(
  WidgetRef ref,
  List<MediaItem> items, {
  required void Function(VideoShareProgress progress) onProgress,
  required ColorEncodeCancel cancel,
  required int Function()? backgroundEntries,
  required List<File> written,
}) async {
  final total = items.where((i) => videoMayNeedCorrection(ref, i)).length;
  final files = <XFile>[];
  final failed = <MediaItem>[];
  var index = 0;
  Future<ColorEncoder?>? encoderLook;

  Future<SharePreparation> abandon(SharePreparation outcome) async {
    await deleteShareCopies(written);
    return outcome;
  }

  for (final item in items) {
    if (cancel.isCancelled) return abandon(const ShareCancelled());
    if (!videoMayNeedCorrection(ref, item)) {
      // A photo service's video downloads here too: Cancel stops it, and
      // the download goes with the copies if the share goes no further.
      final original = await _originalFile(
        ref,
        item,
        cancelled: cancel.whenCancelled,
        downloads: written,
      );
      if (cancel.isCancelled) return abandon(const ShareCancelled());
      if (original != null) files.add(original);
      continue;
    }

    index++;
    onProgress(VideoShareProgress(index: index, total: total));
    final current = index;
    // A photo service's video is fetched first: the app holds only its
    // poster frame. The download is the whole original, so it goes with
    // the copies when the share goes no further (cancelled, interrupted,
    // or the original declined after a failed correction), and at once
    // when its corrected copy is made, which is what goes out instead.
    // Cancel stops it: a long clip's original takes minutes to arrive.
    final download = isConnectorVideo(item)
        ? await ref.read(connectorVideoShareProvider)(
            item,
            cancelled: cancel.whenCancelled,
          )
        : null;
    if (download != null) written.add(download);
    if (cancel.isCancelled) return abandon(const ShareCancelled());
    // Not had at all (offline, no key here, a key without
    // `asset.download`): no correction failed, and no original could go
    // out in its place, so it is not offered as one. The share goes on
    // without it.
    if (isConnectorVideo(item) && download == null) continue;
    final path = isConnectorVideo(item)
        ? download?.path
        : await _filePathFor(ref, item);
    final bookmarkRef = item.bookmarkRef;
    if (path == null && (bookmarkRef == null || bookmarkRef.isEmpty)) {
      failed.add(item);
      continue;
    }
    // The viewer streams a photo service's video, so it has no frames to
    // correct by and uses the poster's colour: the copy is corrected as the
    // diver saw it, though it is encoded from the download.
    final timeline = await videoShareTimelineFor(
      ref,
      item,
      path: isConnectorVideo(item) ? null : path,
    );
    if (timeline == null) {
      final original = await _originalFile(ref, item, downloads: written);
      if (original != null) files.add(original);
      continue;
    }
    final encoder = await (encoderLook ??= _encoderForShare(ref));
    if (encoder == null) {
      failed.add(item);
      continue;
    }

    final filename = p.setExtension(item.shareFilename, '.mp4');
    final output = await shareTempFileFor(item, filename: filename);
    final backgroundBefore = backgroundEntries?.call() ?? 0;
    try {
      final opened = await ref.read(videoFileAccessProvider)<bool>(
        path: path,
        bookmarkRef: bookmarkRef,
        read: (source) async {
          await encoder.encodeWithColor(
            source: File(source),
            output: output,
            timeline: timeline,
            cancel: cancel,
            onProgress: (f) => onProgress(
              VideoShareProgress(index: current, total: total, fraction: f),
            ),
          );
          return true;
        },
      );
      if (opened == null) {
        failed.add(item);
        continue;
      }
      if (download != null) {
        written.remove(download);
        await deleteShareCopies([download]);
      }
      written.add(output);
      files.add(XFile(output.path, mimeType: 'video/mp4', name: filename));
    } on TranscodeCancelledException {
      await deleteShareCopies([output]);
      return abandon(
        cancel.isCancelled ? const ShareCancelled() : const ShareInterrupted(),
      );
    } on Object catch (e, stackTrace) {
      await deleteShareCopies([output]);
      if ((backgroundEntries?.call() ?? 0) != backgroundBefore) {
        return abandon(const ShareInterrupted());
      }
      _log.warning(
        'Applying the colour correction to a shared video failed',
        error: e,
        stackTrace: stackTrace,
      );
      failed.add(item);
    }
  }
  if (cancel.isCancelled) return abandon(const ShareCancelled());
  return ShareReady(
    files: files,
    failedVideos: failed,
    correctedCopies: written,
  );
}

/// The share files for [items] as they are, without any video correction:
/// for videos whose correction could not be applied.
Future<List<XFile>> originalShareFiles(
  WidgetRef ref,
  List<MediaItem> items,
) async => [for (final item in items) ?await _originalFile(ref, item)];

/// Deletes corrected copies (and any encoder '.tmp' beside them).
Future<void> deleteShareCopies(List<File> copies) async {
  for (final file in copies) {
    for (final f in [file, File('${file.path}.tmp')]) {
      try {
        if (await f.exists()) await f.delete();
      } on FileSystemException catch (e) {
        _log.warning('Could not delete a share copy "${f.path}"', error: e);
      }
    }
  }
}

/// Whether a share of [items] shows the progress dialog, with its Cancel:
/// for a video that may be re-encoded, and for a photo service's video,
/// whose original downloads first and can take minutes.
bool shareShowsVideoProgress(WidgetRef ref, List<MediaItem> items) => items.any(
  (item) => isConnectorVideo(item) || videoMayNeedCorrection(ref, item),
);

/// The share file for [item] as it is. A photo service's video downloads
/// first: [cancelled] stops that, and the download is added to [downloads],
/// as is the copy of a linked video.
Future<XFile?> _originalFile(
  WidgetRef ref,
  MediaItem item, {
  Future<void>? cancelled,
  List<File>? downloads,
}) async {
  // The stored bytes of a photo service's video are its poster frame, which
  // would go out under the video's name: share the video, or nothing.
  if (isConnectorVideo(item)) {
    final file = await ref.read(connectorVideoShareProvider)(
      item,
      cancelled: cancelled,
    );
    if (file == null) return null;
    downloads?.add(file);
    return XFile(
      file.path,
      name: item.shareFilename,
      mimeType: item.shareMimeType,
    );
  }
  final linked = await _linkedVideoCopy(ref, item);
  if (linked != null) {
    downloads?.add(linked);
    return XFile(
      linked.path,
      name: item.shareFilename,
      mimeType: item.shareMimeType,
    );
  }
  final resolved = await ref.read(exportBytesProvider(item).future);
  final original = resolved.bytes;
  if (resolved.isUnavailable || original == null) return null;
  final bytes = await _renditionToCorrect(ref, item, original) ?? original;
  return writeShareFileFor(ref, namedForShareBytes(item, bytes), bytes);
}

/// A copy in the share folder of the linked video [item], made on disk so a
/// long clip is never held in memory (issue #3606). Null for anything else,
/// and when the file cannot be read, where its bytes are tried.
///
/// Throws when the copy cannot be written (a full disk): the bytes would
/// have to be written to the same place, with the whole clip in memory.
Future<File?> _linkedVideoCopy(WidgetRef ref, MediaItem item) async {
  if (!item.isVideo || item.sourceType != MediaSourceType.localFile) {
    return null;
  }
  final path = await _filePathFor(ref, item);
  final bookmarkRef = item.bookmarkRef;
  if (path == null && (bookmarkRef == null || bookmarkRef.isEmpty)) return null;
  final target = await shareTempFileFor(item, filename: item.shareFilename);
  (FileSystemException, StackTrace)? unwritten;
  File? copy;
  try {
    copy = await ref.read(videoFileAccessProvider)<File?>(
      path: path,
      bookmarkRef: bookmarkRef,
      read: (source) async {
        try {
          // An earlier share's copy may be read-only, as its source was.
          if (await target.exists()) await target.delete();
          return await File(source).copy(target.path);
        } on FileSystemException catch (e, stackTrace) {
          // Asked here, while a bookmarked file is still open to the app.
          if (!await _isReadable(File(source))) rethrow;
          unwritten = (e, stackTrace);
          return null;
        }
      },
    );
  } on FileSystemException catch (e, stackTrace) {
    _log.warning(
      'Reading a linked video to share failed',
      error: e,
      stackTrace: stackTrace,
    );
  }
  if (copy == null) await deleteShareCopies([target]);
  if (unwritten case (final error, final stackTrace)?) {
    Error.throwWithStackTrace(error, stackTrace);
  }
  return copy;
}

/// Whether [file] opens for reading.
Future<bool> _isReadable(File file) async {
  try {
    final opened = await file.open();
    await opened.close();
    return true;
  } on FileSystemException {
    return false;
  }
}

/// A photo service's rendition, to share in place of its [original] when
/// this platform cannot read the original (a RAW, a HEIC on Windows or
/// Linux) and a colour correction applies: the correction needs pixels, and
/// the rendition has them, as an overlay export falls back to it. Null for
/// anything else, where the original goes out as it is.
Future<Uint8List?> _renditionToCorrect(
  WidgetRef ref,
  MediaItem item,
  Uint8List original,
) async {
  if (item.sourceType != MediaSourceType.serviceConnector ||
      item.mediaType != MediaType.photo ||
      await _decodable(original)) {
    return null;
  }
  final rendition = (await ref.read(mediaBytesProvider(item).future)).bytes;
  if (rendition == null || !await _decodable(rendition)) return null;
  final matrix = await shareColorMatrixFor(ref, item, rendition);
  return matrix.isIdentity ? null : rendition;
}

/// Whether this platform's image codecs read [bytes]. Only the header is
/// parsed: nothing is decoded.
Future<bool> _decodable(Uint8List bytes) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    return true;
  } on Object {
    return false;
  } finally {
    descriptor?.dispose();
    buffer?.dispose();
  }
}

/// [item] named for the [bytes] it shares. A photo service's preview
/// stands in where its original cannot be had (a key without
/// `asset.download`, the server offline): those bytes are a JPEG, or a WebP
/// where the server makes its previews so, and go out as one, under the
/// original's name with `.jpg` or `.webp`, never as the HEIC or RAW the
/// original's name says. Any other item, or bytes of neither kind, keep the
/// original's name.
MediaItem namedForShareBytes(MediaItem item, Uint8List bytes) {
  if (item.sourceType != MediaSourceType.serviceConnector) return item;
  final (extension, mime) = isJpegBytes(bytes)
      ? ('.jpg', 'image/jpeg')
      : _isWebp(bytes)
      ? ('.webp', 'image/webp')
      : (null, null);
  if (extension == null || item.shareMimeType == mime) return item;
  return item.copyWith(
    originalFilename:
        '${p.basenameWithoutExtension(item.shareFilename)}$extension',
  );
}

/// The JPEG start-of-image marker.
bool isJpegBytes(Uint8List bytes) =>
    bytes.length > 2 &&
    bytes[0] == 0xFF &&
    bytes[1] == 0xD8 &&
    bytes[2] == 0xFF;

/// A RIFF container whose form type is `WEBP`.
bool _isWebp(Uint8List bytes) =>
    bytes.length >= 12 &&
    String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
    String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';

Future<String?> _filePathFor(WidgetRef ref, MediaItem item) async {
  try {
    return await ref.read(resolvedFilePathProvider(item).future);
  } on Object catch (e, stackTrace) {
    _log.warning(
      'Resolving a shared video\'s file failed',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  }
}
