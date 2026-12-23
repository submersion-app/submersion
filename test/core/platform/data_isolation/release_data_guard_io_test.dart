import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_seed_io.dart';
import 'package:submersion/core/platform/data_isolation/release_data_guard_io.dart';
import 'package:submersion/core/platform/data_isolation/release_library_guard.dart';

import '../../../helpers/silent_files.dart';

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

  const wait = Duration(milliseconds: 200);

  Future<void> check(
    String root, {
    Map<String, String> environment = const {},
    String? releaseDatabase,
    String? movedDatabase,
  }) => refuseReleaseData(
    isolation: DataIsolation(root),
    release: ReleaseLocations(
      support: support,
      documents: documents,
      database: releaseDatabase ?? database,
      movedDatabase: movedDatabase,
    ),
    environment: environment,
    timeout: wait,
  );

  Matcher refuses(String mention) => throwsA(
    isA<DataIsolationException>().having(
      (e) => e.message,
      'message',
      contains(mention),
    ),
  );

  test(
    'a folder of its own passes, beside or below the release data',
    () async {
      await check(p.join(temp.path, 'dev'));
      await check('$support-dev');
      await check(p.join(home, 'tmp', 'my-branch'));
    },
  );

  test("the release app's library on a share that does not answer does not "
      'hold up the start', () async {
    final root = p.join(temp.path, 'dev');
    File(isolatedDatabasePath(DataIsolation(root))).createSync(recursive: true);
    final share = p.join(temp.path, 'nas');
    await withSilentFiles(
      (path) => p.isWithin(share, path),
      () => check(root, releaseDatabase: p.join(share, 'submersion.db')),
    );
  });

  test('a data folder that does not answer stops the start', () async {
    final root = p.join(temp.path, 'nas');
    await expectLater(
      withSilentFiles((path) => p.isWithin(root, path), () => check(root)),
      refuses('did not answer in time'),
    );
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

  test('SUBMERSION_DB_PATH may not name the release library', () async {
    final dev = p.join(temp.path, 'dev');
    final link = Link(p.join(temp.path, 'link.db'))..createSync(database);
    for (final named in [database, link.path]) {
      await expectLater(
        check(dev, environment: {'SUBMERSION_DB_PATH': named}),
        refuses(kLiveDataVariable),
        reason: named,
      );
    }
    final moved = p.join(temp.path, 'moved', 'submersion.db');
    await expectLater(
      check(
        dev,
        environment: {'SUBMERSION_DB_PATH': moved},
        movedDatabase: moved,
      ),
      refuses(moved),
    );
    await check(
      dev,
      environment: {'SUBMERSION_DB_PATH': p.join(temp.path, 'mine.db')},
    );
    await check(dev, environment: const {'SUBMERSION_DB_PATH': ''});
  });

  test('SUBMERSION_DB_PATH on a share that does not answer stops the '
      'start', () async {
    final named = p.join(temp.path, 'nas', 'mine.db');
    await expectLater(
      withSilentFiles(
        (path) => path == named,
        () => check(
          p.join(temp.path, 'dev'),
          environment: {'SUBMERSION_DB_PATH': named},
        ),
      ),
      refuses('SUBMERSION_DB_PATH names $named'),
    );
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

    List<String> pathsOf(ReleaseLocations release) => [
      for (final library in releaseLibrariesOf(release, {})) library.path,
    ];

    test('is the one its own preferences name', () {
      expect(pathsOf(ReleaseLocations(database: database)), [database]);
      expect(pathsOf(const ReleaseLocations()), isEmpty);
    });

    test('is also the one in its custom folder after a move', () {
      final moved = p.join(temp.path, 'moved', 'submersion.db');
      expect(
        pathsOf(ReleaseLocations(database: database, movedDatabase: moved)),
        [database, moved],
      );
      expect(
        pathsOf(ReleaseLocations(database: database, movedDatabase: database)),
        [database],
      );
    });

    test('is also the GitHub Releases one for a sandboxed build, which '
        'cannot read its preferences', () async {
      final realHome = p.join('/Users', 'me');
      final libraries =
          releaseLibrariesOf(ReleaseLocations(database: database), {
            'HOME': p.join(
              realHome,
              'Library',
              'Containers',
              'app.submersion',
              'Data',
            ),
            kSandboxContainerVariable: 'app.submersion',
          });
      final github = p.join(
        realHome,
        'Documents',
        'Submersion',
        'submersion.db',
      );
      expect(
        [for (final library in libraries) library.path],
        [database, github],
      );

      // The switches find only the container's library, so for this one the
      // way to a copy is by hand.
      setReleaseLibraries(libraries);
      expect(
        await releaseLibraryRefusal(github),
        allOf(
          contains(github),
          contains('~/Library/Containers/app.submersion/Data/tmp'),
          contains('submersion.db-wal'),
          contains(kDataDirVariable),
          isNot(contains('$kSeedFromLiveVariable=1')),
          isNot(contains(kLiveDataVariable)),
        ),
      );
    }, skip: Platform.isWindows ? 'macOS paths' : null);

    test('is refused under any spelling, with a way to a copy', () async {
      setReleaseLibraries([ReleaseLibrary(database)]);
      final link = p.join(temp.path, 'linked');
      Link(link).createSync(p.dirname(database));
      for (final folder in [p.dirname(database), link]) {
        expect(
          await releaseLibraryRefusal(p.join(folder, 'submersion.db')),
          allOf(
            contains(database),
            contains(kSeedFromLiveVariable),
            // The folder of the run that says so has a library by now, and a
            // copy is only made where there is none.
            contains(kDataDirVariable),
          ),
          reason: folder,
        );
      }
      expect(
        await releaseLibraryRefusal(p.join(temp.path, 'mine', 'submersion.db')),
        isNull,
      );
    });

    test('is refused where it would be, before the release app made '
        'it', () async {
      File(database).deleteSync();
      setReleaseLibraries([ReleaseLibrary(database)]);
      final link = p.join(temp.path, 'linked');
      Link(link).createSync(p.dirname(database));
      expect(
        await releaseLibraryRefusal(p.join(link, 'submersion.db')),
        isNotNull,
      );
    });

    test('may be behind a folder that does not answer, so that one is '
        'refused too', () async {
      setReleaseLibraries([ReleaseLibrary(database)]);
      final share = p.join(temp.path, 'nas');
      final refusal = await withSilentFiles(
        (path) => path == share || p.isWithin(share, path),
        () => releaseLibraryRefusal(
          p.join(share, 'submersion.db'),
          timeout: wait,
        ),
      );
      expect(refusal, contains('did not answer in time'));
    });

    test('is looked up again for every check, as the release app can move '
        'it', () async {
      final moved = p.join(temp.path, 'Dives', 'submersion.db');
      var now = Future.value([ReleaseLibrary(database)]);
      setReleaseLibraries([ReleaseLibrary(database)], lookUpAgain: () => now);
      expect(await releaseLibraryRefusal(moved), isNull);

      now = Future.value([ReleaseLibrary(moved)]);
      expect(await releaseLibraryRefusal(moved), contains(moved));

      // The last one known stands in when the look-up fails.
      now = Future.error(const FormatException('half-written'));
      expect(await releaseLibraryRefusal(moved), contains(moved));
    });

    test('refuses nothing in a run that is not isolated', () async {
      setReleaseLibraries(const []);
      expect(await releaseLibraryRefusal(database), isNull);
    });

    test('stops a start whose preferences already name it, or a folder that '
        'does not answer', () async {
      setReleaseLibraries([ReleaseLibrary(database)]);
      final share = p.join(temp.path, 'nas');
      Future<void> start(String folder) => withSilentFiles(
        (path) => path == share || p.isWithin(share, path),
        () => refuseChosenReleaseLibrary(
          isolation: isolation,
          isolatedPrefs: {
            'flutter.db_storage_mode': 'customFolder',
            'flutter.db_custom_path': folder,
          },
          timeout: wait,
        ),
      );

      for (final (folder, reason) in [
        (p.dirname(database), "the release app's own library"),
        (share, 'did not answer in time'),
      ]) {
        await expectLater(
          start(folder),
          throwsA(
            isA<DataIsolationException>().having(
              (e) => e.message,
              'message',
              allOf(
                contains(reason),
                contains(kDataDirVariable),
                // What puts it right, not a copy this start never reaches.
                contains('flutter.db_storage_mode'),
                contains(isolation.sharedPreferencesPath),
                isNot(contains(kSeedFromLiveVariable)),
              ),
            ),
          ),
        );
      }
      await start(p.join(temp.path, 'mine'));
      await refuseChosenReleaseLibrary(
        isolation: isolation,
        isolatedPrefs: const {},
      );
    });
  });

  test("stops a start whose own macOS bookmark leads to the release app's "
      'library, or does not answer', () async {
    final previous = releaseLibraries;
    addTearDown(() => setReleaseLibraries(previous));
    setReleaseLibraries([ReleaseLibrary(database)]);
    Future<void> start(Future<String?> Function() folder) =>
        refuseChosenReleaseLibrary(
          isolation: DataIsolation(p.join(temp.path, 'dev')),
          isolatedPrefs: {
            'flutter.db_storage_mode': 'customFolder',
            'flutter.db_custom_path': p.join(temp.path, 'before-the-move'),
            'flutter.db_security_bookmark': base64Encode([1, 2, 3]),
          },
          locateBookmark: (bookmark) {
            expect(bookmark, [1, 2, 3]);
            return folder();
          },
          timeout: wait,
        );

    await expectLater(
      start(() async => p.dirname(database)),
      refuses("$database, which is the release app's own library"),
    );
    await expectLater(
      start(() => Completer<String?>().future),
      refuses('did not answer in time'),
    );
    await start(() async => p.join(temp.path, 'mine'));
    await start(() async => null);
  });

  test('release locations nobody could name refuse nothing', () async {
    await refuseReleaseData(
      isolation: DataIsolation(home),
      release: const ReleaseLocations(),
      environment: {'SUBMERSION_DB_PATH': database},
    );
  });
}
