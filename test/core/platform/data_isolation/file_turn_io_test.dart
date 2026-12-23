import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/data_isolation/file_turn_io.dart';

/// Takes the turn on [path], says so on [taken] and never gives it back.
Future<void> _keepTurn((String path, SendPort taken) args) =>
    inFileTurn(args.$1, () {
      args.$2.send(true);
      // An open port keeps the isolate alive.
      return ReceivePort().first;
    }, limit: const Duration(seconds: 5));

void main() {
  late Directory temp;
  late String path;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('file_turn_');
    path = p.join(temp.path, 'turn.lock');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Future<String> take({Duration limit = const Duration(seconds: 5)}) =>
      inFileTurn(path, () async => 'mine', limit: limit);

  test('gives the turn back when the action throws', () async {
    await expectLater(
      inFileTurn<void>(
        path,
        () async => throw StateError('no'),
        limit: const Duration(seconds: 5),
      ),
      throwsStateError,
    );
    expect(await take(), 'mine');
  });

  test('a turn someone keeps is not taken away, only waited for so '
      'long', () async {
    final done = Completer<void>();
    final other = inFileTurn(
      path,
      () => done.future,
      limit: const Duration(seconds: 5),
    );
    await expectLater(
      take(limit: const Duration(milliseconds: 100)),
      throwsA(isA<FileSystemException>()),
    );
    done.complete();
    await other;
    expect(await take(), 'mine');
  });

  test('a turn is over when its engine is gone', () async {
    final taken = ReceivePort();
    final gone = ReceivePort();
    final other = await Isolate.spawn(_keepTurn, (
      path,
      taken.sendPort,
    ), onExit: gone.sendPort);
    await taken.first;
    await expectLater(
      take(limit: const Duration(milliseconds: 100)),
      throwsA(isA<FileSystemException>()),
    );

    other.kill(priority: Isolate.immediate);
    await gone.first;
    expect(await take(), 'mine');
  });

  test('leaves nothing beside its own empty file', () async {
    await inFileTurn(path, () async {
      expect([for (final file in temp.listSync()) file.path], [path]);
    }, limit: const Duration(seconds: 5));
    expect([for (final file in temp.listSync()) file.path], [path]);
    expect(File(path).lengthSync(), 0);
  });

  test('a file that cannot be made is a file error', () {
    expect(
      inFileTurn(
        p.join(temp.path, 'missing', 'turn.lock'),
        () async {},
        limit: const Duration(seconds: 5),
      ),
      throwsA(isA<FileSystemException>()),
    );
  });
}
