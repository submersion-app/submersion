import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/dive_computer/data/services/backup_cylinder_sweep.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_merge_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/data/services/starter_cylinder_store.dart';
import 'package:submersion/features/dive_log/domain/codecs/tank_pressure_series_codec.dart';
import 'package:submersion/features/dive_log/domain/services/starter_cylinder.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';

import '../../../../helpers/test_database.dart';

/// Issue #6410: the extra cylinders a backup computer added to dives merged
/// before it was marked as one are removed in one go, with one Undo.
void main() {
  late AppDatabase db;
  late BackupCylinderSweep sweep;
  final announced = <String>[];
  final nowMs = DateTime.utc(2026, 3, 7, 9).millisecondsSinceEpoch;

  setUp(() async {
    db = await setUpTestDatabase();
    announced.clear();
    sweep = BackupCylinderSweep(db: db, afterDiveWrites: announced.addAll);
    for (final id in const ['main', 'backup']) {
      await db.customStatement(
        'INSERT INTO dive_computers (id, name, created_at, updated_at) '
        'VALUES (?, ?, 1, 1)',
        [id, id],
      );
    }
  });
  tearDown(() => tearDownTestDatabase());

  Future<void> dive(
    String id, {
    String primary = 'main',
    bool planned = false,
  }) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diveDateTime: Value(nowMs),
            computerId: Value(primary),
            isPlanned: Value(planned),
            notes: const Value(''),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    for (final computer in const ['main', 'backup']) {
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: '$id-$computer',
              diveId: id,
              importedAt: DateTime.utc(2026, 3, 7),
              createdAt: DateTime.utc(2026, 3, 7),
            ).copyWith(
              isPrimary: Value(computer == primary),
              computerId: Value(computer),
            ),
          );
    }
  }

  Future<void> tank(
    String diveId,
    String id,
    String? computerId, {
    double o2 = 99,
    String role = 'bailout',
    double? start,
    String? handSet,
    String shared = '[]',
    int order = 0,
    bool recorded = true,
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion(
          id: Value('$diveId-$id'),
          diveId: Value(diveId),
          o2Percent: Value(o2),
          startPressure: Value(start),
          tankOrder: Value(order),
          sourceTankIndex: Value(recorded ? order : null),
          tankRole: Value(role),
          computerId: Value(computerId),
          handSetFields: Value(handSet),
          sharedComputerIds: Value(shared),
        ),
      );

  Future<Set<String>> tankIds() async => {
    for (final t in await db.select(db.diveTanks).get()) t.id,
  };

  Future<void> primaryNamesNoComputer() async {
    await db.customStatement(
      'UPDATE dive_data_sources SET computer_id = NULL WHERE is_primary = 1',
    );
    await db.customStatement('UPDATE dives SET computer_id = NULL');
  }

  Future<BackupCylinderResult> removeAll(BackupCylinderPlan plan) =>
      sweep.remove(plan, includeReadings: true);

  test('only cylinders that are the backup\'s alone qualify', () async {
    await dive('a');
    await tank('a', 'dil', 'main', role: 'diluent', o2: 21);
    await tank('a', 'extra', 'backup');
    await tank('a', 'shared', 'backup', o2: 50, shared: '["main"]');
    await tank('a', 'hand', null, o2: 32);
    await tank('a', 'edited', 'backup', o2: 40, handSet: '["gasMix"]');
    await tank('a', 'used', 'backup', o2: 36, start: 180);

    final plan = await sweep.plan('backup');

    expect(plan.unused, {
      'a': ['a-extra'],
    });
    expect(plan.withReadings, {
      'a': ['a-used'],
    });
    expect(countCylinders(plan.selected(includeReadings: false)), (
      cylinders: 1,
      dives: 1,
    ));
    expect(countCylinders(plan.selected(includeReadings: true)), (
      cylinders: 2,
      dives: 1,
    ));
  });

  test('a dive the backup is primary for, a plan, and a dive with no other '
      'cylinder to breathe from are left alone', () async {
    await dive('own', primary: 'backup');
    await tank('own', 'x', 'backup');
    await tank('own', 'y', 'main', o2: 21);
    await dive('plan', planned: true);
    await tank('plan', 'x', 'backup');
    await tank('plan', 'y', 'main', o2: 21, shared: '["backup"]');
    await dive('only');
    await tank('only', 'x', 'backup');
    await tank('only', 'suit', 'main', role: 'suitInflation', o2: 21);

    expect((await sweep.plan('backup')).isEmpty, isTrue);
  });

  test('removing records the cylinder as removed and refreshes only the '
      'changed dives', () async {
    await dive('a');
    await tank('a', 'dil', 'main', o2: 21, shared: '["backup"]');
    await tank('a', 'extra', 'backup', order: 1);
    await dive('b');
    await tank('b', 'dil', 'main', o2: 21);

    final plan = await sweep.plan('backup');
    final progress = <(int, int)>[];
    final result = await sweep.remove(
      plan,
      includeReadings: false,
      onProgress: (done, total) => progress.add((done, total)),
    );

    expect(result.cylinders, 1);
    expect(result.diveIds, ['a']);
    expect(result.failedDives, 0);
    expect(progress.last, (1, 1));
    expect(announced, ['a']);
    expect(await tankIds(), {'a-dil', 'b-dil'});
    final removed = (await RemovedCylinders.read(db, 'a')).removed;
    expect(removed.single.o2Percent, 99);
    expect((await sweep.plan('backup')).isEmpty, isTrue);
  });

  test('one undo brings every cylinder back with its pressures', () async {
    final series = TankPressureSeriesRepository(database: db);
    for (final id in const ['a', 'b']) {
      await dive(id);
      await tank(id, 'dil', 'main', o2: 21, shared: '["backup"]');
      await tank(id, 'used', 'backup', start: 180, order: 1);
      await series.insertSeries(
        diveId: id,
        tankId: '$id-used',
        computerId: 'backup',
        samples: const [
          TankPressureSample(timestamp: 0, pressure: 180),
          TankPressureSample(timestamp: 600, pressure: 120),
        ],
        now: nowMs,
      );
    }
    final before = await tankIds();

    final result = await sweep.remove(
      await sweep.plan('backup'),
      includeReadings: true,
    );
    expect(await tankIds(), {'a-dil', 'b-dil'});
    expect(await db.select(db.tankPressureSeries).get(), isEmpty);

    expect(await undoChangeLogOperation(result.operationId), isTrue);
    expect(await tankIds(), before);
    expect(await db.select(db.tankPressureSeries).get(), hasLength(2));
    expect((await RemovedCylinders.read(db, 'a')).removed, isEmpty);
  });

  test('the undo is whole where the dive had a safety review', () async {
    await dive('a');
    await tank('a', 'dil', 'main', o2: 21, shared: '["backup"]');
    await tank('a', 'extra', 'backup', order: 1);
    Future<void> review() => db.customStatement(
      "INSERT INTO dive_safety_reviews (dive_id, engine_version, reviewed_at) "
      "VALUES ('a', 1, 1)",
    );
    await review();

    final result = await removeAll(await sweep.plan('backup'));
    expect(await tankIds(), {'a-dil'});
    // The refresh after the run grades the dive again.
    await review();

    expect(await undoChangeLogOperation(result.operationId), isTrue);
    expect(await tankIds(), {'a-dil', 'a-extra'});
  });

  test('the last cylinder that says which gas the backup was set to '
      'stays', () async {
    await dive('a');
    await tank('a', 'main', 'main', o2: 32);
    await tank('a', 'b1', 'backup', o2: 36, role: 'backGas');
    await tank('a', 'b2', 'backup', order: 1);

    expect((await sweep.plan('backup')).unused, {
      'a': ['a-b2'],
    });
  });

  test('a dive whose primary recording names no computer counts', () async {
    await dive('file');
    // As a merge writes it: the file's cylinder, which the backup also
    // listed, then the one only the backup did.
    await tank('file', 'y', null, o2: 21, shared: '["backup"]');
    await tank('file', 'x', 'backup', order: 1);
    await primaryNamesNoComputer();

    expect((await sweep.plan('backup')).unused, {
      'file': ['file-x'],
    });
  });

  test('a cylinder a merge brought from a third computer stays, and does not '
      'hide the gas the backup was set to', () async {
    await dive('a');
    await db.customStatement(
      "INSERT INTO dive_computers (id, name, created_at, updated_at) "
      "VALUES ('third', 'third', 1, 1)",
    );
    await db.customStatement(
      "INSERT INTO dive_data_sources (id, dive_id, computer_id, is_primary, "
      "imported_at, created_at) VALUES ('a-third', 'a', 'third', 0, 1, 1)",
    );
    await tank('a', 'm', 'main', o2: 32, role: 'backGas');
    // Merged into the backup's dive first, so it carries its computer.
    await tank('a', 'dil', 'backup', o2: 10, role: 'diluent', order: 1);
    await db.customStatement(
      "UPDATE dive_tanks SET source_id = 'a-third' WHERE id = 'a-dil'",
    );
    await tank('a', 'set', 'backup', o2: 36, role: 'backGas', order: 2);
    await tank('a', 'extra', 'backup', order: 3);

    expect((await sweep.plan('backup')).unused, {
      'a': ['a-extra'],
    });
  });

  test('a second record of the backup, merged into it since, counts as '
      'the backup', () async {
    await db.customStatement(
      "INSERT INTO dive_computers (id, name, created_at, updated_at) "
      "VALUES ('twin', 'backup', 1, 1)",
    );
    for (final id in const ['a', 'b']) {
      await dive(id);
      await tank(
        id,
        'dil',
        'main',
        o2: 21,
        role: 'diluent',
        shared: '["twin"]',
      );
      await tank(id, 'extra', 'twin', order: 1);
    }
    // As a merge that left out a cylinder of the second record writes it.
    await const RemovedCylinders(
      removed: [
        RemovedCylinder(tankOrder: 2, sourceTankIndex: 2, computerId: 'twin'),
      ],
    ).write(
      db,
      SyncRepository(database: db),
      diveId: 'a',
      now: nowMs,
    );

    await DiveComputerMergeRepository().mergeComputers(
      survivorId: 'backup',
      duplicateIds: ['twin'],
    );

    expect((await sweep.plan('backup')).unused, {
      'a': ['a-extra'],
      'b': ['b-extra'],
    });
    final removed = (await RemovedCylinders.read(db, 'a')).removed.single;
    expect(removed.isParsedTank(computerId: 'backup', index: 2), isTrue);
  });

  test('a cylinder the computer did not record stays', () async {
    await dive('a');
    await tank('a', 'dil', 'main', o2: 21, shared: '["backup"]');
    await tank('a', 'pony', 'backup', order: 1, recorded: false);
    await tank('a', 'left', 'backup', order: 2);
    // The row a series reassignment left without a parsed tank.
    await db.customStatement(
      "UPDATE dive_tanks SET source_tank_index = -1 WHERE id = 'a-left'",
    );

    expect((await sweep.plan('backup')).isEmpty, isTrue);
  });

  group('the gas the backup was set to stays', () {
    test('beside a deco gas both computers list', () async {
      await dive('a');
      await tank('a', 'm', 'main', o2: 32, role: 'backGas');
      await tank(
        'a',
        'o50',
        'main',
        o2: 50,
        role: 'deco',
        order: 1,
        shared: '["backup"]',
      );
      await tank('a', 'set', 'backup', o2: 36, role: 'backGas', order: 2);
      await tank('a', 'extra', 'backup', role: 'deco', order: 3);

      expect((await sweep.plan('backup')).unused, {
        'a': ['a-extra'],
      });
    });

    test('when it is the first of several alike', () async {
      await dive('a');
      await tank(
        'a',
        'm',
        'main',
        o2: 32,
        role: 'backGas',
        shared: '["backup"]',
      );
      await tank('a', 'first', 'backup', o2: 36, role: 'backGas');
      await tank('a', 'second', 'backup', o2: 40, role: 'backGas', order: 1);

      expect((await sweep.plan('backup')).unused, {
        'a': ['a-second'],
      });
    });

    test('but not once both computers list that gas', () async {
      await dive('a');
      await tank(
        'a',
        'dil',
        'main',
        o2: 21,
        role: 'diluent',
        shared: '["backup"]',
      );
      await tank('a', 'b1', 'backup', role: 'backGas', order: 1);
      await tank('a', 'b2', 'backup', order: 2);

      expect((await sweep.plan('backup')).unused, {
        'a': ['a-b1', 'a-b2'],
      });
    });
  });

  group('a placeholder from the new-dive form', () {
    Future<void> placeholder(String diveId) async {
      await db.customStatement(
        "INSERT OR IGNORE INTO divers (id, name, created_at, updated_at) "
        "VALUES ('d', 'd', 1, 1)",
      );
      await DiverSettingsRepository().getOrCreateSettingsForDiver('d');
      await db.customStatement("UPDATE dives SET diver_id = 'd'");
      final starter = (await readStarterCylinder('d'))!;
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion(
              id: Value('$diveId-ph'),
              diveId: Value(diveId),
              volume: Value(starter.volume),
              workingPressure: Value(starter.workingPressure),
              tankMaterial: Value(starter.material?.name),
              presetName: Value(starter.presetName),
              startPressure: Value(starter.startPressure),
              endPressure: const Value(StarterCylinder.endPressure),
            ),
          );
    }

    test('does not count as the cylinder that remains', () async {
      // The main computer recorded no gas, as in gauge mode.
      await dive('hand');
      await placeholder('hand');
      await tank('hand', 'dil', 'backup', role: 'diluent', o2: 10, order: 1);
      await tank('hand', 'x', 'backup', order: 2);

      expect((await sweep.plan('backup')).isEmpty, isTrue);
    });

    test('counts once the diver switched onto it', () async {
      await dive('hand');
      await primaryNamesNoComputer();
      await placeholder('hand');
      await tank('hand', 'dil', 'backup', role: 'diluent', o2: 10, order: 1);
      await tank('hand', 'x', 'backup', order: 2);
      await db
          .into(db.gasSwitches)
          .insert(
            GasSwitchesCompanion.insert(
              id: 'sw',
              diveId: 'hand',
              timestamp: 600,
              tankId: 'hand-ph',
              createdAt: 0,
            ),
          );

      expect((await sweep.plan('backup')).unused, {
        'hand': ['hand-x'],
      });
    });
  });

  test('a cylinder a file with no computer may share stays', () async {
    // The file was merged into the backup's dive, which records no sharing
    // for a dive without a computer, and then made the primary source.
    await dive('a');
    await tank('a', 'back', 'backup', role: 'backGas', o2: 32);
    await tank('a', 'deco', 'backup', role: 'deco', order: 1);
    await tank('a', 'file', null, role: 'backGas', o2: 21, order: 2);
    await primaryNamesNoComputer();

    expect((await sweep.plan('backup')).isEmpty, isTrue);
  });

  group('a cylinder that changed since the plan stays', () {
    for (final (what, change) in const [
      ('an edit', "hand_set_fields = '[\"gasMix\"]'"),
      ('a name', "tank_name = 'Mine'"),
      ('a sharing computer', "shared_computer_ids = '[\"main\"]'"),
    ]) {
      test('after $what', () async {
        for (final id in const ['a', 'b']) {
          await dive(id);
          await tank(id, 'dil', 'main', o2: 21, shared: '["backup"]');
          await tank(id, 'x', 'backup', order: 1);
        }
        final plan = await sweep.plan('backup');
        await db.customStatement(
          "UPDATE dive_tanks SET $change WHERE id = 'a-x'",
        );

        final result = await removeAll(plan);

        expect(await tankIds(), {'a-dil', 'a-x', 'b-dil'});
        expect(result.cylinders, 1);
        expect(result.diveIds, ['b']);
        expect(result.failedDives, 0);
      });
    }

    test('after a pressure, unless readings were asked for', () async {
      await dive('a');
      await tank('a', 'dil', 'main', o2: 21, shared: '["backup"]');
      await tank('a', 'x', 'backup', order: 1);
      final plan = await sweep.plan('backup');
      await db.customStatement(
        "UPDATE dive_tanks SET start_pressure = 180 WHERE id = 'a-x'",
      );

      await sweep.remove(plan, includeReadings: false);
      expect(await tankIds(), {'a-dil', 'a-x'});
      await removeAll(plan);
      expect(await tankIds(), {'a-dil'});
    });

    test('and one that turned up since is not taken', () async {
      await dive('a');
      await tank('a', 'dil', 'main', o2: 21, shared: '["backup"]');
      await tank('a', 'x', 'backup', order: 1);
      final plan = await sweep.plan('backup');
      await tank('a', 'new', 'backup', order: 2);

      await removeAll(plan);
      expect(await tankIds(), {'a-dil', 'a-new'});
    });
  });

  test('the safety review of a changed dive is dropped, no other', () async {
    for (final id in const ['a', 'b']) {
      await dive(id);
      await tank(id, 'dil', 'main', o2: 21, shared: '["backup"]');
      await db
          .into(db.diveSafetyReviews)
          .insert(
            DiveSafetyReviewsCompanion.insert(
              diveId: id,
              engineVersion: 1,
              reviewedAt: 1,
            ),
          );
    }
    await tank('a', 'x', 'backup', order: 1);

    await removeAll(await sweep.plan('backup'));

    expect(
      [for (final r in await db.select(db.diveSafetyReviews).get()) r.diveId],
      ['b'],
    );
  });

  test('a run over several dives is one History entry', () async {
    for (final id in const ['a', 'b', 'c']) {
      await dive(id);
      await tank(id, 'dil', 'main', o2: 21, shared: '["backup"]');
      await tank(id, 'x', 'backup', order: 1);
    }
    await db.customStatement('DELETE FROM change_log_operations');

    final result = await sweep.remove(
      await sweep.plan('backup'),
      includeReadings: false,
    );

    final operations = await db
        .customSelect('SELECT id FROM change_log_operations')
        .map((row) => row.read<String>('id'))
        .get();
    expect(operations, [result.operationId]);
    expect(result.cylinders, 3);
  });

  test('nothing selected changes nothing', () async {
    final result = await sweep.remove(
      const BackupCylinderPlan(computerId: 'backup'),
      includeReadings: false,
    );
    expect(result.cylinders, 0);
    expect(result.operationId, isNull);
    expect(announced, isEmpty);
  });
}
