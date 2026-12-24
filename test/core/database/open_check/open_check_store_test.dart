import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/open_check_store.dart';

import '../../../helpers/test_database.dart';

void main() {
  test('an empty table reads as no stamp and nothing owed', () async {
    final db = createTestDatabase();
    addTearDown(db.close);
    await db.customStatement('DELETE FROM open_check');

    expect(await OpenCheckStore.read(db), (stamp: null, repairsOwed: false));
  });

  test('the stamp and the owed mark do not overwrite each other', () async {
    final db = createTestDatabase();
    addTearDown(db.close);
    await db.customStatement('DELETE FROM open_check');

    await OpenCheckStore.setRepairsOwed(db, true);
    await OpenCheckStore.saveStamp(db, 'abc');
    expect(await OpenCheckStore.read(db), (stamp: 'abc', repairsOwed: true));

    await OpenCheckStore.setRepairsOwed(db, false);
    expect(await OpenCheckStore.read(db), (stamp: 'abc', repairsOwed: false));

    await OpenCheckStore.setRepairsOwed(db, true);
    await OpenCheckStore.clearStamp(db);
    expect(await OpenCheckStore.read(db), (stamp: null, repairsOwed: true));
  });

  test('what was stored survives closing the file', () async {
    final dir = Directory.systemTemp.createTempSync('open_check');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'library.db'));
    AppDatabase open() =>
        AppDatabase(NativeDatabase(file, setup: registerAppSqlFunctions));

    final first = open();
    final stamp = openStampFor(first);
    await OpenCheckStore.saveStamp(first, stamp);
    await first.close();

    final second = open();
    addTearDown(second.close);
    expect((await OpenCheckStore.read(second)).stamp, stamp);
  });

  test('the stamp is stable for one build and differs for another', () {
    final db = createTestDatabase();
    addTearDown(db.close);

    final stamp = openStampFor(db, buildDate: '2026-12-22');
    expect(openStampFor(db, buildDate: '2026-12-22'), stamp);
    expect(openStampFor(db, buildDate: '2026-12-23'), isNot(stamp));
    expect(openStampFor(db, buildDate: ''), isNot(stamp));
  });
}
