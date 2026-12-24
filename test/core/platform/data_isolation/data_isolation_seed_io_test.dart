import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:submersion/core/platform/data_isolation/copy_lock_io.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_seed_io.dart';
import 'package:submersion/core/platform/sqlite/raw_sqlite.dart';

import '../../../helpers/dart_process.dart';
import '../../../helpers/silent_files.dart';

const _freshIdentity = 'flutter.sync_fresh_identity_pending';

/// Keeps nothing, as a store whose folder cannot be written.
class _UnwritableStore extends InMemorySharedPreferencesStore {
  _UnwritableStore() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

/// A plain library with one dive in it.
void _writeLibrary(String path, {String site = 'Blue Hole'}) {
  Directory(p.dirname(path)).createSync(recursive: true);
  final db = RawSqlite.open(path);
  db
    ..execute('CREATE TABLE dives (site TEXT)')
    ..execute('INSERT INTO dives VALUES (?)', [site])
    ..close();
}

String _siteIn(String path) {
  final db = RawSqlite.open(path);
  try {
    return db.select('SELECT site FROM dives').single['site'] as String;
  } finally {
    db.close();
  }
}

void main() {
  late Directory temp;
  late DataIsolation isolation;
  late String releaseDocuments;
  late SharedPreferencesStorePlatform isolatedPrefs;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('seed_test');
    isolation = DataIsolation(p.join(temp.path, 'dev'));
    isolatedPrefs = InMemorySharedPreferencesStore.empty();
    releaseDocuments = p.join(temp.path, 'release-documents');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Future<String?> seed(
    String value, {
    Map<String, String> environment = const {},
    Map<String, Object> releasePrefs = const {},
    String? documents,
    Future<String?> Function(List<int>)? openBookmark,
    Future<void> Function()? closeBookmark,
    Future<String?> Function(List<int>)? locateBookmark,
    Duration copyWait = const Duration(minutes: 1),
    Duration timeout = const Duration(seconds: 10),
  }) => seedLibrary(
    seed: value,
    isolation: isolation,
    isolatedPrefs: isolatedPrefs,
    environment: environment,
    releasePrefs: () async => releasePrefs,
    releaseDocuments: () async => documents ?? releaseDocuments,
    openBookmark: openBookmark,
    closeBookmark: closeBookmark,
    locateBookmark: locateBookmark,
    copyWait: copyWait,
    timeout: timeout,
  );

  test('1 copies the release library from its documents folder', () async {
    _writeLibrary(p.join(releaseDocuments, 'Submersion', 'submersion.db'));
    final note = await seed('1');
    final target = isolatedDatabasePath(isolation);
    expect(_siteIn(target), 'Blue Hole');
    expect(note, contains(target));
    expect(await isolatedPrefs.getAll(), {_freshIdentity: true});
    expect(File('$target.partial').existsSync(), isFalse);
  });

  test('a custom folder is copied from, opened through its bookmark', () async {
    final custom = p.join(temp.path, 'custom');
    _writeLibrary(p.join(custom, 'submersion.db'), site: 'Cenote');
    final calls = <String>[];
    await seed(
      'true',
      releasePrefs: {
        'flutter.db_storage_mode': 'customFolder',
        'flutter.db_custom_path': custom,
        'flutter.db_security_bookmark': base64Encode([1, 2, 3]),
      },
      openBookmark: (bookmark) async {
        calls.add('open $bookmark');
        return custom;
      },
      closeBookmark: () async => calls.add('close'),
    );
    expect(_siteIn(isolatedDatabasePath(isolation)), 'Cenote');
    expect(calls, ['open [1, 2, 3]', 'close']);
  });

  test('a path copies that database file', () async {
    final source = p.join(temp.path, 'elsewhere', 'mine.db');
    _writeLibrary(source, site: 'Wreck');
    await seed(source);
    expect(_siteIn(isolatedDatabasePath(isolation)), 'Wreck');
    expect(await isolatedPrefs.getAll(), {_freshIdentity: true});
  });

  group('while another dev run copies into the folder', () {
    late DartProcess other;

    setUp(() async {
      other = await DartProcess.start(
        temp,
        '''
import 'dart:io';
void main(List<String> args) {
  final lock = File(args.single)..createSync(recursive: true);
  lock.openSync(mode: FileMode.append).lockSync();
  print('copying');
  stdin.readLineSync();
}
''',
        [seedLockPath(isolation)],
      );
      expect(await other.nextLine(), 'copying');
      _writeLibrary(p.join(releaseDocuments, 'Submersion', 'submersion.db'));
    });
    tearDown(() => other.stop());

    test('waits for it and keeps the library it made', () async {
      final target = isolatedDatabasePath(isolation);
      final note = seed('1');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(Directory(p.dirname(target)).existsSync(), isFalse);

      _writeLibrary(target, site: 'Theirs');
      await other.stop();
      expect(await note, contains('exists'));
      expect(_siteIn(target), 'Theirs');
      // The other run asked for the identity, and may have it by now.
      expect(await isolatedPrefs.getAll(), isEmpty);
    });

    test('a run that is not to copy waits as well', () async {
      var done = false;
      final note = seed('0').whenComplete(() => done = true);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(done, isFalse);

      await other.stop();
      expect(await note, isNull);
      expect(File(isolatedDatabasePath(isolation)).existsSync(), isFalse);
    });

    test('says so when that takes too long', () async {
      await expectLater(
        seed('1', copyWait: const Duration(milliseconds: 200)),
        throwsA(
          isA<DataIsolationException>().having(
            (e) => e.message,
            'message',
            contains('Another dev run'),
          ),
        ),
      );
      expect(File(isolatedDatabasePath(isolation)).existsSync(), isFalse);
    });
  });

  test('a library that another run made in the meantime is kept', () async {
    // A run without the switch does not copy, so it can make its own at any
    // time; a copy put in its place would open with that one's WAL.
    final target = isolatedDatabasePath(isolation);
    final source = p.join(releaseDocuments, 'Submersion', 'submersion.db');
    _writeLibrary(source);
    File('$target-wal')
      ..createSync(recursive: true)
      ..writeAsStringSync('stale');
    final note = await seedLibrary(
      seed: '1',
      isolation: isolation,
      isolatedPrefs: isolatedPrefs,
      environment: const {},
      releasePrefs: () async {
        _writeLibrary(target, site: 'Theirs');
        File('$target-wal').writeAsStringSync('theirs');
        return const {};
      },
      releaseDocuments: () async => releaseDocuments,
    );
    expect(note, contains('exists'));
    expect(File('$target-wal').readAsStringSync(), 'theirs');
    File('$target-wal').deleteSync();
    expect(_siteIn(target), 'Theirs');
    expect(File('$target.partial').existsSync(), isFalse);
    expect(await isolatedPrefs.getAll(), isEmpty);
  });

  test('a folder whose file system has no locks still gets a copy', () async {
    _writeLibrary(p.join(releaseDocuments, 'Submersion', 'submersion.db'));
    await withoutFileLocks(
      seedLockPath(isolation),
      () => seed('1', copyWait: const Duration(milliseconds: 200)),
    );
    expect(_siteIn(isolatedDatabasePath(isolation)), 'Blue Hole');
  });

  test('a run that is not to copy leaves nothing behind', () async {
    expect(await seed('0'), isNull);
    expect(Directory(isolation.root).existsSync(), isFalse);
  });

  group('a library on a share that does not answer', () {
    const wait = Duration(milliseconds: 200);
    late String share;
    late Map<String, Object> releasePrefs;

    setUp(() {
      share = p.join(temp.path, 'nas');
      releasePrefs = {
        'flutter.db_storage_mode': 'customFolder',
        'flutter.db_custom_path': share,
      };
    });

    Matcher saysSo(String path) => throwsA(
      isA<DataIsolationException>().having(
        (e) => e.message,
        'message',
        allOf(contains(path), contains('did not answer in time')),
      ),
    );

    test('stops the start, however it is named', () async {
      final library = p.join(share, 'submersion.db');
      for (final value in ['1', library]) {
        await expectLater(
          withSilentFiles(
            (path) => p.isWithin(share, path),
            () => seed(value, releasePrefs: releasePrefs, timeout: wait),
          ),
          saysSo(library),
          reason: value,
        );
      }
      expect(await isolatedPrefs.getAll(), isEmpty);
    });

    test('is not opened through its bookmark, which would hold up the '
        'app', () async {
      var opened = false;
      await expectLater(
        seed(
          '1',
          releasePrefs: {
            ...releasePrefs,
            'flutter.db_security_bookmark': base64Encode([1, 2, 3]),
          },
          locateBookmark: (_) => Completer<String?>().future,
          openBookmark: (_) async {
            opened = true;
            return share;
          },
          timeout: wait,
        ),
        saysSo(share),
      );
      expect(opened, isFalse);
    });
  });

  test('an existing dev library is never replaced', () async {
    final target = isolatedDatabasePath(isolation);
    _writeLibrary(target, site: 'Dev work');
    _writeLibrary(p.join(releaseDocuments, 'Submersion', 'submersion.db'));
    final note = await seed('1');
    expect(_siteIn(target), 'Dev work');
    expect(note, contains('exists'));
    expect(await isolatedPrefs.getAll(), isEmpty);
  });

  test('a moved custom folder is found through its bookmark', () async {
    final moved = p.join(temp.path, 'moved');
    _writeLibrary(p.join(moved, 'submersion.db'), site: 'Moved');
    await seed(
      '1',
      releasePrefs: {
        'flutter.db_storage_mode': 'customFolder',
        'flutter.db_custom_path': p.join(temp.path, 'old-name'),
        'flutter.db_security_bookmark': base64Encode([1]),
      },
      openBookmark: (_) async => moved,
      closeBookmark: () async {},
    );
    expect(_siteIn(isolatedDatabasePath(isolation)), 'Moved');
  });

  test('a bookmark that will not open stops startup and says so', () {
    expect(
      seed(
        '1',
        releasePrefs: {
          'flutter.db_storage_mode': 'customFolder',
          'flutter.db_custom_path': p.join(temp.path, 'custom'),
          'flutter.db_security_bookmark': base64Encode([1]),
        },
        openBookmark: (_) async => null,
      ),
      throwsA(
        isA<DataIsolationException>().having(
          (e) => e.message,
          'message',
          contains('bookmark'),
        ),
      ),
    );
  });

  test("a deleted library's leftovers are cleared before the copy", () async {
    _writeLibrary(p.join(releaseDocuments, 'Submersion', 'submersion.db'));
    final target = isolatedDatabasePath(isolation);
    Directory(p.dirname(target)).createSync(recursive: true);
    for (final leftover in ['-wal', '-shm', '-journal']) {
      File('$target$leftover').writeAsStringSync('stale');
    }
    File(p.join(p.dirname(target), 'submersion.keys')).writeAsStringSync('k');

    await seed('1');

    // Checked before opening the copy, which could make its own.
    for (final leftover in ['-wal', '-shm', '-journal']) {
      expect(File('$target$leftover').existsSync(), isFalse, reason: leftover);
    }
    expect(
      File(p.join(p.dirname(target), 'submersion.keys')).existsSync(),
      isFalse,
    );
    expect(_siteIn(target), 'Blue Hole');
  });

  test('a named file that does not exist says so', () {
    expect(
      seed(p.join(temp.path, 'typo.db')),
      throwsA(
        isA<DataIsolationException>().having(
          (e) => e.message,
          'message',
          allOf(contains('typo.db'), contains('does not exist')),
        ),
      ),
    );
  });

  test('a leading ~ in a named file is the home folder', () async {
    final home = p.join(temp.path, 'home');
    _writeLibrary(p.join(home, 'mine.db'), site: 'Home');
    await seed('~/mine.db', environment: {'HOME': home});
    expect(_siteIn(isolatedDatabasePath(isolation)), 'Home');
  });

  test('a blank but set SUBMERSION_DB_PATH skips the copy, as the app '
      'reads it', () async {
    final note = await seed('1', environment: {'SUBMERSION_DB_PATH': ' '});
    expect(note, contains('SUBMERSION_DB_PATH'));
  });

  test('SUBMERSION_DB_PATH skips the copy', () async {
    final note = await seed(
      '1',
      environment: {'SUBMERSION_DB_PATH': p.join(temp.path, 'x.db')},
    );
    expect(note, contains('SUBMERSION_DB_PATH'));
    expect(File(isolatedDatabasePath(isolation)).existsSync(), isFalse);
  });

  test('a missing library stops startup with a way forward', () {
    expect(
      seed('1'),
      throwsA(
        isA<DataIsolationException>().having(
          (e) => e.message,
          'message',
          contains(kSeedFromLiveVariable),
        ),
      ),
    );
  });

  test('a missing documents folder stops startup', () {
    expect(
      seedLibrary(
        seed: '1',
        isolation: isolation,
        isolatedPrefs: isolatedPrefs,
        environment: const {},
        releasePrefs: () async => const {},
        releaseDocuments: () async => null,
      ),
      throwsA(isA<DataIsolationException>()),
    );
  });

  test('an encrypted library is copied as is, with its key file', () async {
    final source = p.join(releaseDocuments, 'Submersion', 'submersion.db');
    Directory(p.dirname(source)).createSync(recursive: true);
    File(source).writeAsBytesSync(List.filled(4096, 7));
    File('$source-wal').writeAsStringSync('wal');
    File('$source-journal').writeAsStringSync('journal');
    File(p.join(p.dirname(source), 'submersion.keys')).writeAsStringSync('k');

    await seed('1');

    final target = isolatedDatabasePath(isolation);
    expect(File(target).readAsBytesSync(), List.filled(4096, 7));
    expect(File('$target-wal').readAsStringSync(), 'wal');
    expect(File('$target-journal').readAsStringSync(), 'journal');
    expect(
      File(p.join(p.dirname(target), 'submersion.keys')).readAsStringSync(),
      'k',
    );
  });

  test('nothing is copied when the identity note cannot be saved', () async {
    _writeLibrary(p.join(releaseDocuments, 'Submersion', 'submersion.db'));
    isolatedPrefs = _UnwritableStore();
    await expectLater(seed('1'), throwsA(isA<DataIsolationException>()));
    expect(File(isolatedDatabasePath(isolation)).existsSync(), isFalse);
  });

  test('an unreadable library that is not known to be encrypted is never '
      'copied file by file', () async {
    final source = p.join(releaseDocuments, 'Submersion', 'submersion.db');
    Directory(p.dirname(source)).createSync(recursive: true);
    final keys = File(p.join(p.dirname(source), 'submersion.keys'));
    final damaged = [
      ...ascii.encode('SQLite format 3'),
      0,
      ...List.filled(4080, 7),
    ];
    // A plain header over garbage beside a key file, then garbage alone.
    for (final (bytes, withKeys) in [
      (damaged, true),
      (List.filled(4096, 7), false),
    ]) {
      File(source).writeAsBytesSync(bytes);
      withKeys ? keys.writeAsStringSync('k') : keys.deleteSync();
      await expectLater(
        seed('1'),
        throwsA(
          isA<DataIsolationException>().having(
            (e) => e.message,
            'message',
            contains('Could not copy'),
          ),
        ),
      );
      final target = isolatedDatabasePath(isolation);
      expect(File(target).existsSync(), isFalse);
      expect(File('$target.partial').existsSync(), isFalse);
      // No copy, so no library that needs an identity of its own.
      expect(await isolatedPrefs.getAll(), isEmpty);
    }
  });

  test('a library a crash left half-written is recovered and copied', () async {
    final source = p.join(releaseDocuments, 'Submersion', 'submersion.db');
    Directory(p.dirname(source)).createSync(recursive: true);
    // The files as they are in the middle of a change: with nobody holding
    // the database, the journal beside it is a crash's.
    final live = p.join(temp.path, 'live.db');
    final db = RawSqlite.open(live)
      ..execute('PRAGMA journal_mode = DELETE')
      ..execute('CREATE TABLE dives (site TEXT)')
      ..execute("INSERT INTO dives VALUES ('Blue Hole')")
      ..execute('CREATE TABLE filler (data BLOB)')
      ..execute('PRAGMA cache_size = 2')
      ..execute('BEGIN')
      ..execute("UPDATE dives SET site = 'Half done'")
      ..execute(
        'WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n '
        'WHERE i < 500) INSERT INTO filler SELECT randomblob(2000) FROM n',
      );
    File(live).copySync(source);
    File('$live-journal').copySync('$source-journal');
    db
      ..execute('ROLLBACK')
      ..close();

    await seed('1');
    expect(_siteIn(isolatedDatabasePath(isolation)), 'Blue Hole');
  });

  test('a library that cannot be read says so and changes nothing', () async {
    final source = p.join(temp.path, 'locked.db');
    _writeLibrary(source);
    Process.runSync('chmod', ['000', source]);
    await expectLater(
      seed(source),
      throwsA(
        isA<DataIsolationException>().having(
          (e) => e.message,
          'message',
          contains('Could not read $source'),
        ),
      ),
    );
    expect(await isolatedPrefs.getAll(), isEmpty);
  }, skip: Platform.isWindows ? 'needs POSIX file permissions' : null);

  test('a sandboxed build says which library it cannot reach', () async {
    const sandboxed = {kSandboxContainerVariable: 'app.submersion'};
    await expectLater(
      seed('1', environment: sandboxed),
      throwsA(
        isA<DataIsolationException>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('GitHub Releases'),
            // After a crash the newest changes are only in these.
            contains('submersion.db-wal'),
            contains('submersion.db-journal'),
          ),
        ),
      ),
    );
    // The one it finds in its container may be an earlier dev build's.
    _writeLibrary(p.join(releaseDocuments, 'Submersion', 'submersion.db'));
    expect(
      await seed('1', environment: sandboxed),
      contains('GitHub Releases'),
    );
  });

  group('releaseFolderBookmark', () {
    test('is null for the default folder or a broken value', () {
      expect(releaseFolderBookmark(const {}), isNull);
      expect(
        releaseFolderBookmark(const {
          'flutter.db_storage_mode': 'customFolder',
          'flutter.db_security_bookmark': '%%%',
        }),
        isNull,
      );
    });
  });
}
