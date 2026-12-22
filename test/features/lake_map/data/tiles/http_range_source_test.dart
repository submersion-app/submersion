import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/features/lake_map/data/tiles/range_source.dart';

final _asset = Uri.parse(
  'https://github.com/o/r/releases/download/v0/a.pmtiles',
);
final _signed = Uri.parse('https://objects.example.net/a.pmtiles?sig=1');
final _file = Uint8List.fromList(List.generate(1000, (i) => i % 251));

/// A GitHub-like server: the asset URL redirects to a signed URL, which
/// serves byte ranges until [expired] is set.
class _Server {
  int assetHits = 0;
  int signedHits = 0;
  int failuresLeft = 0;
  bool expired = false;
  bool ignoreRange = false;

  /// Cuts each body to this many bytes, with the Content-Range of the full
  /// answer: a connection closed early.
  int? truncateTo;
  int running = 0;
  int maxRunning = 0;
  Completer<void>? gate;

  Future<http.Response> handle(http.Request req) async {
    expect(req.followRedirects, isFalse);
    if (req.url == _asset) {
      assetHits++;
      return http.Response('', 302, headers: {'location': _signed.toString()});
    }
    signedHits++;
    running++;
    maxRunning = running > maxRunning ? running : maxRunning;
    try {
      if (gate != null) await gate!.future;
      if (failuresLeft > 0) {
        failuresLeft--;
        return http.Response('', 503);
      }
      if (expired) return http.Response('', 403);
      if (ignoreRange) return http.Response.bytes(_file, 200);
      final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(req.headers['Range']!)!;
      final start = int.parse(m[1]!), end = int.parse(m[2]!) + 1;
      final cut = truncateTo;
      if (cut != null) {
        final last = end.clamp(0, _file.length) - 1;
        return http.Response.bytes(
          _file.sublist(start, start + cut),
          206,
          headers: {'content-range': 'bytes $start-$last/${_file.length}'},
        );
      }
      return http.Response.bytes(
        _file.sublist(start, end.clamp(0, _file.length)),
        206,
      );
    } finally {
      running--;
    }
  }
}

HttpRangeSource _source(_Server s, {DateTime Function()? clock}) =>
    HttpRangeSource(
      _asset,
      client: MockClient(s.handle),
      clock: clock,
      retryPause: Duration.zero,
    );

void main() {
  test('follows the redirect and reads the range', () async {
    final s = _Server();
    final bytes = await _source(s).read(100, 10);
    expect(bytes, _file.sublist(100, 110));
    expect(s.assetHits, 1);
  });

  test('keeps the redirect target for later reads', () async {
    final s = _Server();
    final source = _source(s);
    await source.read(0, 10);
    await source.read(10, 10);
    await source.read(20, 10);
    expect(s.assetHits, 1);
    expect(s.signedHits, 3);
  });

  test('asks the asset URL again once the target is old', () async {
    final s = _Server();
    var now = DateTime(2026, 12, 13, 20);
    final source = _source(s, clock: () => now);
    await source.read(0, 10);
    now = now.add(const Duration(minutes: 5));
    await source.read(0, 10);
    expect(s.assetHits, 2);
  });

  test('a refused signed URL is resolved again', () async {
    final s = _Server();
    final source = _source(s);
    await source.read(0, 10);
    s.expired = true;
    // The new target is refused as well here; what counts is that the
    // asset URL was asked again before giving up.
    await expectLater(source.read(0, 10), throwsA(isA<RangeReadException>()));
    expect(s.assetHits, greaterThan(1));
  });

  test('server errors are retried', () async {
    final s = _Server()..failuresLeft = 2;
    expect(await _source(s).read(0, 4), _file.sublist(0, 4));
  });

  test('gives up after the retries, as a transient failure', () async {
    final s = _Server()..failuresLeft = 10;
    await expectLater(
      _source(s).read(0, 4),
      throwsA(
        isA<RangeReadException>().having(
          (e) => e.transient,
          'transient',
          isTrue,
        ),
      ),
    );
  });

  test('a refusal carries its status, so callers can tell it from a file '
      'that is gone', () async {
    final s = _Server();
    final source = _source(s);
    await source.read(0, 10);
    s.expired = true;
    await expectLater(
      source.read(0, 10),
      throwsA(
        isA<RangeReadException>()
            .having((e) => e.status, 'status', 403)
            .having((e) => e.unreadable, 'unreadable', isFalse),
      ),
    );
    s
      ..expired = false
      ..ignoreRange = true;
    await expectLater(
      _source(s).read(0, 10),
      throwsA(
        isA<RangeReadException>().having(
          (e) => e.unreadable,
          'unreadable',
          isTrue,
        ),
      ),
    );
  });

  test('a body cut short before the end of the file is a transient '
      'failure, not a whole tile', () async {
    final s = _Server()..truncateTo = 3;
    await expectLater(
      HttpRangeSource(
        _asset,
        client: MockClient(s.handle),
        retries: 0,
      ).read(100, 10),
      throwsA(
        isA<RangeReadException>().having(
          (e) => e.transient,
          'transient',
          isTrue,
        ),
      ),
    );
  });

  test('a server that ignores Range is refused, not read whole', () async {
    final s = _Server()..ignoreRange = true;
    await expectLater(
      _source(s).read(0, 4),
      throwsA(
        isA<RangeReadException>().having(
          (e) => e.transient,
          'transient',
          isFalse,
        ),
      ),
    );
  });

  test('a timed-out request is aborted before the retry', () async {
    final aborted = <int>[];
    var attempts = 0;
    final source = HttpRangeSource(
      _signed,
      client: MockClient.streaming((req, _) {
        final attempt = attempts++;
        final answer = Completer<http.StreamedResponse>();
        unawaited(
          (req as http.Abortable).abortTrigger!.whenComplete(() {
            aborted.add(attempt);
            answer.completeError(http.RequestAbortedException(req.url));
          }),
        );
        return answer.future; // the server never answers
      }),
      timeout: const Duration(milliseconds: 20),
      retries: 1,
      retryPause: Duration.zero,
    );
    await expectLater(source.read(0, 4), throwsA(isA<RangeReadException>()));
    await Future<void>.delayed(Duration.zero);
    expect(aborted, [0, 1]);
  });

  test('a closed source fails at once instead of retrying', () async {
    final s = _Server()..failuresLeft = 10;
    final source = _source(s);
    await source.close();
    await expectLater(source.read(0, 4), throwsA(isA<RangeReadException>()));
    expect(s.assetHits + s.signedHits, 0);
  });

  test('at most six requests run at once', () async {
    final s = _Server();
    final source = _source(s);
    await source.read(0, 1); // resolve the redirect first
    s.gate = Completer<void>();
    final reads = [for (var i = 0; i < 20; i++) source.read(i, 1)];
    await Future<void>.delayed(const Duration(milliseconds: 20));
    s.gate!.complete();
    await Future.wait(reads);
    expect(s.maxRunning, 6);
  });

  group('Content-Range', () {
    /// Serves [data()] at the signed URL with Content-Range headers.
    HttpRangeSource ranged(Uint8List Function() data, {String? range}) =>
        HttpRangeSource(
          _signed,
          retryPause: Duration.zero,
          client: MockClient((req) async {
            final bytes = data();
            final m = RegExp(
              r'bytes=(\d+)-(\d+)',
            ).firstMatch(req.headers['Range']!)!;
            final start = int.parse(m[1]!);
            final end = (int.parse(m[2]!) + 1).clamp(0, bytes.length);
            return http.Response.bytes(
              bytes.sublist(start, end),
              206,
              headers: {
                'content-range':
                    range ?? 'bytes $start-${end - 1}/${bytes.length}',
              },
            );
          }),
        );

    test('a file replaced under the source fails as changed', () async {
      var data = _file;
      var hits = 0;
      final source = ranged(() {
        hits++;
        return data;
      });
      expect(await source.read(0, 10), _file.sublist(0, 10));
      data = Uint8List.fromList([..._file, 0]);
      await expectLater(
        source.read(10, 10),
        throwsA(
          isA<ArchiveChangedException>().having(
            (e) => e.transient,
            'transient',
            isFalse,
          ),
        ),
      );
      expect(hits, 2); // not retried
      await source.close();
    });

    test('an answer for another range is refused', () async {
      final source = ranged(() => _file, range: 'bytes 0-9/1000');
      await expectLater(
        source.read(100, 10),
        throwsA(
          isA<RangeReadException>().having(
            (e) => e.transient,
            'transient',
            isFalse,
          ),
        ),
      );
      await source.close();
    });

    test('an answer longer than asked is cut off, not buffered', () async {
      var chunks = 0;
      Stream<List<int>> endless() async* {
        while (true) {
          chunks++;
          yield Uint8List(64);
          await Future<void>.delayed(Duration.zero);
        }
      }

      final source = HttpRangeSource(
        _signed,
        timeout: const Duration(seconds: 2),
        retryPause: Duration.zero,
        client: MockClient.streaming(
          (req, _) async => http.StreamedResponse(endless(), 206),
        ),
      );
      await expectLater(
        source.read(0, 100),
        throwsA(
          isA<RangeReadException>().having(
            (e) => e.detail,
            'detail',
            contains('more than'),
          ),
        ),
      );
      expect(chunks, lessThan(10));
      await source.close();
    });

    /// Answers every read with [body] and the Content-Range [range].
    HttpRangeSource answering(List<int> body, String range) => HttpRangeSource(
      _signed,
      retryPause: Duration.zero,
      retries: 0,
      client: MockClient(
        (req) async =>
            http.Response.bytes(body, 206, headers: {'content-range': range}),
      ),
    );

    Matcher refused({required bool transient}) => throwsA(
      isA<RangeReadException>().having(
        (e) => e.transient,
        'transient',
        transient,
      ),
    );

    test('an answer for a range past the one asked is refused', () async {
      // The bytes would be cached under the tile that was asked for.
      final source = answering(List.filled(10, 1), 'bytes 0-19/1000');
      await expectLater(source.read(0, 10), refused(transient: false));
      await source.close();
    });

    test('a range that stops short inside the file is cut, for now', () async {
      final source = answering(List.filled(5, 1), 'bytes 0-4/1000');
      await expectLater(source.read(0, 10), refused(transient: true));
      await source.close();
    });

    test('a body that does not match its range is refused', () async {
      final source = answering(List.filled(5, 1), 'bytes 0-9/1000');
      await expectLater(source.read(0, 10), refused(transient: true));
      await source.close();
    });

    test('a short range of a file of unknown size is refused', () async {
      // With "/*" the end of the file cannot be told from a cut, and a
      // short read must mean the end of the file: the archive reader takes
      // it as an archive shorter than it says, for good.
      final source = answering(List.filled(5, 1), 'bytes 0-4/*');
      await expectLater(source.read(0, 10), refused(transient: true));
      await source.close();
    });

    test('a short answer without a Content-Range is refused', () async {
      final source = HttpRangeSource(
        _signed,
        retryPause: Duration.zero,
        retries: 0,
        client: MockClient(
          (req) async => http.Response.bytes(List.filled(5, 1), 206),
        ),
      );
      await expectLater(source.read(0, 10), refused(transient: true));
      await source.close();
    });

    test('a short range at the end of the file is taken', () async {
      final source = ranged(() => _file);
      final at = _file.length - 5;
      expect(await source.read(at, 10), _file.sublist(at));
      await source.close();
    });

    test('parses what a storage host sends', () {
      expect(parseContentRange('bytes 10-19/1000'), (
        start: 10,
        end: 19,
        total: 1000,
      ));
      expect(parseContentRange('bytes 10-19/*'), (
        start: 10,
        end: 19,
        total: null,
      ));
      expect(parseContentRange('bytes */1000'), isNull);
      expect(parseContentRange(null), isNull);
      expect(parseContentRange('items 1-2/3'), isNull);
    });
  });
}
