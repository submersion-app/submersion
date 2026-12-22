import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:submersion/core/services/media_store/media_object_store.dart';

/// A store that can continue a download where an earlier one stopped, and
/// stop one between chunks (issue #5443).
///
/// The offline copies keeper downloads whole libraries of video on a phone
/// that sleeps, loses signal and is closed mid-file. Starting every file from
/// zero would never finish a large one on a poor connection.
abstract interface class ResumableDownloadStore {
  /// Downloads [key] into [partial], appending from its current length.
  ///
  /// [onProgress] reports bytes held so far, those already in [partial]
  /// included, against the object's size. [isCancelled] is asked before each
  /// chunk; when it answers true this throws [DownloadCancelled] and leaves
  /// [partial] as it stands, so the next call resumes. A partial longer than
  /// the object is a leftover of another version and is started again.
  ///
  /// Throws a [MediaStoreException] with [MediaStoreErrorKind.notFound] when
  /// the object is absent.
  Future<void> getFileFrom(
    String key,
    File partial, {
    TransferProgressCallback? onProgress,
    bool Function()? isCancelled,
  });
}

/// Thrown by [ResumableDownloadStore.getFileFrom] when its caller asked it to
/// stop. The partial file is left in place.
class DownloadCancelled implements Exception {
  const DownloadCancelled();

  @override
  String toString() => 'DownloadCancelled';
}

/// Thrown by a range reader when the server sent the whole object instead of
/// the range: [appendRanges] then writes it as the file, rather than asking
/// for the next range and getting the whole object again, once per chunk.
class WholeObjectAnswer implements Exception {
  const WholeObjectAnswer(this.bytes);

  final Uint8List bytes;
}

/// Whether a ranged answer of [length] bytes is the whole object of [total]
/// bytes when [wanted] bytes were asked for: a server that ignored `Range`.
bool isWholeObject(int length, {required int wanted, required int total}) =>
    length == total && total > wanted;

/// Appends [readRange]'s pieces to [partial] until it holds [total] bytes.
///
/// [readRange] must return exactly the bytes asked for, or fewer when the
/// object ends first. When the server ignored `Range` and sent the whole
/// object, it throws [WholeObjectAnswer] and the object becomes the file.
Future<void> appendRanges({
  required String key,
  required File partial,
  required int total,
  required int chunkBytes,
  required Future<Uint8List> Function(int start, int endInclusive) readRange,
  TransferProgressCallback? onProgress,
  bool Function()? isCancelled,
}) async {
  var received = await partial.exists() ? await partial.length() : 0;
  final raf = await partial.open(
    mode: received > total ? FileMode.write : FileMode.append,
  );
  if (received > total) received = 0;
  try {
    while (received < total) {
      if (isCancelled?.call() ?? false) throw const DownloadCancelled();
      final end = min(received + chunkBytes, total) - 1;
      final Uint8List bytes;
      try {
        bytes = await readRange(received, end);
      } on WholeObjectAnswer catch (whole) {
        await raf.truncate(0);
        await raf.setPosition(0);
        await raf.writeFrom(whole.bytes);
        received = whole.bytes.length;
        onProgress?.call(received, total);
        break;
      }
      if (bytes.isEmpty) {
        // As in the adapters' getFile: an empty piece would re-ask for the
        // same range forever (#1175). Something on the path answered badly.
        throw MediaStoreException(
          'empty range for $key at byte $received of $total',
          kind: MediaStoreErrorKind.transient,
        );
      }
      await raf.writeFrom(bytes);
      received += bytes.length;
      onProgress?.call(received, total);
    }
    await raf.flush();
  } finally {
    await raf.close();
  }
}

/// A ranged answer of an object of [total] bytes, cut to [start] ..
/// [endInclusive], for clients that do not report the status.
///
/// An answer the size of the whole object is a server that ignored `Range`,
/// so it starts at byte 0. Any other answer longer than the range is a
/// `206` that ran past its end, and starts at [start].
Uint8List cutRangeAnswer(
  Uint8List bytes, {
  required int start,
  required int endInclusive,
  required int total,
}) {
  final wanted = endInclusive - start + 1;
  if (bytes.length <= wanted) return bytes;
  if (bytes.length == total) {
    return Uint8List.sublistView(bytes, start, min(endInclusive + 1, total));
  }
  return Uint8List.sublistView(bytes, 0, wanted);
}
