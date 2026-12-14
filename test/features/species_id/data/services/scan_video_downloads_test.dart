import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/species_id/data/services/scan_video_downloads.dart';

/// A video kept on a server (an Immich one) is scanned from a file here,
/// downloaded once for the whole scan, which reads it chunk by chunk.
void main() {
  late Directory root;
  late ScanVideoDownloads downloads;
  final opened = <String>[];

  Future<ScanVideoSource> Function() server(
    String key,
    List<int> bytes, {
    bool sized = true,
  }) => () async {
    opened.add(key);
    return (
      bytes: Stream.fromIterable([bytes.sublist(0, 2), bytes.sublist(2)]),
      length: sized ? bytes.length : null,
    );
  };

  setUp(() async {
    opened.clear();
    root = await Directory.systemTemp.createTemp('scan_video_downloads_');
    downloads = ScanVideoDownloads(root: p.join(root.path, 'videos'));
  });

  tearDown(() async {
    await downloads.dispose();
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('every chunk of one scan reads the one download', () async {
    final reader = downloads.readerFor('a1', server('a1', [1, 2, 3, 4]));

    final first = await reader((path) => File(path).readAsBytes());
    final second = await reader((path) => File(path).readAsBytes());

    expect(first, [1, 2, 3, 4]);
    expect(second, [1, 2, 3, 4]);
    expect(opened, ['a1']);
  });

  test('chunks asking at once share the download under way', () async {
    final reader = downloads.readerFor('a1', server('a1', [1, 2, 3, 4]));

    final both = await Future.wait([
      reader((path) async => File(path).lengthSync()),
      reader((path) async => File(path).lengthSync()),
    ]);

    expect(both, [4, 4]);
    expect(opened, ['a1']);
  });

  test('the next video replaces the last: one is kept at a time', () async {
    final a = downloads.readerFor('a1', server('a1', [1, 2, 3]));
    final aPath = await a((path) async => path);
    final b = downloads.readerFor('b2', server('b2', [7, 8, 9]));

    final read = await b((path) => File(path).readAsBytes());

    expect(read, [7, 8, 9]);
    expect(File(aPath!).existsSync(), isFalse);
    expect(Directory(p.join(root.path, 'videos')).listSync(), hasLength(1));
  });

  test('the file keeps the extension it was named with', () async {
    final reader = downloads.readerFor(
      'a1',
      server('a1', [1, 2, 3]),
      extension: '.mov',
    );

    expect(await reader((path) async => p.extension(path)), '.mov');
  });

  test('a download that fails reads as no file, leaves nothing behind, '
      'and the next read tries again', () async {
    var fail = true;
    final reader = downloads.readerFor('a1', () async {
      opened.add('a1');
      if (fail) {
        return (
          bytes: _then(
            Stream<List<int>>.value([1, 2]),
            Stream.error(const SocketException('gone')),
          ),
          length: 3,
        );
      }
      return (bytes: Stream<List<int>>.value([1, 2, 3]), length: 3);
    });

    expect(await reader((path) async => path), isNull);
    expect(Directory(p.join(root.path, 'videos')).listSync(), isEmpty);
    expect(downloads.progressOf('a1'), isNull);

    fail = false;
    expect(await reader((path) => File(path).readAsBytes()), [1, 2, 3]);
    expect(opened, ['a1', 'a1']);
  });

  test('a server that refuses reads as no file', () async {
    final reader = downloads.readerFor(
      'a1',
      () async => throw const HttpException('401'),
    );

    expect(await reader((path) async => path), isNull);
  });

  group('progress', () {
    test('rises with the bytes as they arrive, and clears once the file '
        'is here', () async {
      final body = StreamController<List<int>>();
      final reader = downloads.readerFor(
        'a1',
        () async => (bytes: body.stream, length: 200),
      );
      final seen = <double?>[];
      final watching = downloads.changes.listen(
        (_) => seen.add(downloads.progressOf('a1')),
      );
      addTearDown(watching.cancel);

      final read = reader((path) async => path);
      await pumpEventQueue();
      expect(downloads.progressOf('a1'), 0);
      body.add(List.filled(50, 1));
      await pumpEventQueue();
      expect(downloads.progressOf('a1'), 0.25);
      body.add(List.filled(150, 1));
      await body.close();
      await read;

      expect(downloads.progressOf('a1'), isNull);
      expect(seen, containsAllInOrder([0.0, 0.25, 1.0, null]));
    });

    test(
      'says nothing without a length: there is no fraction to give',
      () async {
        final reader = downloads.readerFor(
          'a1',
          server('a1', [1, 2, 3, 4], sized: false),
        );
        final seen = <double?>[];
        final watching = downloads.changes.listen(
          (_) => seen.add(downloads.progressOf('a1')),
        );
        addTearDown(watching.cancel);

        await reader((path) async => path);

        expect(seen.whereType<double>(), isEmpty);
      },
    );

    test('tells of each whole percent once, not of every piece', () async {
      final reader = downloads.readerFor(
        'a1',
        () async => (
          bytes: Stream.fromIterable(List.generate(1000, (_) => [1])),
          length: 1000,
        ),
      );
      var told = 0;
      final watching = downloads.changes.listen((_) => told++);
      addTearDown(watching.cancel);

      await reader((path) async => path);
      await pumpEventQueue();

      // 0% to 100%, and the end.
      expect(told, lessThanOrEqualTo(102));
    });
  });

  test('dispose removes what was downloaded', () async {
    final reader = downloads.readerFor('a1', server('a1', [1, 2, 3]));
    await reader((path) async => path);

    await downloads.dispose();

    expect(Directory(p.join(root.path, 'videos')).existsSync(), isFalse);
  });
}

Stream<List<int>> _then(
  Stream<List<int>> first,
  Stream<List<int>> next,
) async* {
  yield* first;
  yield* next;
}
