import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/services/cloud_storage/request_attempts.dart';
import 'package:submersion/core/services/cloud_storage/s3/s3_api_client.dart';
import 'package:submersion/core/services/cloud_storage/s3/s3_config.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_client.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_config.dart';
import 'package:submersion/core/services/cloud_storage/webdav/webdav_errors.dart';
import 'package:submersion/core/services/logger_service.dart';

/// One base part of a library sync (issue #6290).
const _partBytes = 8 * 1024 * 1024;

/// A transport whose connection attempts take time, as a socket's do.
class _SlowSocket extends http.BaseClient {
  _SlowSocket.neverConnects() : _connects = false, _serve = _readAll;

  /// Reads a piece of the body a second, then drops the connection.
  _SlowSocket.dropsUploads() : _connects = true, _serve = _readThenDrop;

  /// Reads the whole body, then stays silent.
  _SlowSocket.goesQuiet() : _connects = true, _serve = _readAll;

  /// Reads the start of the body, then nothing more.
  _SlowSocket.stopsReading() : _connects = true, _serve = _readSome;

  final bool _connects;
  final Future<void> Function(Stream<List<int>> body) _serve;
  int sends = 0;

  static Future<void> _readAll(Stream<List<int>> body) => body.drain<void>();

  static Future<void> _readThenDrop(Stream<List<int>> body) async {
    await for (final _ in body.take(100)) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    throw const SocketException('Broken pipe');
  }

  static Future<void> _readSome(Stream<List<int>> body) async {
    await for (final _ in body.take(5)) {}
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    sends++;
    // Like IOClient: finalized before the connect, listened to after it.
    final body = request.finalize();
    if (!_connects) {
      await Future<void>.delayed(const Duration(seconds: 15));
      throw const SocketException('HTTP connection timed out after 0:00:15');
    }
    await _serve(body);
    return Completer<http.StreamedResponse>().future;
  }
}

/// Runs [op] on a fake clock to its end; its error and how long it took.
({Object? error, Duration took}) _run(Future<Object?> Function() op) =>
    fakeAsync((async) {
      Object? error;
      Duration? took;
      final watch = clock.stopwatch()..start();
      op().then<void>(
        (_) => took = watch.elapsed,
        onError: (Object e) {
          error = e;
          took = watch.elapsed;
        },
      );
      async.elapse(const Duration(hours: 12));
      expect(took, isNotNull, reason: 'the request never ended');
      return (error: error, took: took!);
    });

WebDavClient _webDav(http.Client socket) => WebDavClient(
  WebDavConfig(
    serverUrl: 'https://dav.test/dav',
    username: 'alice',
    password: 'hunter2',
  ),
  httpClient: socket,
);

S3ApiClient _s3(http.Client socket) => S3ApiClient(
  S3Config(
    endpoint: 'https://s3.test',
    bucket: 'dive-sync',
    accessKeyId: 'ak',
    secretAccessKey: 'hunter2',
  ),
  httpClient: socket,
  hashRunner: <R>(FutureOr<R> Function() job) async => job(),
);

void main() {
  late List<LogEntry> logged;

  setUp(() {
    logged = [];
    final subscription = LoggerService.logStream.listen(logged.add);
    addTearDown(subscription.cancel);
  });

  RequestAttempts attempts({int max = 6}) => RequestAttempts(
    log: const LoggerService('test'),
    request: 'PUT /dav/part',
    maxAttempts: max,
  );

  group('RequestAttempts', () {
    test('quick failures get every attempt', () {
      final a = attempts(max: 3);
      const error = SocketException('Failed host lookup');
      a.begin();
      expect(a.failed(error), isTrue);
      a.begin();
      expect(a.failed(error), isTrue);
      a.begin();
      expect(a.failed(error), isFalse);
    });

    test('one failure, however long it hung, still gets a second try', () {
      fakeAsync((async) {
        final a = attempts()..begin();
        async.elapse(const Duration(hours: 1));
        expect(a.failed(TimeoutException('quiet')), isTrue);
        a.begin();
        async.elapse(const Duration(seconds: 30));
        expect(a.failed(TimeoutException('quiet')), isFalse);
      });
    });

    test('an abandoned upload says nothing about the attempts after it', () {
      fakeAsync((async) {
        final a = attempts();
        final abandoned = a.begin();
        async.elapse(const Duration(seconds: 30));
        expect(a.failed(TimeoutException('quiet')), isTrue);
        a.begin();
        abandoned.progressed();
        abandoned.answered();
        async.elapse(const Duration(seconds: 30));
        expect(a.failed(TimeoutException('quiet')), isFalse);
      });
    });

    test('only the time since an upload last moved is silence', () {
      fakeAsync((async) {
        final a = attempts();
        for (var i = 1; i < 6; i++) {
          final upload = a.begin();
          async.elapse(const Duration(minutes: 5));
          upload.progressed();
          async.elapse(const Duration(seconds: 1));
          expect(a.failed(const SocketException('Broken pipe')), isTrue);
        }
      });
    });

    test('taking the body again does not make up for a missing reply', () {
      fakeAsync((async) {
        final a = attempts();
        a.begin().progressed();
        async.elapse(const Duration(minutes: 10));
        expect(a.failed(TimeoutException('quiet')), isTrue);
        a.begin().progressed();
        async.elapse(const Duration(minutes: 10));
        expect(a.failed(TimeoutException('quiet')), isFalse);
      });
    });

    test('a clock set back during an attempt does not extend the limit', () {
      var now = DateTime.utc(2026, 12, 30, 12);
      withClock(Clock(() => now), () {
        final a = attempts()..begin();
        now = now.subtract(const Duration(hours: 1));
        expect(a.failed(TimeoutException('quiet')), isTrue);
        a.begin();
        now = now.add(const Duration(seconds: 30));
        expect(a.failed(TimeoutException('quiet')), isTrue);
        a.begin();
        now = now.add(const Duration(seconds: 30));
        expect(a.failed(TimeoutException('quiet')), isFalse);
      });
    });

    test('a reply shows the server is there and restarts the count', () {
      fakeAsync((async) {
        final a = attempts()..begin();
        async.elapse(const Duration(seconds: 30));
        expect(a.failed(TimeoutException('quiet')), isTrue);
        a.begin();
        expect(a.refused(503), isTrue);
        a.begin();
        async.elapse(const Duration(seconds: 30));
        expect(a.failed(TimeoutException('quiet')), isTrue);
      });
    });

    test('each failure is logged with its error, duration and place', () {
      fakeAsync((async) {
        final a = attempts(max: 3)..begin();
        async.elapse(const Duration(milliseconds: 1500));
        a.failed(const SocketException('Connection reset by peer'));
        a.begin();
        a.refused(503);
        async.flushMicrotasks();
      });
      expect(logged.map((e) => e.level).toSet(), {LogLevel.warning});
      expect(logged, hasLength(2));
      expect(
        logged.first.message,
        allOf(
          contains('PUT /dav/part'),
          contains('attempt 1 of 3'),
          contains('1.5 s'),
          contains('Connection reset by peer'),
        ),
      );
      expect(
        logged.last.message,
        allOf(contains('attempt 2 of 3'), contains('HTTP 503')),
      );
    });
  });

  // Both clients that carry a retry loop of their own.
  final clients =
      <
        String,
        ({
          Future<Object?> Function(http.Client socket) read,
          Future<Object?> Function(http.Client socket) upload,
          Future<Object?> Function(http.Client socket) uploadSmall,
          Matcher unreachable,
        })
      >{
        'WebDAV': (
          read: (socket) => _webDav(socket).stat('x'),
          upload: (socket) async {
            await _webDav(socket).putBytes('part', Uint8List(_partBytes));
            return null;
          },
          uploadSmall: (socket) async {
            await _webDav(socket).putBytes('part', Uint8List(1024));
            return null;
          },
          unreachable: isA<WebDavException>().having(
            (e) => e.code,
            'code',
            WebDavErrorCode.unreachable,
          ),
        ),
        'S3': (
          read: (socket) => _s3(socket).getObject('x'),
          upload: (socket) async {
            await _s3(socket).putObject('part', Uint8List(_partBytes));
            return null;
          },
          uploadSmall: (socket) async {
            await _s3(socket).putObject('part', Uint8List(1024));
            return null;
          },
          unreachable: isA<CloudStorageException>().having(
            (e) => e.message,
            'message',
            contains('Could not reach'),
          ),
        ),
      };

  for (final MapEntry(key: name, value: client) in clients.entries) {
    group(name, () {
      test('a server that never connects is given up on in under a minute', () {
        for (final op in [client.read, client.upload]) {
          final socket = _SlowSocket.neverConnects();
          final result = _run(() => op(socket));
          expect(result.error, client.unreachable);
          expect(result.took, lessThan(const Duration(minutes: 1)));
          expect(socket.sends, 3);
        }
      });

      test('a server that connects and stays silent gets two reads', () {
        final socket = _SlowSocket.goesQuiet();
        final result = _run(() => client.read(socket));
        expect(result.error, client.unreachable);
        expect(socket.sends, 2);
        expect(result.took, lessThan(const Duration(seconds: 65)));
      });

      test('a server that never answers an upload gets two of them', () {
        for (final socket in [
          _SlowSocket.goesQuiet(),
          _SlowSocket.stopsReading(),
        ]) {
          final result = _run(() => client.upload(socket));
          expect(result.error, client.unreachable);
          expect(socket.sends, 2);
          expect(result.took, lessThan(const Duration(minutes: 21)));
        }
      });

      test('a small body waits no longer than a read', () {
        final socket = _SlowSocket.goesQuiet();
        final result = _run(() => client.uploadSmall(socket));
        expect(result.error, client.unreachable);
        expect(socket.sends, 2);
        expect(result.took, lessThan(const Duration(seconds: 65)));
      });

      test('an upload cut off while it was moving keeps every attempt', () {
        final socket = _SlowSocket.dropsUploads();
        final result = _run(() => client.upload(socket));
        expect(result.error, client.unreachable);
        expect(socket.sends, 6);
      });

      test('every failed attempt is logged, without the credentials', () async {
        _run(() => client.upload(_SlowSocket.neverConnects()));
        await pumpEventQueue();
        final lines = logged.map((e) => e.message).toList();
        expect(lines, hasLength(3));
        for (final (i, line) in lines.indexed) {
          expect(
            line,
            allOf(
              contains('PUT'),
              contains('part'),
              contains('$_partBytes bytes'),
              contains('attempt ${i + 1} of 6'),
              contains('HTTP connection timed out'),
              isNot(contains('hunter2')),
            ),
          );
        }
      });
    });
  }

  test('an upload body is taken in pieces, whole and in order', () async {
    final body = Uint8List.fromList(List.generate(200000, (i) => i % 251));
    var pieces = 0;
    final upload = ObservedUpload(
      'PUT',
      Uri.parse('https://dav.test/part'),
      body: body,
      onProgress: () => pieces++,
    );
    expect(upload.contentLength, body.length);
    expect(await upload.finalize().toBytes(), body);
    expect(pieces, 4);
  });

  test('a streamed WebDAV upload is held to the same limit', () {
    final socket = _SlowSocket.goesQuiet();
    final result = _run(() async {
      await _webDav(socket).putFile('part', _MemoryFile(Uint8List(_partBytes)));
      return null;
    });
    expect(result.error, isA<WebDavException>());
    expect(socket.sends, 2);
  });

  test('finishing an S3 multipart upload has minutes, not ten of them', () {
    // The server may join the parts before it answers.
    http.Client answersAfter(Duration wait) => _Client((_) async {
      await Future<void>.delayed(wait);
      return http.StreamedResponse(const Stream.empty(), 200);
    });
    ({Object? error, Duration took}) finish(http.Client socket) =>
        _run(() async {
          await _s3(socket).completeMultipartUpload(
            'x',
            uploadId: 'u',
            parts: const [S3PartInfo(partNumber: 1, etag: 'e')],
          );
          return null;
        });
    expect(finish(answersAfter(const Duration(seconds: 90))).error, isNull);
    final silent = finish(_SlowSocket.goesQuiet());
    expect(silent.error, isA<CloudStorageException>());
    expect(silent.took, lessThan(const Duration(minutes: 5)));
  });

  test('a long S3 download that stalls keeps every attempt', () {
    // Headers and part of the body arrive; the body then goes quiet.
    var sends = 0;
    final socket = _Client((request) async {
      sends++;
      // Its own cancel future: the shared default one belongs to the root
      // zone, which the fake clock never runs.
      final body = StreamController<List<int>>(onCancel: () async {});
      for (var second = 0; second < 120; second += 10) {
        Timer(Duration(seconds: second), () => body.add(const [1]));
      }
      return http.StreamedResponse(body.stream, 200);
    });
    _run(() => _s3(socket).getObject('x'));
    expect(sends, 6);
  });
}

class _Client extends http.BaseClient {
  _Client(this._answer);

  final Future<http.StreamedResponse> Function(http.BaseRequest) _answer;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _answer(request);
}

/// A file the fake clock can read: real file IO never completes under it.
class _MemoryFile extends Fake implements File {
  _MemoryFile(this._bytes);

  final Uint8List _bytes;

  @override
  Future<int> length() async => _bytes.length;

  @override
  Stream<List<int>> openRead([int? start, int? end]) => Stream.value(_bytes);
}
