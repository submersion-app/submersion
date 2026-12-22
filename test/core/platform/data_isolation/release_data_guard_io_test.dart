import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_seed_io.dart';
import 'package:submersion/core/platform/data_isolation/release_data_guard_io.dart';
import 'package:submersion/core/platform/data_isolation/release_library_guard.dart';

void main() {
  late Directory temp;
  late String home;
  late String documents;
  late String support;
  late String database;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('release_guard_');
    home = p.join(temp.path, 'home');
    documents = p.join(home, 'Documents');
    support = p.join(home, 'app-support');
    database = p.join(documents, 'Submersion', 'submersion.db');
    File(database).createSync(recursive: true);
    Directory(support).createSync();
  });
  tearDown(() => temp.deleteSync(recursive: true));

  void check(
    String root, {
    Map<String, String> environment = const {},
    String? releaseDatabase,
  }) => refuseReleaseData(
    isolation: DataIsolation(root),
    release: ReleaseLocations(
      support: support,
      documents: documents,
      database: releaseDatabase ?? database,
    ),
    environment: environment,
  );

  Matcher refuses(String mention) => throwsA(
    isA<DataIsolationException>().having(
      (e) => e.message,
      'message',
      contains(mention),
    ),
  );

  test('a folder of its own passes, beside or below the release data', () {
    check(p.join(temp.path, 'dev'));
    check('$support-dev');
    check(p.join(home, 'tmp', 'my-branch'));
  });

  test("a folder whose documents are the release app's is refused", () {
    // Where names ignore case, home/documents is home/Documents already. A
    // link does the same where they do not.
    final own = p.join(home, 'documents');
    if (!Directory(own).existsSync()) Link(own).createSync(documents);
    expect(() => check(home), refuses(kDataDirVariable));
  });

  test("the release app's support folder itself is refused", () {
    expect(() => check(support), refuses(support));
  });

  test("a folder that holds the release app's custom library is refused", () {
    final root = p.join(temp.path, 'dev');
    final custom = isolatedDatabasePath(DataIsolation(root));
    File(custom).createSync(recursive: true);
    expect(
      () => check(root, releaseDatabase: custom),
      refuses(kDataDirVariable),
    );
  });

  test('SUBMERSION_DB_PATH may not name the release library', () {
    final dev = p.join(temp.path, 'dev');
    final link = Link(p.join(temp.path, 'link.db'))..createSync(database);
    for (final named in [database, link.path]) {
      expect(
        () => check(dev, environment: {'SUBMERSION_DB_PATH': named}),
        refuses(kLiveDataVariable),
        reason: named,
      );
    }
    check(
      dev,
      environment: {'SUBMERSION_DB_PATH': p.join(temp.path, 'mine.db')},
    );
    check(dev, environment: const {'SUBMERSION_DB_PATH': ''});
  });

  group('a folder that is already in use', () {
    late DataIsolation isolation;
    setUp(() => isolation = DataIsolation(p.join(temp.path, 'projects')));

    void check([ReleaseLocations release = const ReleaseLocations()]) =>
        refuseForeignFolder(isolation: isolation, release: release);

    test('is refused when it holds a folder no isolated run made', () {
      // Startup clears old files out of temp, so these would be deleted.
      final thesis = File(p.join(isolation.tempPath, 'thesis.txt'))
        ..createSync(recursive: true);
      expect(
        check,
        throwsA(
          isA<DataIsolationException>().having(
            (e) => e.message,
            'message',
            allOf(contains(isolation.tempPath), contains(kDataDirVariable)),
          ),
        ),
      );
      expect(thesis.existsSync(), isTrue);
    });

    test('passes when it is new, or holds only other files', () {
      check();
      File(p.join(isolation.root, 'src', 'a.txt')).createSync(recursive: true);
      check();
    });

    test('passes when an isolated run made it', () {
      // The preferences file is the first thing one writes, and a broken one
      // is moved aside.
      Directory(isolation.tempPath).createSync(recursive: true);
      final prefs = File(isolation.sharedPreferencesPath)..createSync();
      check();
      prefs.renameSync('${isolation.sharedPreferencesPath}.broken');
      check();
    });

    test('passes in the default folder, which only dev runs make', () {
      // Deleting just its preferences is a way to start over.
      final support = p.join(temp.path, 'submersion');
      isolation = DataIsolation(devDefaultDataRoot(support));
      Directory(isolation.tempPath).createSync(recursive: true);
      check(ReleaseLocations(support: support));
      expect(check, throwsA(isA<DataIsolationException>()));
    });
  });

  group("the release app's library", () {
    late DataIsolation isolation;
    setUp(() {
      isolation = DataIsolation(p.join(temp.path, 'dev'));
      final previous = releaseLibraries;
      addTearDown(() => setReleaseLibraries(previous));
    });

    test('is the one its own preferences name', () {
      expect(releaseLibrariesOf(ReleaseLocations(database: database), {}), [
        database,
      ]);
      expect(releaseLibrariesOf(const ReleaseLocations(), {}), isEmpty);
    });

    test('is also the GitHub Releases one for a sandboxed build, which '
        'cannot read its preferences', () {
      final realHome = p.join('/Users', 'me');
      expect(
        releaseLibrariesOf(ReleaseLocations(database: database), {
          'HOME': p.join(
            realHome,
            'Library',
            'Containers',
            'app.submersion',
            'Data',
          ),
          kSandboxContainerVariable: 'app.submersion',
        }),
        [
          database,
          p.join(realHome, 'Documents', 'Submersion', 'submersion.db'),
        ],
      );
    }, skip: Platform.isWindows ? 'macOS paths' : null);

    test('is refused under any spelling, with a way to a copy', () {
      setReleaseLibraries([database]);
      final link = p.join(temp.path, 'linked');
      Link(link).createSync(p.dirname(database));
      for (final folder in [p.dirname(database), link]) {
        expect(
          releaseLibraryRefusal(p.join(folder, 'submersion.db')),
          allOf(contains(database), contains(kSeedFromLiveVariable)),
          reason: folder,
        );
      }
      expect(
        releaseLibraryRefusal(p.join(temp.path, 'mine', 'submersion.db')),
        isNull,
      );
    });

    test('is refused where it would be, before the release app made it', () {
      File(database).deleteSync();
      setReleaseLibraries([database]);
      final link = p.join(temp.path, 'linked');
      Link(link).createSync(p.dirname(database));
      expect(releaseLibraryRefusal(p.join(link, 'submersion.db')), isNotNull);
    });

    test('refuses nothing in a run that is not isolated', () {
      setReleaseLibraries(const []);
      expect(releaseLibraryRefusal(database), isNull);
    });

    test('stops a start whose preferences already name it', () {
      setReleaseLibraries([database]);
      expect(
        () => refuseChosenReleaseLibrary(
          isolation: isolation,
          isolatedPrefs: {
            'flutter.db_storage_mode': 'customFolder',
            'flutter.db_custom_path': p.dirname(database),
          },
        ),
        refuses(kDataDirVariable),
      );
      refuseChosenReleaseLibrary(isolation: isolation, isolatedPrefs: const {});
    });
  });

  test('release locations nobody could name refuse nothing', () {
    refuseReleaseData(
      isolation: DataIsolation(home),
      release: const ReleaseLocations(),
      environment: {'SUBMERSION_DB_PATH': database},
    );
  });
}
