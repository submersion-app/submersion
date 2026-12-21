import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_seed_io.dart';
import 'package:submersion/core/platform/sqlite/raw_sqlite.dart';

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

  Future<String> seed(
    String value, {
    Map<String, String> environment = const {},
    Map<String, Object> releasePrefs = const {},
    String? documents,
    Future<String?> Function(List<int>)? openBookmark,
    Future<void> Function()? closeBookmark,
  }) => seedLibrary(
    seed: value,
    isolation: isolation,
    isolatedPrefs: isolatedPrefs,
    environment: environment,
    releasePrefs: () async => releasePrefs,
    releaseDocuments: () async => documents ?? releaseDocuments,
    openBookmark: openBookmark,
    closeBookmark: closeBookmark,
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
    }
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
