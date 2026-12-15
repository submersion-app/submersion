import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/services/media_share_temp_file.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';

const _log = LoggerService('connectorVideoShare');

/// Whether [item] is a video held by a photo service (Immich, Lightroom):
/// what the app stores for it is a poster frame, never the video.
bool isConnectorVideo(MediaItem item) =>
    item.isVideo && item.sourceType == MediaSourceType.serviceConnector;

/// Where in the item's share folder its downloaded original goes: a folder
/// of its own, keeping the file's name. The corrected copy is written beside
/// it in the share folder under the same name with `.mp4`, which for an
/// `.mp4` original (or `.MP4` on a disk that ignores case) would otherwise
/// be the very file the encoder reads.
String connectorVideoShareName(MediaItem item) =>
    p.join('original', item.shareFilename);

/// Fetches the file a shared connector video goes out as. Once [cancelled]
/// completes, a download under way stops and the answer is null.
typedef ConnectorVideoShare =
    Future<File?> Function(MediaItem item, {Future<void>? cancelled});

/// An Immich video's original, downloaded into the item's share folder;
/// null for any other item, without the account's key on this device, when
/// the download fails, or when the diver stops it (a long clip's original
/// takes minutes). A Lightroom video has no original to fetch.
///
/// The download streams to a `.part` file of its own, renamed when
/// complete, so a file already in the share folder is whole and is used
/// again (a share that falls back to the original after a failed colour
/// correction).
final connectorVideoShareProvider = Provider<ConnectorVideoShare>(
  (ref) =>
      (item, {cancelled}) =>
          _downloadImmichVideo(ref, item, cancelled: cancelled),
);

/// Ends a download the diver stopped.
class _DownloadStopped implements Exception {
  const _DownloadStopped();
}

/// [bytes] until [cancelled] completes, when the answer stops being read
/// and the stream ends with [_DownloadStopped].
Stream<List<int>> _untilCancelled(
  Stream<List<int>> bytes,
  Future<void> cancelled,
) {
  StreamSubscription<List<int>>? source;
  late final StreamController<List<int>> out;
  out = StreamController<List<int>>(
    onListen: () {
      source = bytes.listen(out.add, onError: out.addError, onDone: out.close);
      unawaited(
        cancelled.then((_) {
          if (out.isClosed) return;
          unawaited(source?.cancel());
          out.addError(const _DownloadStopped());
          unawaited(out.close());
        }),
      );
    },
    onPause: () => source?.pause(),
    onResume: () => source?.resume(),
    onCancel: () => source?.cancel(),
  );
  return out.stream;
}

Future<File?> _downloadImmichVideo(
  Ref ref,
  MediaItem item, {
  Future<void>? cancelled,
}) async {
  final assetId = item.remoteAssetId;
  if (!isConnectorVideo(item) || assetId == null) return null;
  final account = immichAccountOf(
    await ref.read(immichAccountsProvider.future),
    item,
  );
  if (account == null) return null;
  final client = await ref
      .read(immichAccountAdapterProvider)
      .clientFor(account);
  if (client == null) return null;
  final target = await shareTempFileFor(
    item,
    filename: connectorVideoShareName(item),
  );
  if (await target.exists() && await target.length() > 0) return target;
  // A part file of this download's own: two shares of one video at once
  // would otherwise write into the same file.
  final part = File(
    p.join(
      p.dirname(target.path),
      '${p.basename(target.path)}.${const Uuid().v4()}.part',
    ),
  );
  try {
    final sink = part.openWrite();
    try {
      final bytes = await client.originalStream(assetId);
      await sink.addStream(
        cancelled == null ? bytes : _untilCancelled(bytes, cancelled),
      );
    } finally {
      await sink.close();
    }
    return await settleShareDownload(part, target);
  } on Object catch (e, stackTrace) {
    // A stop the diver asked for is no failure.
    if (e is! _DownloadStopped) {
      _log.warning(
        'Downloading an Immich video to share failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
    try {
      if (await part.exists()) await part.delete();
    } on FileSystemException {
      // Left in the temp folder, which the OS clears.
    }
    return null;
  }
}

/// Moves the finished download [part] to [target]. Two shares of one video
/// at once each download a part of their own, and the second rename can be
/// refused where a file cannot be replaced (Windows, or a target the first
/// share's reader holds open): the file already there is then the same
/// whole original, so it is used and [part] dropped. Anything else rethrows.
@visibleForTesting
Future<File> settleShareDownload(
  File part,
  File target, {
  Future<File> Function(File part, String to)? rename,
}) async {
  try {
    return await (rename ?? (part, to) => part.rename(to))(part, target.path);
  } on FileSystemException {
    if (!await target.exists() || await target.length() == 0) rethrow;
    try {
      await part.delete();
    } on FileSystemException {
      // Left in the temp folder, which the OS clears.
    }
    return target;
  }
}
