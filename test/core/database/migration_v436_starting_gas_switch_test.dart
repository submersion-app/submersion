import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/starting_gas_switch_repair.dart';

/// v436, issue #5582: a file import stored the gas a dive starts on as a
/// switch at its first sample, so a single-gas dive from Subsurface showed a
/// switch marker at its start. The starting gas is not a switch; those rows
/// are removed where nothing else names the start.
void main() {
  Future<void> insertDive(
    AppDatabase db,
    String id, {
    String diveMode = 'oc',
    bool edited = false,
  }) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diveDateTime: 0,
          diveMode: Value(diveMode),
          gasSwitchesEdited: Value(edited),
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  Future<void> insertTank(
    AppDatabase db,
    String id, {
    required String diveId,
    int order = 0,
    String role = 'backGas',
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion.insert(
          id: id,
          diveId: diveId,
          tankOrder: Value(order),
          tankRole: Value(role),
        ),
      );

  Future<void> insertSwitch(
    AppDatabase db,
    String id, {
    required String diveId,
    required String tankId,
    required int at,
  }) => db
      .into(db.gasSwitches)
      .insert(
        GasSwitchesCompanion.insert(
          id: id,
          diveId: diveId,
          tankId: tankId,
          timestamp: at,
          createdAt: 0,
        ),
      );

  Future<void> insertSeries(
    AppDatabase db,
    String id, {
    required String diveId,
    required int start,
    bool primary = true,
  }) => db
      .into(db.diveProfileSeries)
      .insert(
        DiveProfileSeriesCompanion.insert(
          id: id,
          diveId: diveId,
          isPrimary: Value(primary),
          sampleCount: 2,
          startTimestamp: start,
          endTimestamp: 2400,
          maxDepth: 18,
          firstDepth: 1,
          lastDepth: 0,
          codecVersion: 1,
          samples: Uint8List(0),
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  Future<Set<String>> switchIds(AppDatabase db) async => {
    for (final row in await db.select(db.gasSwitches).get()) row.id,
  };

  group('removeRedundantStartingGasSwitches', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    });

    tearDown(() => db.close());

    test('removes the starting switch of a single-gas dive', () async {
      await insertDive(db, 'dive');
      await insertTank(db, 'air', diveId: 'dive');
      await insertSeries(db, 'series', diveId: 'dive', start: 10);
      await insertSwitch(db, 'start', diveId: 'dive', tankId: 'air', at: 10);

      expect(await removeRedundantStartingGasSwitches(db), 1);
      expect(await switchIds(db), isEmpty);
    });

    test('keeps the mid-dive switches of a multi-gas dive', () async {
      await insertDive(db, 'dive');
      await insertTank(db, 'back', diveId: 'dive');
      await insertTank(db, 'deco', diveId: 'dive', order: 1, role: 'deco');
      await insertSeries(db, 'series', diveId: 'dive', start: 10);
      await insertSwitch(db, 'start', diveId: 'dive', tankId: 'back', at: 10);
      await insertSwitch(db, 'deco', diveId: 'dive', tankId: 'deco', at: 1800);

      expect(await removeRedundantStartingGasSwitches(db), 1);
      expect(await switchIds(db), {'deco'});
    });

    test('keeps a start on a cylinder the dive would not start on '
        'without it', () async {
      await insertDive(db, 'dive');
      await insertTank(db, 'back', diveId: 'dive');
      await insertTank(db, 'stage', diveId: 'dive', order: 1, role: 'stage');
      await insertSwitch(db, 'start', diveId: 'dive', tankId: 'stage', at: 0);

      expect(await removeRedundantStartingGasSwitches(db), 0);
      expect(await switchIds(db), {'start'});
    });

    test('keeps every switch of a dive the diver edited', () async {
      await insertDive(db, 'dive', edited: true);
      await insertTank(db, 'air', diveId: 'dive');
      await insertSwitch(db, 'start', diveId: 'dive', tankId: 'air', at: 0);

      expect(await removeRedundantStartingGasSwitches(db), 0);
      expect(await switchIds(db), {'start'});
    });

    test('reads the start window from the primary series', () async {
      await insertDive(db, 'dive');
      await insertTank(db, 'air', diveId: 'dive');
      // A secondary computer that started earlier does not move the window.
      await insertSeries(db, 'other', diveId: 'dive', start: 0, primary: false);
      await insertSeries(db, 'series', diveId: 'dive', start: 40);
      await insertSwitch(db, 'start', diveId: 'dive', tankId: 'air', at: 90);

      expect(await removeRedundantStartingGasSwitches(db), 1);
    });

    test('a switch past the start window stays', () async {
      await insertDive(db, 'dive');
      await insertTank(db, 'air', diveId: 'dive');
      await insertSeries(db, 'series', diveId: 'dive', start: 10);
      await insertSwitch(db, 'late', diveId: 'dive', tankId: 'air', at: 71);

      expect(await removeRedundantStartingGasSwitches(db), 0);
    });

    test('on the loop the diluent is the start', () async {
      await insertDive(db, 'dive', diveMode: 'ccr');
      await insertTank(db, 'bailout', diveId: 'dive', role: 'bailout');
      await insertTank(db, 'dil', diveId: 'dive', order: 1, role: 'diluent');
      await insertSwitch(db, 'start', diveId: 'dive', tankId: 'dil', at: 0);

      expect(await removeRedundantStartingGasSwitches(db), 1);
    });

    test('scoped to the dives named', () async {
      for (final dive in ['a', 'b']) {
        await insertDive(db, dive);
        await insertTank(db, '$dive-air', diveId: dive);
        await insertSwitch(
          db,
          '$dive-s',
          diveId: dive,
          tankId: '$dive-air',
          at: 0,
        );
      }

      expect(await removeRedundantStartingGasSwitches(db, diveIds: ['a']), 1);
      expect(await switchIds(db), {'b-s'});
      expect(await removeRedundantStartingGasSwitches(db, diveIds: []), 0);
    });

    test('a second run finds nothing to do', () async {
      await insertDive(db, 'dive');
      await insertTank(db, 'air', diveId: 'dive');
      await insertSwitch(db, 'start', diveId: 'dive', tankId: 'air', at: 0);

      expect(await removeRedundantStartingGasSwitches(db), 1);
      expect(await removeRedundantStartingGasSwitches(db), 0);
    });
  });

  group('the v436 rung', () {
    Future<File> databaseAt(int userVersion) async {
      final dir = Directory.systemTemp.createTempSync('v436_starting_switch');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File(p.join(dir.path, 'submersion.db'));
      final db = AppDatabase(
        NativeDatabase(file, setup: registerAppSqlFunctions),
      );
      addTearDown(db.close);
      await insertDive(db, 'single');
      await insertTank(db, 'air', diveId: 'single');
      await insertSeries(db, 'series', diveId: 'single', start: 10);
      await insertSwitch(db, 'start', diveId: 'single', tankId: 'air', at: 10);
      await insertDive(db, 'edited', edited: true);
      await insertTank(db, 'mine', diveId: 'edited');
      await insertSwitch(db, 'kept', diveId: 'edited', tankId: 'mine', at: 0);
      await db.customStatement('PRAGMA user_version = $userVersion');
      await db.close();
      return file;
    }

    AppDatabase reopen(File file) {
      final db = AppDatabase(
        NativeDatabase(file, setup: registerAppSqlFunctions),
      );
      addTearDown(db.close);
      return db;
    }

    test('v436 is in the ladder and keeps the floor', () {
      expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(436));
      expect(AppDatabase.migrationVersions, contains(436));
      expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(436));
    });

    test('an upgrade removes the starting switch and keeps an edited '
        'list', () async {
      final db = reopen(await databaseAt(434));

      expect(await switchIds(db), {'kept'});
    });

    test('a database already past the rung is left alone', () async {
      final db = reopen(await databaseAt(436));

      expect(await switchIds(db), {'start', 'kept'});
    });
  });
}
