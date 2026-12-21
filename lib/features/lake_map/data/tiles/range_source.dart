import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Why a byte range could not be read.
class RangeReadException implements Exception {
  const RangeReadException(this.detail, {this.transient = true});

  final String detail;

  /// Worth retrying later (network, timeout, server error), as against a
  /// missing or changed file.
  final bool transient;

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

  @override
  Future<Uint8List> read(int offset, int length) {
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
      // The answer must be the range asked for: bytes from another offset
      // would be cached as the tile.
      final start = _rangeStart(response.headers['content-range']);
      if (start != offset) {
        await _discard(response);
        throw RangeReadException(
          'asked for bytes from $offset, got from $start',
          transient: false,
        );
      }
      return _body(response, length);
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

  /// The first byte a `Content-Range: bytes <start>-<end>/<total>` answer
  /// holds, or null when the header is missing or malformed.
  static int? _rangeStart(String? header) {
    final match = RegExp(
      r'^bytes (\d+)-\d+/(\d+|\*)$',
    ).firstMatch(header?.trim() ?? '');
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  /// The body, refused as soon as it runs past [length] bytes: never held
  /// in memory whole when a server sends more than was asked.
  Future<Uint8List> _body(http.StreamedResponse response, int length) async {
    final body = BytesBuilder(copy: false);
    try {
      await for (final chunk in response.stream.timeout(timeout)) {
        body.add(chunk);
        if (body.length > length) {
          throw RangeReadException(
            'got more than the $length bytes asked',
            transient: false,
          );
        }
      }
      return body.takeBytes();
    } on RangeReadException {
      rethrow;
    } on TimeoutException {
      throw const RangeReadException('timeout');
    } on Exception catch (e) {
      throw RangeReadException('$e');
    }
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
