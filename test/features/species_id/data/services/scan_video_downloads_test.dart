import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/species_id/data/services/scan_video_downloads.dart';

import '../../../../helpers/dart_process.dart';
import '../../../../helpers/silent_files.dart';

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
    String? type,
  }) => () async {
    opened.add(key);
    return (
      bytes: Stream.fromIterable([bytes.sublist(0, 2), bytes.sublist(2)]),
      length: sized ? bytes.length : null,
      type: type,
    );
  };

  setUp(() async {
    opened.clear();
    root = await Directory.systemTemp.createTemp('scan_video_downloads_');
    downloads = ScanVideoDownloads(
      root: () async => p.join(root.path, 'videos'),
    );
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

  test('two videos are kept, so a scan put back for another resumes on '
      'its file; a third evicts the oldest', () async {
    final a = downloads.readerFor('a1', server('a1', [1, 2, 3]));
    final aPath = await a((path) async => path);
    final b = downloads.readerFor('b2', server('b2', [7, 8, 9]));
    final bPath = await b((path) async => path);

    // A resumes after B: its file is still here, fetched once.
    expect(await a((path) => File(path).readAsBytes()), [1, 2, 3]);
    expect(opened, ['a1', 'b2']);

    final c = downloads.readerFor('c3', server('c3', [4, 5, 6]));
    await c((path) async => path);

    // A was read after B, so B is the oldest and goes.
    expect(File(aPath!).existsSync(), isTrue);
    expect(File(bPath!).existsSync(), isFalse);
    expect(Directory(p.join(root.path, 'videos')).listSync(), hasLength(2));
  });

  test(
    'a download that fails removes no video kept for another scan',
    () async {
      final a = downloads.readerFor('a1', server('a1', [1, 2, 3]));
      final aPath = await a((path) async => path);
      final b = downloads.readerFor(
        'b2',
        () async => throw const HttpException('down'),
      );

      expect(await b((path) async => path), isNull);
      expect(File(aPath!).existsSync(), isTrue);
    },
  );

  test('what is logged of a failure never holds the address, which on a '
      'share opens the album', () async {
    final seen = <LogEntry>[];
    final sub = LoggerService.logStream.listen(seen.add);
    addTearDown(sub.cancel);
    final address = Uri.parse(
      'https://nas.example.com/entry.cgi?passphrase=code1&_sharing_id=code1',
    );
    for (final failure in [
      http.ClientException('Connection refused', address),
      HttpException('Connection closed', uri: address),
      http.ClientException('No video: HTTP 403, text/html'),
    ]) {
      await downloads.fetchOriginal('a1', () async => throw failure);
    }
    await pumpEventQueue();
    final lines = seen.map((e) => e.message).join('\n');
    expect(lines, isNot(contains('code1')));
    expect(lines, isNot(contains('nas.example.com')));
    // Our own words carry no address, and say what went wrong.
    expect(lines, contains('HTTP 403'));
  });

  test('what an earlier run left can be cleared without a download, and '
      'never what this one has downloaded', () async {
    final left = File(p.join(root.path, 'videos', 'original_old.mp4'));
    await left.create(recursive: true);

    await downloads.clearLeftovers();
    expect(left.existsSync(), isFalse);
    expect(opened, isEmpty);

    final path = await downloads.fetchOriginal('a1', server('a1', [1, 2, 3]));
    await downloads.clearLeftovers();
    expect(File(path!).existsSync(), isTrue);
  });

  test('downloads of two videos at once both stay accounted for', () async {
    final a = downloads.readerFor('a1', server('a1', [1, 2, 3]));
    final b = downloads.readerFor('b2', server('b2', [7, 8, 9]));
    final c = downloads.readerFor('c3', server('c3', [4, 5, 6]));

    await Future.wait([a((path) async => path), b((path) async => path)]);
    await c((path) async => path);

    // The two kept, never a third left behind untracked.
    expect(Directory(p.join(root.path, 'videos')).listSync(), hasLength(2));
  });

  test('a video left by an earlier run (the app was killed) is cleared '
      'before the first download', () async {
    final stale = File(p.join(root.path, 'videos', 'old.mp4'))
      ..createSync(recursive: true)
      ..writeAsBytesSync([9, 9, 9]);
    final reader = downloads.readerFor('a1', server('a1', [1, 2, 3]));

    await reader((path) async => path);

    expect(stale.existsSync(), isFalse);
    expect(Directory(p.join(root.path, 'videos')).listSync(), hasLength(1));
  });

  test('without a type from the server, the file keeps the extension it '
      'was named with', () async {
    final reader = downloads.readerFor(
      'a1',
      server('a1', [1, 2, 3]),
      extension: '.mov',
    );

    expect(await reader((path) async => p.extension(path)), '.mov');
  });

  test('the file is named for what the server sent: an MKV original '
      'served as Immich\'s MP4 copy is an .mp4', () async {
    final reader = downloads.readerFor(
      'a1',
      server('a1', [1, 2, 3], type: 'video/mp4; charset=binary'),
      extension: '.mkv',
    );

    expect(await reader((path) async => p.extension(path)), '.mp4');
  });

  test('a type it does not know leaves the named extension', () async {
    final reader = downloads.readerFor(
      'a1',
      server('a1', [1, 2, 3], type: 'application/octet-stream'),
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
          type: null,
        );
      }
      return (bytes: Stream<List<int>>.value([1, 2, 3]), length: 3, type: null);
    });

    expect(await reader((path) async => path), isNull);
    expect(Directory(p.join(root.path, 'videos')).listSync(), isEmpty);
    expect(downloads.progressOf('a1'), isNull);
    expect(downloads.failedLast('a1'), isTrue);

    fail = false;
    expect(await reader((path) => File(path).readAsBytes()), [1, 2, 3]);
    expect(opened, ['a1', 'a1']);
    expect(downloads.failedLast('a1'), isFalse);
  });

  test('an empty answer is no video, and is asked for again', () async {
    Future<ScanVideoSource> empty() async =>
        (bytes: const Stream<List<int>>.empty(), length: 0, type: 'video/mp4');
    expect(await downloads.fetchOriginal('a1', empty), isNull);
    expect(downloads.originalPathOf('a1'), isNull);
    expect(
      await downloads.readerFor('a1', empty)((path) async => path),
      isNull,
    );
    expect(downloads.failedLast('a1'), isTrue);
    expect(
      Directory(p.join(root.path, 'videos')).listSync().whereType<File>().where(
        (f) => p.basename(f.path).startsWith(RegExp('a1|original')),
      ),
      isEmpty,
    );

    final path = await downloads.fetchOriginal('a1', server('a1', [1, 2, 3]));
    expect(await File(path!).readAsBytes(), [1, 2, 3]);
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
        () async => (bytes: body.stream, length: 200, type: null),
      );
      final seen = <double?>[];
      final watching = downloads.changes.listen(
        (_) => seen.add(downloads.progressOf('a1')),
      );
      addTearDown(watching.cancel);

      // Wait for each value as it is told, not for a fixed number of
      // event-loop turns: the download makes its folder on disk before it
      // reports anything, and file I/O can take longer than those turns on
      // a loaded CI runner (issue #5802).
      Future<void> progressIs(double expected) async {
        if (downloads.progressOf('a1') == expected) return;
        await downloads.changes
            .firstWhere((_) => downloads.progressOf('a1') == expected)
            .timeout(const Duration(seconds: 10));
      }

      final read = reader((path) async => path);
      await progressIs(0);
      body.add(List.filled(50, 1));
      await progressIs(0.25);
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
          type: null,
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

  group('the folder, found by the app', () {
    test('is looked up once, at the first download', () async {
      var lookups = 0;
      final found = ScanVideoDownloads(
        root: () async {
          lookups++;
          return p.join(root.path, 'found');
        },
      );
      addTearDown(found.dispose);
      expect(lookups, 0);

      await found.readerFor('a1', server('a1', [1, 2]))((path) async => path);
      await found.readerFor('b2', server('b2', [3, 4]))((path) async => path);

      expect(lookups, 1);
      expect(Directory(p.join(root.path, 'found')).listSync(), hasLength(2));
    });

    test(
      'that cannot be found fails that read, and a later one finds it',
      () async {
        var fail = true;
        final found = ScanVideoDownloads(
          root: () async {
            if (fail) throw StateError('no cache directory yet');
            return p.join(root.path, 'found');
          },
        );
        addTearDown(found.dispose);
        final reader = found.readerFor('a1', server('a1', [1, 2, 3]));

        expect(await reader((path) async => path), isNull);
        expect(found.failedLast('a1'), isTrue);

        fail = false;
        expect(await reader((path) => File(path).readAsBytes()), [1, 2, 3]);
        expect(found.failedLast('a1'), isFalse);
      },
    );

    test('never looked up, nothing is removed at dispose', () async {
      var lookups = 0;
      final found = ScanVideoDownloads(
        root: () async {
          lookups++;
          return p.join(root.path, 'found');
        },
      );

      await found.dispose();

      expect(lookups, 0);
    });
  });

  group('an original (issue #6158)', () {
    late Set<String> inUse;

    setUp(() {
      inUse = {};
      downloads = ScanVideoDownloads(
        root: () async => p.join(root.path, 'videos'),
        inUse: inUse.contains,
      );
    });

    Future<String?> original(String id, [List<int> bytes = const [7, 8, 9]]) =>
        downloads.fetchOriginal(id, server('original $id', bytes));

    Future<String?> smaller(String id) =>
        downloads.readerFor(id, server(id, [1, 2, 3]))((path) async => path);

    List<String> parts() => [
      for (final e in Directory(p.join(root.path, 'videos')).listSync())
        if (e.path.endsWith('.part')) e.path,
    ];

    test('is never answered with the smaller copy, nor the reverse', () async {
      final copy = await smaller('a1');
      final whole = await original('a1');
      expect(File(copy!).readAsBytesSync(), [1, 2, 3]);
      expect(File(whole!).readAsBytesSync(), [7, 8, 9]);
      expect(await smaller('a1'), copy);
      expect(downloads.originalPathOf('a1'), whole);
      expect(opened, ['a1', 'original a1']);
    });

    test('stays beside two smaller copies, one at a time', () async {
      final a = await smaller('a1');
      final b = await smaller('b2');
      final first = await original('a1');
      expect(File(a!).existsSync(), isTrue);
      expect(File(b!).existsSync(), isTrue);

      final second = await original('b2');
      expect(File(first!).existsSync(), isFalse);
      expect(downloads.originalPathOf('a1'), isNull);
      expect(downloads.originalPathOf('b2'), second);
      expect(File(a).existsSync(), isTrue);
    });

    test('waiting for its scan is not removed to make room', () async {
      inUse.add('a1');
      final first = await original('a1');
      await original('b2');
      expect(File(first!).existsSync(), isTrue);

      inUse.clear();
      await downloads.trim();
      expect(File(first).existsSync(), isFalse);
      expect(downloads.originalPathOf('b2'), isNotNull);
    });

    test('tells how far it has got, apart from the smaller copy', () async {
      final body = StreamController<List<int>>();
      final fetched = downloads.fetchOriginal(
        'a1',
        () async => (bytes: body.stream, length: 4, type: null),
      );
      final half = downloads.changes.firstWhere(
        (_) => downloads.originalProgressOf('a1') == 0.5,
      );
      body.add([1, 2]);
      await half;
      expect(downloads.progressOf('a1'), isNull);
      body.add([3, 4]);
      unawaited(body.close());
      expect(await fetched, isNotNull);
      expect(downloads.originalProgressOf('a1'), isNull);
    });

    for (final version in VideoVersion.values) {
      test('cancelled part way, the ${version.name} one leaves nothing '
          'behind, and can be asked for again', () async {
        final body = StreamController<List<int>>();
        addTearDown(() => unawaited(body.close()));
        Future<ScanVideoSource> stuck() async {
          opened.add('stuck');
          return (bytes: body.stream, length: 4, type: null);
        }

        final fetched = version == VideoVersion.original
            ? downloads.fetchOriginal('a1', stuck)
            : downloads.readerFor('a1', stuck)((path) async => path);
        while (!body.hasListener) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        body.add([1, 2]);
        await pumpEventQueue();
        expect(downloads.cancel('a1', version: version), isTrue);
        // Asked again before the cancelled one has tidied up.
        final again = version == VideoVersion.original
            ? original('a1')
            : smaller('a1');
        expect(await fetched, isNull);
        expect(await again, isNotNull);
        expect(parts(), isEmpty);
        // The diver stopped it: that is no failure to tell of.
        expect(downloads.failedLast('a1'), isFalse);
        expect(downloads.cancel('a1', version: version), isFalse);
      });
    }

    test('that cannot be written gives null and keeps what is here', () async {
      final kept = await original('a1');
      // Nothing can be written under a name a folder already has.
      Directory(
        p.join(root.path, 'videos', 'original_b2_$pid.part'),
      ).createSync(recursive: true);
      expect(await original('b2'), isNull);
      expect(File(kept!).existsSync(), isTrue);
      expect(downloads.originalPathOf('b2'), isNull);
    });
  });

  group('with another copy of the app running', () {
    /// A second process that takes the folder's lock as [mode] says, tells
    /// how that went, and holds it until it is stopped.
    Future<DartProcess> otherCopy(String mode) => DartProcess.start(
      root,
      '''
import 'dart:io';
void main(List<String> args) {
  final file = File(args.single)..createSync(recursive: true);
  final handle = file.openSync(mode: FileMode.append);
  try {
    handle.lockSync(FileLock.$mode);
    print('free');
  } on FileSystemException {
    print('held');
  }
  stdin.readLineSync();
}
''',
      [p.join(root.path, 'videos.lock')],
    );

    Future<File> theirs() =>
        File(p.join(root.path, 'videos', 'theirs.mp4')).create(recursive: true);

    test('its videos stay, at the start and at the end', () async {
      final other = await otherCopy('shared');
      addTearDown(other.stop);
      expect(await other.nextLine(), 'free');
      final file = await theirs();

      await downloads.clearLeftovers();
      final own = await downloads.fetchOriginal('a1', server('a1', [1, 2, 3]));
      expect(file.existsSync(), isTrue);

      await downloads.dispose();
      expect(file.existsSync(), isTrue);
      expect(File(own!).existsSync(), isFalse);
    });

    test('once it has ended, what it left is cleared', () async {
      final other = await otherCopy('shared');
      expect(await other.nextLine(), 'free');
      final file = await theirs();
      await other.stop();

      await downloads.clearLeftovers();
      expect(file.existsSync(), isFalse);
    });

    test('it can tell that this one uses the folder', () async {
      await downloads.clearLeftovers();
      final other = await otherCopy('exclusive');
      addTearDown(other.stop);
      expect(await other.nextLine(), 'held');
    });
  });

  test('a folder whose file system has no locks is cleared too', () async {
    final left = File(p.join(root.path, 'videos', 'old.mp4'));
    await left.create(recursive: true);
    await withoutFileLocks(
      p.join(root.path, 'videos.lock'),
      downloads.clearLeftovers,
    );
    expect(left.existsSync(), isFalse);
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
