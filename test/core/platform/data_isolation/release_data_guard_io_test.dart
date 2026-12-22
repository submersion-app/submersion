import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_seed_io.dart';
import 'package:submersion/core/platform/data_isolation/release_data_guard_io.dart';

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

  test('release locations nobody could name refuse nothing', () {
    refuseReleaseData(
      isolation: DataIsolation(home),
      release: const ReleaseLocations(),
      environment: {'SUBMERSION_DB_PATH': database},
    );
  });
}
