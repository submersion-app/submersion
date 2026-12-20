import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Why a byte range could not be read.
class RangeReadException implements Exception {
  const RangeReadException(this.detail, {this.transient = true, this.status});

  final String detail;

  /// Worth retrying later (network, timeout, server error), as against a
  /// missing or changed file.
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

/// Random access to the bytes of one file, local or remote.
abstract interface class RangeSource {
  /// [length] bytes from [offset]; fewer only at the end of the file.
  Future<Uint8List> read(int offset, int length);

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
    // A read asked for after close() must not open the file again: nobody
    // would close it, and on Windows an open file cannot be deleted. Reads
    // asked for before it still run, since close() waits for them.
    // Transient, so the caller reads again through a new reader.
    if (_closed) {
      return Future.error(const RangeReadException('offline copy closed'));
    }
    // RandomAccessFile allows one operation at a time: serialize.
    final result = _queue.then((_) async {
      final raf = _raf ??= await file.open();
      await raf.setPosition(offset);
      return raf.read(length);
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
/// retried [retries] times with a growing pause.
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

  @override
  Future<Uint8List> read(int offset, int length) async {
    if (length <= 0) return Uint8List(0);
    await _acquire();
    try {
      for (var attempt = 0; ; attempt++) {
        try {
          return await _readOnce(offset, length);
        } on RangeReadException catch (e) {
          if (!e.transient || attempt >= retries) rethrow;
          await Future<void>.delayed(_retryPause * (attempt * 2 + 1));
        }
      }
    } finally {
      _release();
    }
  }

  /// One attempt: at most the asset URL, its redirect and one fresh
  /// redirect when a kept target is refused ([hops] bounds the chain).
  Future<Uint8List> _readOnce(int offset, int length, {int hops = 0}) async {
    if (hops > 3) throw const RangeReadException('too many redirects');
    final now = _clock();
    final cached = _target != null && _targetUntil!.isAfter(now);
    final response = await _send(cached ? _target! : url, offset, length);
    if (cached &&
        hops == 0 &&
        (response.statusCode == 403 || response.statusCode == 400)) {
      // The signed URL expired early: start again from the asset URL.
      await _discard(response);
      _target = null;
      return _readOnce(offset, length, hops: hops + 1);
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
      return _readOnce(offset, length, hops: hops + 1);
    }
    final status = response.statusCode;
    if (status == 206) {
      final contentRange = response.headers['content-range'];
      final bytes = await _body(response);
      if (bytes.length > length) {
        throw RangeReadException('got ${bytes.length} bytes, asked $length');
      }
      // Fewer bytes only at the end of the file. A body cut short mid-file
      // (a connection closed cleanly early) would otherwise pass for a
      // whole tile and be cached on disk for good.
      final total = _totalOf(contentRange);
      if (bytes.length < length &&
          total != null &&
          offset + bytes.length < total) {
        throw RangeReadException(
          'got ${bytes.length} of $length bytes before the end of the file',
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
  }

  Future<http.StreamedResponse> _send(
    Uri target,
    int offset,
    int length,
  ) async {
    final request = http.Request('GET', target)
      ..followRedirects = false
      ..headers['Range'] = 'bytes=$offset-${offset + length - 1}';
    try {
      return await _client.send(request).timeout(timeout);
    } on TimeoutException {
      throw const RangeReadException('timeout');
    } on Exception catch (e) {
      throw RangeReadException('$e');
    }
  }

  Future<Uint8List> _body(http.StreamedResponse response) async {
    try {
      return await response.stream.toBytes().timeout(timeout);
    } on TimeoutException {
      throw const RangeReadException('timeout');
    } on Exception catch (e) {
      throw RangeReadException('$e');
    }
  }

  /// The file size a `Content-Range: bytes a-b/total` header gives, or null
  /// when it gives none (absent, or `*`).
  static int? _totalOf(String? contentRange) {
    if (contentRange == null) return null;
    final slash = contentRange.lastIndexOf('/');
    if (slash < 0) return null;
    return int.tryParse(contentRange.substring(slash + 1).trim());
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
    if (_ownsClient) _client.close();
  }
}
