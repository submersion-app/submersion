import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Why a byte range could not be read.
class RangeReadException implements Exception {
  const RangeReadException(this.detail, {this.transient = true});

  final String detail;

  /// Worth retrying later (network, timeout, server error, a source closed
  /// under the read), as against a missing or changed file.
  final bool transient;

  @override
  String toString() => 'RangeReadException($detail)';
}

/// Random access to the bytes of one file, local or remote.
abstract interface class RangeSource {
  /// [length] bytes from [offset]; fewer only at the end of the file.
  Future<Uint8List> read(int offset, int length);

  /// Releases the source. A read still running or queued fails with a
  /// transient [RangeReadException]; the caller reads again from a new one.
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
    // RandomAccessFile allows one operation at a time: serialize.
    final result = _queue.then((_) async {
      // A read queued after close must not open the file again: nothing
      // would close that handle, and on Windows it keeps the file locked.
      if (_closed) throw const RangeReadException('source closed');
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
        final bytes = await _body(response, abort);
        if (bytes.length > length) {
          throw RangeReadException('got ${bytes.length} bytes, asked $length');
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
        );
      }
      if (status == 416) return Uint8List(0); // past the end
      throw RangeReadException(
        'HTTP $status',
        transient: status >= 500 || status == 429,
      );
    } finally {
      _aborts.remove(abort);
    }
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

  Future<Uint8List> _body(
    http.StreamedResponse response,
    Completer<void> abort,
  ) async {
    try {
      return await response.stream.toBytes().timeout(timeout);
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
