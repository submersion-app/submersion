import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/services/sync/changeset_log/base_parse_client.dart';

File _writeBase(Directory dir, Map<String, dynamic> doc) {
  final f = File(p.join(dir.path, 'base.json'));
  f.writeAsStringSync(jsonEncode(doc));
  return f;
}

/// Test worker that throws before sending the 'ready' handshake (reaches the
/// main isolate as an `onError` message).
void _workerThrowsBeforeReady(List<Object> args) {
  throw StateError('boom before ready');
}

/// Test worker that exits without ever sending the 'ready' handshake.
void _workerSilentNoHandshake(List<Object> args) {
  // Intentionally no handshake: exercises the spawn timeout backstop.
}

/// Test worker that completes the handshake, then never answers a command --
/// exercises the per-message timeout backstop in _nextMessage (a worker that
/// dies/hangs after the handshake without an onError).
void _workerReadyThenSilent(List<Object> args) {
  final toMain = args[0] as SendPort;
  final cmdPort = ReceivePort();
  toMain.send(<String, Object>{'type': 'ready', 'port': cmdPort.sendPort});
  cmdPort.listen((_) {}); // stay alive, but never reply
}

/// Test worker that answers 'deletions' only after a long scan, but sends a
/// progress heartbeat every 100 ms while it works, the shape of a real worker
/// grinding through a multi-hundred-MB base.
void _workerSlowWithHeartbeats(List<Object> args) {
  final toMain = args[0] as SendPort;
  final cmdPort = ReceivePort();
  toMain.send(<String, Object>{'type': 'ready', 'port': cmdPort.sendPort});
  cmdPort.listen((msg) async {
    if ((msg as Map)['cmd'] != 'deletions') return;
    for (var i = 1; i <= 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      toMain.send(<String, Object>{
        'type': 'progress',
        'bytes': i * 10,
        'total': 100,
      });
    }
    toMain.send(<String, Object>{
      'type': 'deletions',
      'exportedAt': 5,
      'rows': <Object>[],
    });
  });
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('s3base'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('spawns and disposes without hanging', () async {
    final f = _writeBase(tmp, {
      'exportedAt': 1,
      'deletions': <String, dynamic>{},
      'data': <String, dynamic>{},
    });
    final client = await BaseParseClient.spawn(f.path);
    await client.dispose();
  });

  test(
    'times out (not hang) when the worker goes silent after handshake',
    () async {
      final f = _writeBase(tmp, {
        'exportedAt': 1,
        'deletions': <String, dynamic>{},
        'data': <String, dynamic>{},
      });
      final original = BaseParseClient.messageTimeout;
      BaseParseClient.messageTimeout = const Duration(milliseconds: 300);
      try {
        final client = await BaseParseClient.spawn(
          f.path,
          entryPoint: _workerReadyThenSilent,
        );
        // A pull against a silent worker must surface a BaseParseException (so the
        // SyncService caller falls back to the inline parser) rather than hang.
        await expectLater(
          client.readScalarsAndDeletions(),
          throwsA(isA<BaseParseException>()),
        );
        await client.dispose();
      } finally {
        BaseParseClient.messageTimeout = original;
      }
    },
  );

  test('surfaces a worker parse error as BaseParseException', () async {
    // A corrupt base file: the real worker fails to read/parse and reports an
    // error, which the client raises so the caller falls back to inline.
    final f = File(p.join(tmp.path, 'base.json'))
      ..writeAsStringSync('{ not valid json');
    await expectLater(() async {
      final client = await BaseParseClient.spawn(f.path);
      try {
        await client.readScalarsAndDeletions();
      } finally {
        await client.dispose();
      }
    }(), throwsA(isA<BaseParseException>()));
  });

  test('dispose completes a pending pull with an error (no hang)', () async {
    final f = _writeBase(tmp, {
      'exportedAt': 1,
      'deletions': <String, dynamic>{},
      'data': <String, dynamic>{},
    });
    final client = await BaseParseClient.spawn(
      f.path,
      entryPoint: _workerReadyThenSilent,
    );
    final pending = client.readScalarsAndDeletions();
    await client.dispose();
    await expectLater(pending, throwsA(isA<BaseParseException>()));
  });

  test(
    'readScalarsAndDeletions returns exportedAt + deletions in file order',
    () async {
      final doc = {
        'exportedAt': 42,
        'deletions': {
          'dives': [
            {'id': 'd1', 'deletedAt': 100},
            {'id': 'd2', 'deletedAt': 200},
          ],
        },
        'data': {
          'dives': [
            {'id': 'a', 'updatedAt': 1},
          ],
        },
      };
      final f = _writeBase(tmp, doc);
      final client = await BaseParseClient.spawn(f.path);
      final r = await client.readScalarsAndDeletions();
      await client.dispose();

      expect(r.exportedAt, 42);
      expect(r.deletions.map((e) => e.table).toList(), ['dives', 'dives']);
      expect(r.deletions.map((e) => e.row['id']).toList(), ['d1', 'd2']);
    },
  );

  test(
    'readScalarsAndDeletions normalizes a legacy bare-string deletion row',
    () async {
      // Old bases encode a deletion as a bare JSON string id; the inline path
      // synthesizes {id, deletedAt: 0} for these. The worker must match, or
      // these peers crash _decodeRows (cast to Map) and lose the offload.
      final doc = {
        'exportedAt': 7,
        'deletions': {
          'dives': [
            'legacy-string-id',
            {'id': 'modern', 'deletedAt': 500},
          ],
        },
        'data': <String, dynamic>{},
      };
      final f = _writeBase(tmp, doc);
      final client = await BaseParseClient.spawn(f.path);
      final r = await client.readScalarsAndDeletions();
      await client.dispose();

      expect(r.deletions.map((e) => e.table).toList(), ['dives', 'dives']);
      expect(r.deletions[0].row['id'], 'legacy-string-id');
      expect(r.deletions[0].row['deletedAt'], 0);
      expect(r.deletions[1].row['id'], 'modern');
      expect(r.deletions[1].row['deletedAt'], 500);
    },
  );

  test(
    'dataRows streams filtered data rows in file order across batches',
    () async {
      final doc = {
        'exportedAt': 1,
        'deletions': <String, dynamic>{},
        'data': {
          'dives': [
            for (var i = 0; i < 1200; i++) {'id': 'd$i', 'updatedAt': i},
          ],
          'sites': [
            {'id': 's1', 'updatedAt': 1},
          ],
        },
      };
      final f = _writeBase(tmp, doc);
      final client = await BaseParseClient.spawn(f.path);

      client.startDataRows({'dives'});
      final got = <String>[];
      List<({String table, Map<String, dynamic> row})>? batch;
      while ((batch = await client.nextDataBatch()) != null) {
        for (final r in batch!) {
          expect(r.table, 'dives'); // 'sites' filtered out
          got.add(r.row['id'] as String);
        }
      }
      await client.dispose();

      expect(got.length, 1200);
      expect(got.first, 'd0');
      expect(
        got.last,
        'd1199',
      ); // order preserved across the 500-row boundaries
    },
  );

  test('dataRows closes a batch on bytes before it reaches 500 rows, so a '
      'run of large series rows stays small (issue #5971)', () async {
    // 40 rows of about 2 KB each: one 500-row batch by count alone.
    final blob = 'A' * 2000;
    final doc = {
      'exportedAt': 1,
      'deletions': <String, dynamic>{},
      'data': {
        'diveProfileSeries': [
          for (var i = 0; i < 40; i++) {'id': 's$i', 'samples': blob},
        ],
      },
    };
    final f = _writeBase(tmp, doc);
    final client = await BaseParseClient.spawn(f.path, batchBytes: 10000);

    client.startDataRows({'diveProfileSeries'});
    final sizes = <int>[];
    final got = <String>[];
    List<({String table, Map<String, dynamic> row})>? batch;
    while ((batch = await client.nextDataBatch()) != null) {
      sizes.add(batch!.length);
      got.addAll(batch.map((r) => r.row['id'] as String));
    }
    await client.dispose();

    // Each row is ~2 KB: four fit in 10,000 bytes and a fifth would not.
    expect(sizes, [4, 4, 4, 4, 4, 4, 4, 4, 4, 4]);
    expect(got, [for (var i = 0; i < 40; i++) 's$i']);
  });

  test(
    'spawn rejects (does not hang) when the worker errors before handshake',
    () async {
      final f = _writeBase(tmp, {
        'exportedAt': 1,
        'deletions': <String, dynamic>{},
        'data': <String, dynamic>{},
      });
      // A worker error before 'ready' must surface as a thrown exception so the
      // caller falls back to inline -- never an unhandled LateInitializationError
      // that leaves the spawn Future hanging forever. The .timeout guard turns a
      // regression (hang) into a TimeoutException, failing this expectation.
      await expectLater(
        BaseParseClient.spawn(
          f.path,
          entryPoint: _workerThrowsBeforeReady,
        ).timeout(const Duration(seconds: 5)),
        throwsA(isA<BaseParseException>()),
      );
    },
  );

  test('spawn rejects when no handshake arrives within the timeout', () async {
    final f = _writeBase(tmp, {
      'exportedAt': 1,
      'deletions': <String, dynamic>{},
      'data': <String, dynamic>{},
    });
    await expectLater(
      BaseParseClient.spawn(
        f.path,
        entryPoint: _workerSilentNoHandshake,
        handshakeTimeout: const Duration(milliseconds: 300),
      ).timeout(const Duration(seconds: 5)),
      throwsA(isA<BaseParseException>()),
    );
  });

  test(
    'progress heartbeats keep a slow worker alive past the message timeout',
    () async {
      // A 730 MB base takes a single pass well over 60 s on a phone. The
      // timeout must measure worker SILENCE, not reply latency: as long as the
      // worker keeps reporting bytes consumed, the pull waits for it instead
      // of degrading to the UI-isolate parse (issue #1421).
      final f = _writeBase(tmp, {
        'exportedAt': 1,
        'deletions': <String, dynamic>{},
        'data': <String, dynamic>{},
      });
      final original = BaseParseClient.messageTimeout;
      BaseParseClient.messageTimeout = const Duration(milliseconds: 300);
      final seen = <(int, int)>[];
      try {
        final client = await BaseParseClient.spawn(
          f.path,
          entryPoint: _workerSlowWithHeartbeats,
          onProgress: (bytes, total) => seen.add((bytes, total)),
        );
        final r = await client.readScalarsAndDeletions();
        await client.dispose();
        expect(r.exportedAt, 5);
      } finally {
        BaseParseClient.messageTimeout = original;
      }
      expect(seen.length, 10);
      expect(seen.last, (100, 100));
    },
  );

  test(
    'the real worker reports bytes consumed, ending at the file length',
    () async {
      final f = _writeBase(tmp, {
        'exportedAt': 1,
        'deletions': <String, dynamic>{},
        'data': {
          'dives': [
            for (var i = 0; i < 50; i++) {'id': 'd$i', 'updatedAt': i},
          ],
        },
      });
      final length = f.lengthSync();
      final seen = <(int, int)>[];
      final client = await BaseParseClient.spawn(
        f.path,
        onProgress: (bytes, total) => seen.add((bytes, total)),
      );
      await client.readScalarsAndDeletions();
      expect(seen, isNotEmpty, reason: 'pass 1 must report progress');
      expect(seen.last, (length, length));

      seen.clear();
      client.startDataRows({'dives'});
      while (await client.nextDataBatch() != null) {}
      await client.dispose();
      expect(seen.last, (length, length));
    },
  );
}
