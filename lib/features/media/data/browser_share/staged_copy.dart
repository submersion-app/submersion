import 'dart:async';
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
/// Whatever keeps it from finishing drops [stage]. A read that fails is
/// tried again from the same place before its error is thrown. A server that
/// ignores ranges is read once from the start instead.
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
  _WholeReader? reader;
  try {
    final size = version.sizeBytes;
    if (size == null) {
      throw const MediaStoreException(
        'the store does not say how large the file is',
        kind: MediaStoreErrorKind.fatal,
      );
    }
    var at = 0;
    _WholeReader? whole;
    while (at < size) {
      final wanted = min(pieceBytes, size - at);
      final Uint8List? piece;
      try {
        piece = await _orCancelled(
          cancel,
          whole?.next(wanted) ??
              _readPiece(
                store,
                version.key,
                start: at,
                endInclusive: at + wanted - 1,
                cancel: cancel,
                retryDelay: retryDelay,
              ),
        );
      } on RangeIgnored {
        whole = reader = _WholeReader(
          (store as WholeReadStore).readWhole(version.key),
          skip: at,
        );
        continue;
      }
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
    reader?.stop();
    if (!finished) await stage.discard();
  }
}

/// Reads one streamed answer in pieces, from byte [skip] on.
class _WholeReader {
  _WholeReader(Stream<List<int>> body, {required int skip})
    : _chunks = StreamIterator(body),
      _skip = skip;

  final StreamIterator<List<int>> _chunks;
  int _skip;

  /// What arrived past the end of the last piece.
  Uint8List _rest = Uint8List(0);

  /// The next [bytes] bytes; fewer, or none, when the answer ends first.
  Future<Uint8List> next(int bytes) async {
    final read = BytesBuilder(copy: false)..add(_rest);
    _rest = Uint8List(0);
    while (read.length < bytes && await _chunks.moveNext()) {
      final chunk = _chunks.current;
      final skipped = min(_skip, chunk.length);
      _skip -= skipped;
      read.add(skipped == 0 ? chunk : chunk.sublist(skipped));
    }
    final all = read.takeBytes();
    if (all.length <= bytes) return all;
    _rest = Uint8List.sublistView(all, bytes);
    return Uint8List.sublistView(all, 0, bytes);
  }

  /// Stops the rest coming. Not waited for: a stalled connection may never
  /// answer.
  void stop() => _chunks.cancel().ignore();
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
      return store is WholeReadStore
          ? await store.readHonouredRange(
              key,
              start: start,
              endInclusive: endInclusive,
            )
          : await store.readRange(
              key,
              start: start,
              endInclusive: endInclusive,
            );
    } on RangeIgnored {
      rethrow;
    } on Exception catch (e) {
      if (attempt == _attempts || cancel.isCancelled || _isFinal(e)) rethrow;
      await Future<void>.delayed(retryDelay);
    }
  }
}

/// Whether asking again cannot help: the file is gone, or the store refused
/// the sign-in. Any other error may pass, whatever its kind says (Dropbox
/// calls a brief 503 fatal).
bool _isFinal(Exception error) =>
    error is MediaStoreException &&
    (error.kind == MediaStoreErrorKind.notFound ||
        error.kind == MediaStoreErrorKind.auth);
