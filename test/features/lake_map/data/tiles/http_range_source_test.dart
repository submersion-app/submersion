import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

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

  /// Cuts each body to this many bytes, keeping the Content-Range of the
  /// full answer: a connection closed early.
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
      final start = int.parse(m[1]!);
      final end = (int.parse(m[2]!) + 1).clamp(0, _file.length);
      final cut = truncateTo;
      return http.Response.bytes(
        _file.sublist(start, cut == null ? end : start + cut),
        206,
        headers: {'content-range': 'bytes $start-${end - 1}/${_file.length}'},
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

  test('fewer bytes at the end of the file are the whole answer', () async {
    final bytes = await _source(_Server()).read(995, 10);
    expect(bytes, _file.sublist(995));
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

  group('FileRangeSource', () {
    late Directory temp;
    late File file;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('file_range_');
      file = File(p.join(temp.path, 'a.pmtiles'));
      await file.writeAsBytes(_file);
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('reads asked for before close finish, later ones never reopen the '
        'file', () async {
      final source = FileRangeSource(file);
      final before = source.read(10, 5);
      final closing = source.close();
      expect(await before, _file.sublist(10, 15));
      await closing;
      // Reopening here would leak a handle nobody closes (on Windows the
      // offline copy then cannot be deleted).
      await expectLater(
        source.read(0, 4),
        throwsA(
          isA<RangeReadException>().having(
            (e) => e.transient,
            'transient',
            true,
          ),
        ),
      );
      // Nothing holds the file: it can be removed.
      await file.delete();
      expect(await file.exists(), isFalse);
    });
  });
}
