import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/types.dart';

import 'package:submersion/core/platform/data_isolation/file_shared_preferences_store.dart';

/// The lock file as a scanner holds it: it can be made but not removed.
class _StuckLock implements File {
  _StuckLock(this._real);

  final File _real;

  @override
  Future<File> create({bool recursive = false, bool exclusive = false}) =>
      _real.create(recursive: recursive, exclusive: exclusive);

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async =>
      throw FileSystemException('Cannot delete file', _real.path);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A file one step of which takes its time, the first time it is asked.
class _SlowFile implements File {
  _SlowFile(this._real) : _slow = #stat;
  _SlowFile.deleting(this._real) : _slow = #delete;
  _SlowFile.writing(this._real) : _slow = #writeAsString;

  final File _real;
  Symbol? _slow;

  Future<void> _wait(Symbol step, int milliseconds) async {
    if (_slow != step) return;
    _slow = null;
    await Future<void>.delayed(Duration(milliseconds: milliseconds));
  }

  @override
  String get path => _real.path;

  @override
  Future<File> create({bool recursive = false, bool exclusive = false}) =>
      _real.create(recursive: recursive, exclusive: exclusive);

  /// What it was when asked, handed over late.
  @override
  Future<FileStat> stat() async {
    final stat = await _real.stat();
    await _wait(#stat, 100);
    return stat;
  }

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async {
    await _wait(#delete, 100);
    return _real.delete(recursive: recursive);
  }

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) async {
    await _wait(#writeAsString, 300);
    return _real.writeAsString(
      contents,
      mode: mode,
      encoding: encoding,
      flush: flush,
    );
  }

  @override
  Future<File> rename(String newPath) => _real.rename(newPath);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The preferences file as Windows hands it out while a scanner has it open:
/// the first two reads and the first two renames are refused.
class _ScannedFile implements File {
  _ScannedFile(this._real);

  final File _real;
  static const _busy = 2;
  static const _sharingViolation = OSError('in use by another process', 32);
  int reads = 0;
  int renames = 0;

  @override
  String get path => _real.path;

  @override
  Directory get parent => _real.parent;

  @override
  Future<Uint8List> readAsBytes() async => reads++ < _busy
      ? throw FileSystemException('Cannot open file', path, _sharingViolation)
      : _real.readAsBytes();

  @override
  Future<File> rename(String newPath) async => renames++ < _busy
      ? throw FileSystemException('Cannot rename file', path, _sharingViolation)
      : _real.rename(newPath);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory sandbox;
  late String path;

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('data_isolation_prefs_');
    path = p.join(sandbox.path, 'nested', 'shared_preferences.json');
  });

  tearDown(() async {
    if (sandbox.existsSync()) await sandbox.delete(recursive: true);
  });

  test('a missing file starts empty', () async {
    final store = await FileSharedPreferencesStore.open(path);
    expect(await store.getAll(), isEmpty);
  });

  test('every value type survives a reopen with its type', () async {
    final store = await FileSharedPreferencesStore.open(path);
    await store.setValue('Bool', 'flutter.b', true);
    await store.setValue('Int', 'flutter.i', 42);
    await store.setValue('Double', 'flutter.d', 1.0);
    await store.setValue('String', 'flutter.s', 'text');
    await store.setValue('StringList', 'flutter.l', <String>['a', 'b']);

    final reopened = await FileSharedPreferencesStore.open(path);
    final all = await reopened.getAll();
    expect(all, {
      'flutter.b': true,
      'flutter.i': 42,
      'flutter.d': 1.0,
      'flutter.s': 'text',
      'flutter.l': ['a', 'b'],
    });
    expect(all['flutter.i'], isA<int>());
    expect(all['flutter.d'], isA<double>());
    expect(all['flutter.l'], isA<List<String>>());
  });

  test('remove and clear reach the file', () async {
    final store = await FileSharedPreferencesStore.open(path);
    await store.setValue('String', 'flutter.keep', 'k');
    await store.setValue('String', 'flutter.drop', 'd');
    await store.setValue('String', 'other.key', 'o');

    await store.remove('flutter.drop');
    expect(
      (await FileSharedPreferencesStore.open(path)).getAll(),
      completion({'flutter.keep': 'k'}),
    );

    await store.clear();
    final reopened = await FileSharedPreferencesStore.open(path);
    expect(await reopened.getAll(), isEmpty);
    expect(
      await reopened.getAllWithParameters(
        GetAllParameters(filter: PreferencesFilter(prefix: '')),
      ),
      {'other.key': 'o'},
    );
  });

  test('the allow list limits reads and clears', () async {
    final store = await FileSharedPreferencesStore.open(path);
    await store.setValue('Int', 'flutter.a', 1);
    await store.setValue('Int', 'flutter.b', 2);

    expect(
      await store.getAllWithParameters(
        GetAllParameters(
          filter: PreferencesFilter(
            prefix: 'flutter.',
            allowList: const {'flutter.a'},
          ),
        ),
      ),
      {'flutter.a': 1},
    );

    await store.clearWithParameters(
      ClearParameters(
        filter: PreferencesFilter(
          prefix: 'flutter.',
          allowList: const {'flutter.a'},
        ),
      ),
    );
    expect(await store.getAll(), {'flutter.b': 2});
  });

  test('a broken file is kept aside and the store starts over', () async {
    await File(path).create(recursive: true);
    await File(path).writeAsString('{not json');
    final store = await FileSharedPreferencesStore.open(path);
    expect(await store.getAll(), isEmpty);
    expect(File('$path.broken').readAsStringSync(), '{not json');

    await store.setValue('String', 'flutter.s', 'fresh');
    expect(jsonDecode(await File(path).readAsString()), {'flutter.s': 'fresh'});
  });

  test('a file in another encoding is a broken one too', () async {
    // UTF-16, as PowerShell's Out-File writes it.
    final bytes = [0xff, 0xfe, 0x7b, 0, 0x7d, 0];
    await File(path).create(recursive: true);
    await File(path).writeAsBytes(bytes);
    final store = await FileSharedPreferencesStore.open(path);
    expect(await store.getAll(), isEmpty);
    expect(File('$path.broken').readAsBytesSync(), bytes);
  });

  test('a file that exists but cannot be read stops the open', () async {
    // A folder where the file should be: reading fails, but not as
    // "not found", so starting empty would overwrite what is there.
    await Directory(path).create(recursive: true);
    expect(
      FileSharedPreferencesStore.open(path),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('overlapping writes all reach the file', () async {
    final store = await FileSharedPreferencesStore.open(path);
    final results = await Future.wait([
      for (var i = 0; i < 25; i++) store.setValue('Int', 'flutter.k$i', i),
    ]);
    expect(results, everyElement(isTrue));
    final reopened = await FileSharedPreferencesStore.open(path);
    expect(await reopened.getAll(), {
      for (var i = 0; i < 25; i++) 'flutter.k$i': i,
    });
    expect(File('$path.tmp').existsSync(), isFalse);
  });

  test("two stores on one file keep each other's changes", () async {
    // Two engines, or two processes, each with a store of its own.
    final a = await FileSharedPreferencesStore.open(path);
    final b = await FileSharedPreferencesStore.open(path);
    final results = await Future.wait([
      for (var i = 0; i < 15; i++) ...[
        a.setValue('Int', 'flutter.a$i', i),
        b.setValue('Int', 'flutter.b$i', i),
      ],
    ]);
    expect(results, everyElement(isTrue));
    final expected = {
      for (var i = 0; i < 15; i++) ...{'flutter.a$i': i, 'flutter.b$i': i},
    };
    expect(await a.getAll(), expected);
    expect(await b.getAll(), expected);
    expect(File('$path.lock').existsSync(), isFalse);
  });

  test('a lock left behind by a crash is taken over', () async {
    final lock = File('$path.lock');
    await lock.create(recursive: true);
    await lock.setLastModified(
      DateTime.now().subtract(const Duration(minutes: 1)),
    );
    final store = await FileSharedPreferencesStore.open(path);
    expect(await store.setValue('Int', 'flutter.i', 1), isTrue);
    expect(lock.existsSync(), isFalse);
  });

  test('a lock dated in the future is taken over too', () async {
    // The clock was set back after the crash that left it.
    final lock = File('$path.lock');
    await lock.create(recursive: true);
    await lock.setLastModified(DateTime.now().add(const Duration(hours: 1)));
    final store = await FileSharedPreferencesStore.open(path);
    expect(await store.setValue('Int', 'flutter.i', 1), isTrue);
  });

  for (final (late, slow) in [
    ('sees the old lock and acts on it late', _SlowFile.new),
    ('is slow to remove the old lock', _SlowFile.deleting),
  ]) {
    test('a waiter that $late leaves the new lock alone', () async {
      final slowStore = await FileSharedPreferencesStore.open(path);
      final quickStore = await FileSharedPreferencesStore.open(path);
      final lock = File('$path.lock');
      await lock.create();
      await lock.setLastModified(
        DateTime.now().subtract(const Duration(minutes: 1)),
      );

      // Both find the lock a crash left. The quick one takes it over and is
      // still writing when the slow one gets to its next step.
      Future<bool> save(
        FileSharedPreferencesStore store,
        String name,
        String slowPath,
        File Function(File) slowFile,
      ) => IOOverrides.runZoned(
        () => store.setValue('String', 'flutter.$name', name),
        createFile: (made) {
          final real = Zone.root.run(() => File(made));
          return made == slowPath ? slowFile(real) : real;
        },
      );
      final results = await Future.wait([
        save(slowStore, 'slow', '$path.lock', slow),
        save(quickStore, 'quick', '$path.tmp', _SlowFile.writing),
      ]);

      expect(results, everyElement(isTrue));
      expect(await quickStore.getAll(), {
        'flutter.slow': 'slow',
        'flutter.quick': 'quick',
      });
      expect(
        [for (final e in File(path).parent.listSync()) p.basename(e.path)],
        [p.basename(path)],
      );
    });
  }

  test('a takeover a crash cut short does not block the next one', () async {
    final past = DateTime.now().subtract(const Duration(minutes: 1));
    for (final suffix in ['.lock', '.lock.takeover']) {
      final file = File('$path$suffix');
      await file.create(recursive: true);
      await file.setLastModified(past);
    }
    final store = await FileSharedPreferencesStore.open(path);
    expect(await store.setValue('Int', 'flutter.i', 1), isTrue);
    expect(File('$path.lock').existsSync(), isFalse);
  });

  test('a file a scanner holds on Windows is read again, not given up '
      'on', () async {
    final real = File(path);
    await real.create(recursive: true);
    for (final (content, expected) in [
      ('{"flutter.i":1}', {'flutter.i': 1}),
      ('not json', <String, Object>{}),
    ]) {
      await real.writeAsString(content);
      final scanned = _ScannedFile(real);
      final all = await IOOverrides.runZoned(
        () async => (await FileSharedPreferencesStore.open(
          path,
          windows: true,
        )).getAll(),
        createFile: (name) =>
            name == path ? scanned : Zone.root.run(() => File(name)),
      );
      expect(all, expected, reason: content);
    }
    expect(File('$path.broken').readAsStringSync(), 'not json');
  });

  test(
    'a lock that cannot be removed does not fail the write under it',
    () async {
      final store = await FileSharedPreferencesStore.open(path);
      final saved = await IOOverrides.runZoned(
        () => store.setValue('Int', 'flutter.i', 1),
        createFile: (name) {
          final real = Zone.root.run(() => File(name));
          return name.endsWith('.lock') ? _StuckLock(real) : real;
        },
      );
      expect(saved, isTrue);
      expect(jsonDecode(File(path).readAsStringSync()), {'flutter.i': 1});
    },
  );

  group('retryWhileBusy', () {
    /// Fails [failures] times with [code], then answers.
    Future<String> Function() failing(int failures, int code) {
      var left = failures;
      return () async => left-- > 0
          ? throw FileSystemException('step', 'file', OSError('os', code))
          : 'done';
    }

    test('waits out a file another program holds on Windows', () async {
      for (final code in [5, 32, 33]) {
        expect(
          await retryWhileBusy(failing(3, code), windows: true),
          'done',
          reason: '$code',
        );
      }
    });

    test('gives up after its limit', () {
      expect(
        retryWhileBusy(
          failing(1 << 30, 32),
          windows: true,
          limit: const Duration(milliseconds: 50),
        ),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('throws any other failure, and every one elsewhere, at once', () {
      expect(
        retryWhileBusy(failing(1, 3), windows: true),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        retryWhileBusy(failing(1, 32), windows: false),
        throwsA(isA<FileSystemException>()),
      );
    });
  });

  test('a folder that cannot be made stops the open', () async {
    await File(p.dirname(path)).writeAsString('a file, not a folder');
    expect(
      FileSharedPreferencesStore.open(path),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('a value JSON cannot hold reports false instead of throwing', () async {
    final store = await FileSharedPreferencesStore.open(path);
    expect(await store.setValue('Double', 'flutter.d', double.nan), isFalse);
  });

  test('a write that cannot reach the disk reports false', () async {
    final store = await FileSharedPreferencesStore.open(path);
    // A file where the store's folder should be, made after the open.
    await Directory(p.dirname(path)).delete(recursive: true);
    await File(p.dirname(path)).writeAsString('a file, not a folder');
    expect(await store.setValue('String', 'flutter.s', 'v'), isFalse);
  });

  test('values of a type it does not write are skipped on read', () async {
    await File(path).create(recursive: true);
    await File(path).writeAsString(
      jsonEncode({
        'flutter.ok': 'yes',
        'flutter.map': {'a': 1},
        'flutter.null': null,
        'flutter.mixed': ['a', 1],
      }),
    );
    final store = await FileSharedPreferencesStore.open(path);
    expect(await store.getAll(), {
      'flutter.ok': 'yes',
      'flutter.mixed': ['a'],
    });
  });
}
