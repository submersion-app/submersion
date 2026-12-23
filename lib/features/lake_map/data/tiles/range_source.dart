import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Why a byte range could not be read.
class RangeReadException implements Exception {
  const RangeReadException(this.detail, {this.transient = true, this.status});

  final String detail;

  /// Worth retrying later (network, timeout, server error, a source closed
  /// under the read), as against a missing or changed file.
  final bool transient;

  /// The HTTP status of the answer that ended the read, when one did.
  final int? status;

  /// The file is not there to read (404, 410), or the server ignores range
  /// requests (200): asking again will not help, as against a refusal (403)
  /// that may be lifted.
  bool get unreadable => const {200, 404, 410}.contains(status);

  @override
  String toString() => 'RangeReadException($detail)';
}

/// The file on the server is no longer the one a source began reading: an
/// answer gave it another size. Directories read from the old file point
/// into the new one at the wrong places, so the reader must be opened again.
class ArchiveChangedException extends RangeReadException {
  const ArchiveChangedException(super.detail) : super(transient: false);
}

/// What a 206 answer says it holds, from `Content-Range: bytes a-b/total`:
/// the first and last byte and the file's size (null when the server sends
/// `*`). Null when [header] is missing or in another form.
({int start, int end, int? total})? parseContentRange(String? header) {
  if (header == null) return null;
  final m = RegExp(r'^\s*bytes\s+(\d+)-(\d+)/(\d+|\*)\s*$').firstMatch(header);
  if (m == null) return null;
  final start = int.tryParse(m[1]!);
  final end = int.tryParse(m[2]!);
  final total = m[3] == '*' ? null : int.tryParse(m[3]!);
  if (start == null || end == null || (m[3] != '*' && total == null)) {
    return null;
  }
  return (start: start, end: end, total: total);
}

/// Random access to the bytes of one file, local or remote.
abstract interface class RangeSource {
  /// [length] bytes from [offset]; fewer only at the end of the file. A
  /// source that cannot tell the end of the file from a read cut short
  /// refuses the read as transient, so readers can take a short read as
  /// the file's end.
  Future<Uint8List> read(int offset, int length);

  /// Releases the source. A read asked for after close fails with a
  /// transient [RangeReadException], and so may one still running (a
  /// network source aborts its requests); the caller reads again from a new
  /// source. A source may instead finish the reads asked for before close,
  /// as a local file does before it closes its handle.
  Future<void> close();
}

/// A local file, for a lake downloaded for offline use.
class FileRangeSource implements RangeSource {
  FileRangeSource(this.file);

  final File file;
  RandomAccessFile? _raf;
  Future<void> _queue = Future.value();
  bool _closed = false;

  @override
  Future<Uint8List> read(int offset, int length) {
    // A read asked for after close must not open the file again: nothing
    // would close that handle, and on Windows it keeps the file locked.
    // One asked for before still runs: close waits for it, then closes.
    final refused = _closed;
    // RandomAccessFile allows one operation at a time: serialize.
    final result = _queue.then((_) async {
      if (refused) throw const RangeReadException('source closed');
      try {
        final raf = _raf ??= await file.open();
        await raf.setPosition(offset);
        return await raf.read(length);
      } on FileSystemException catch (e) {
        // A missing or unreadable copy: readers expect a range error.
        throw RangeReadException('$e', transient: false);
      }
    });
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  @override
  Future<void> close() async {
    _closed = true;
    await _queue;
    await _raf?.close();
    _raf = null;
  }
}

/// A file served over HTTP range requests, such as a GitHub release asset.
///
/// GitHub answers every asset request with a redirect to a signed storage
/// URL that stays valid for a few minutes; following it each time costs an
/// extra round trip per tile. The target is kept for [redirectTtl] and
/// dropped when the storage host refuses it. At most [maxConcurrent]
/// requests run at a time; network failures, timeouts and server errors are
/// retried [retries] times with a growing pause. A timed-out attempt is
/// aborted before the next one starts, so a stalled request never runs on
/// beside its retry.
///
/// The file's size is taken from the first answer's Content-Range; a later
/// answer for another size fails as [ArchiveChangedException] (the pack
/// replaces release assets in place), and one for another range is refused.
class HttpRangeSource implements RangeSource {
  HttpRangeSource(
    this.url, {
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
    this.retries = 2,
    this.maxConcurrent = 6,
    this.redirectTtl = const Duration(minutes: 4),
    DateTime Function()? clock,
    Duration retryPause = const Duration(milliseconds: 300),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _clock = clock ?? DateTime.now,
       _retryPause = retryPause;

  final Uri url;
  final Duration timeout;
  final int retries;
  final int maxConcurrent;
  final Duration redirectTtl;
  final http.Client _client;
  final bool _ownsClient;
  final DateTime Function() _clock;
  final Duration _retryPause;

  Uri? _target;
  DateTime? _targetUntil;

  /// The file's size, from the first answer that gave it.
  int? _size;
  int _running = 0;
  final Queue<Completer<void>> _waiting = Queue();

  /// The abort switches of the requests in flight, for [close].
  final Set<Completer<void>> _aborts = {};
  bool _closed = false;

  @override
  Future<Uint8List> read(int offset, int length) async {
    if (length <= 0) return Uint8List(0);
    _checkOpen();
    await _acquire();
    try {
      for (var attempt = 0; ; attempt++) {
        _checkOpen();
        try {
          return await _readOnce(offset, length);
        } on RangeReadException catch (e) {
          // A closed source is not retried: its client is gone.
          if (_closed || !e.transient || attempt >= retries) rethrow;
          await Future<void>.delayed(_retryPause * (attempt * 2 + 1));
        }
      }
    } finally {
      _release();
    }
  }

  void _checkOpen() {
    if (_closed) throw const RangeReadException('source closed');
  }

  /// One attempt: at most the asset URL, its redirect and one fresh
  /// redirect when a kept target is refused ([hops] bounds the chain).
  Future<Uint8List> _readOnce(int offset, int length, {int hops = 0}) async {
    if (hops > 3) throw const RangeReadException('too many redirects');
    final now = _clock();
    final cached = _target != null && _targetUntil!.isAfter(now);
    final abort = Completer<void>();
    _aborts.add(abort);
    try {
      final response = await _send(
        cached ? _target! : url,
        offset,
        length,
        abort,
      );
      if (cached &&
          hops == 0 &&
          (response.statusCode == 403 || response.statusCode == 400)) {
        // The signed URL expired early: start again from the asset URL.
        await _discard(response);
        _target = null;
        return await _readOnce(offset, length, hops: hops + 1);
      }
      if (response.isRedirect ||
          const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        final location = response.headers['location'];
        await _discard(response);
        if (location == null) {
          throw const RangeReadException('redirect without location');
        }
        _target = url.resolve(location);
        _targetUntil = now.add(redirectTtl);
        return await _readOnce(offset, length, hops: hops + 1);
      }
      final status = response.statusCode;
      if (status == 206) {
        final expected = _checkRange(response, offset, length);
        final bytes = await _body(response, length, abort);
        if (expected != null && bytes.length != expected) {
          // Cut on the way: what arrived is not the range the answer named.
          throw RangeReadException(
            'got ${bytes.length} bytes of a $expected-byte range',
          );
        }
        if (expected == null && bytes.length < length) {
          // No Content-Range to say whether the file ends there.
          throw RangeReadException(
            'got ${bytes.length} of $length bytes, no Content-Range',
          );
        }
        return bytes;
      }
      // Every other answer is dropped unread: release its connection.
      await _discard(response);
      if (status == 200) {
        // A server that ignores Range sends the whole file: refuse rather
        // than read gigabytes.
        throw const RangeReadException(
          'range requests not supported',
          transient: false,
          status: 200,
        );
      }
      if (status == 416) return Uint8List(0); // past the end
      throw RangeReadException(
        'HTTP $status',
        transient: status >= 500 || status == 429,
        status: status,
      );
    } finally {
      _aborts.remove(abort);
    }
  }

  /// Refuses an answer for another range, or one from a file of another
  /// size than the first answer's, and returns the bytes its range holds.
  /// Its bytes would be cached under the tile asked for, so the range must
  /// start at [offset] and end within the [length] asked; it may end early
  /// only at the end of the file (else it was cut short, for now). Null
  /// when the server sends no Content-Range.
  int? _checkRange(http.StreamedResponse response, int offset, int length) {
    final header = response.headers['content-range'];
    final range = parseContentRange(header);
    if (range == null) return null;
    final known = _size;
    final total = range.total;
    if (known != null && total != null && total != known) {
      unawaited(_discard(response));
      throw ArchiveChangedException('size $total, was $known');
    }
    final last = offset + length - 1;
    if (range.start != offset || range.end < range.start || range.end > last) {
      unawaited(_discard(response));
      throw RangeReadException(
        'got $header for $offset-$last',
        transient: false,
      );
    }
    // A range may end early only at the end of the file. With the size
    // unknown ("/*") that cannot be told from a cut, which is refused for
    // now: readers take a short read as the end of the file, for good.
    final size = total ?? known;
    if (range.end < last && (size == null || range.end != size - 1)) {
      unawaited(_discard(response));
      throw RangeReadException('got $header for $offset-$last: cut short');
    }
    _size ??= total;
    return range.end - range.start + 1;
  }

  Future<http.StreamedResponse> _send(
    Uri target,
    int offset,
    int length,
    Completer<void> abort,
  ) async {
    final request =
        http.AbortableRequest('GET', target, abortTrigger: abort.future)
          ..followRedirects = false
          ..headers['Range'] = 'bytes=$offset-${offset + length - 1}';
    try {
      return await _client.send(request).timeout(timeout);
    } on TimeoutException {
      _abort(abort);
      throw const RangeReadException('timeout');
    } on Exception catch (e) {
      throw RangeReadException('$e');
    }
  }

  /// The body, read only up to [length] bytes: a longer answer is cut off
  /// as soon as it passes that, rather than held in memory whole.
  Future<Uint8List> _body(
    http.StreamedResponse response,
    int length,
    Completer<void> abort,
  ) async {
    final bytes = BytesBuilder(copy: false);
    try {
      await for (final chunk in response.stream.timeout(timeout)) {
        if (bytes.length + chunk.length > length) {
          // Not retried: the server would answer the same way again.
          throw RangeReadException(
            'more than the $length bytes asked',
            transient: false,
          );
        }
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    } on RangeReadException {
      rethrow;
    } on TimeoutException {
      _abort(abort);
      throw const RangeReadException('timeout');
    } on Exception catch (e) {
      throw RangeReadException('$e');
    }
  }

  /// Ends a request that is still running: before its answer the client
  /// drops the connection, while streaming it stops reading the body.
  static void _abort(Completer<void> abort) {
    if (!abort.isCompleted) abort.complete();
  }

  /// Drops an unread body, so dart:io can reuse or close the connection.
  static Future<void> _discard(http.StreamedResponse response) async {
    try {
      await response.stream.listen(null).cancel();
    } on Object {
      // Already closed.
    }
  }

  Future<void> _acquire() async {
    if (_running < maxConcurrent) {
      _running++;
      return;
    }
    final turn = Completer<void>();
    _waiting.add(turn);
    await turn.future;
  }

  void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeFirst().complete(); // the slot passes on
    } else {
      _running--;
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    // Requests in flight end now rather than retrying on a closed client;
    // reads still waiting for a slot fail once they get one.
    for (final abort in [..._aborts]) {
      _abort(abort);
    }
    if (_ownsClient) _client.close();
  }
}
