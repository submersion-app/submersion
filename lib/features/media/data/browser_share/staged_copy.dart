import 'dart:math';
import 'dart:typed_data';

import 'package:submersion_transcoder/submersion_transcoder.dart';

import 'package:submersion/core/platform/browser_downloads.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/media_streaming.dart';
import 'package:submersion/features/media/data/browser_share/share_version.dart';

/// How often one piece is asked for before a lost connection ends the copy.
const _attempts = 3;

/// Copies [version] from [store] into [stage] a piece at a time (issue
/// #4169), so a long video is never held in memory. True once every byte is
/// there; false when [cancel] stopped it, which it does at once, a read
/// under way included.
///
/// Whatever keeps it from finishing drops [stage]. A lost connection is
/// tried again from the same place; anything else is thrown.
Future<bool> copyToStage(
  RangeReadStore store,
  ShareVersion version,
  StagedDownload stage, {
  required ColorEncodeCancel cancel,
  void Function(double fraction)? onProgress,
  int pieceBytes = 8 * 1024 * 1024,
  Duration retryDelay = const Duration(seconds: 1),
}) async {
  var finished = false;
  try {
    final size = version.sizeBytes;
    if (size == null) {
      throw const MediaStoreException(
        'the store does not say how large the file is',
        kind: MediaStoreErrorKind.fatal,
      );
    }
    var at = 0;
    while (at < size) {
      final piece = await _orCancelled(
        cancel,
        _readPiece(
          store,
          version.key,
          start: at,
          endInclusive: min(at + pieceBytes, size) - 1,
          cancel: cancel,
          retryDelay: retryDelay,
        ),
      );
      if (piece == null || cancel.isCancelled) return false;
      if (piece.isEmpty) {
        throw const MediaStoreException(
          'the file ended early',
          kind: MediaStoreErrorKind.fatal,
        );
      }
      await stage.add(piece);
      at += piece.length;
      onProgress?.call(at / size);
    }
    return finished = !cancel.isCancelled;
  } finally {
    if (!finished) await stage.discard();
  }
}

/// [work]'s result, or null as soon as [cancel] is called. A failure that
/// comes after that is dropped with the rest of the work.
Future<T?> _orCancelled<T>(ColorEncodeCancel cancel, Future<T> work) {
  work.ignore();
  return Future.any<T?>([work, cancel.whenCancelled.then((_) => null)]);
}

Future<Uint8List> _readPiece(
  RangeReadStore store,
  String key, {
  required int start,
  required int endInclusive,
  required ColorEncodeCancel cancel,
  required Duration retryDelay,
}) async {
  for (var attempt = 1; ; attempt++) {
    try {
      return await store.readRange(
        key,
        start: start,
        endInclusive: endInclusive,
      );
    } on MediaStoreException catch (e) {
      if (e.kind != MediaStoreErrorKind.transient ||
          attempt == _attempts ||
          cancel.isCancelled) {
        rethrow;
      }
      await Future<void>.delayed(retryDelay);
    }
  }
}
