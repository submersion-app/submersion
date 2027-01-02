import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/backup_cylinder_sweep.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/data/services/unmatched_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/data/services/starter_cylinder_store.dart';
import 'package:submersion/features/dive_log/domain/services/dive_consolidation_builder.dart';
import 'package:submersion/features/dive_log/domain/services/starter_cylinder.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';

import '../../../../helpers/test_database.dart';

/// Issue #6410: a merge leaves out the cylinders only a backup computer
/// lists, unless they hold something recorded.
void main() {
  late AppDatabase db;
  late DiveRepository diveRepo;
  late DiveConsolidationService service;

  setUp(() async {
    db = await setUpTestDatabase();
    diveRepo = DiveRepository();
    service = DiveConsolidationService(diveRepo);
    for (final id in const ['main', 'backup']) {
      await db.customStatement(
        'INSERT INTO dive_computers (id, name, created_at, updated_at) '
        'VALUES (?, ?, 1, 1)',
        [id, id],
      );
    }
  });
  tearDown(() => tearDownTestDatabase());

  Future<void> markBackup([String id = 'backup']) => db.customStatement(
    'UPDATE dive_computers SET is_backup = 1 WHERE id = ?',
    [id],
  );

  Future<void> seedDive(
    String id,
    String computerId,
    List<(double, TankRole)> tanks,
  ) async {
    final entry = DateTime.utc(2026, 3, 7, 10);
    await diveRepo.createDive(
      domain.Dive(
        id: id,
        dateTime: entry,
        entryTime: entry,
        runtime: const Duration(minutes: 47),
        maxDepth: 40,
        tanks: [
          for (final (i, (o2, role)) in tanks.indexed)
            domain.DiveTank(
              id: '$id-t$i',
              gasMix: domain.GasMix(o2: o2),
              role: role,
              order: i,
              computerId: computerId,
            ),
        ],
        profile: const [
          domain.DiveProfilePoint(timestamp: 0, depth: 0),
          domain.DiveProfilePoint(timestamp: 1400, depth: 40),
          domain.DiveProfilePoint(timestamp: 2820, depth: 0),
        ],
      ),
    );
    await (db.update(db.dives)..where((t) => t.id.equals(id))).write(
      DivesCompanion(computerId: Value(computerId)),
    );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-$id',
            diveId: id,
            importedAt: DateTime.utc(2026, 3, 7),
            createdAt: DateTime.utc(2026, 3, 7),
          ).copyWith(
            isPrimary: const Value(true),
            computerId: Value(computerId),
          ),
        );
  }

  /// A CCR dive whose backup lists one more bailout gas, 99% oxygen.
  Future<void> seedPair() async {
    await seedDive('t', 'main', const [
      (21, TankRole.diluent),
      (50, TankRole.bailout),
    ]);
    await seedDive('s', 'backup', const [
      (21, TankRole.diluent),
      (99, TankRole.bailout),
    ]);
  }

  Future<List<double>> mixes() async =>
      [for (final t in (await diveRepo.getDiveById('t'))!.tanks) t.gasMix.o2]
        ..sort();

  Future<void> merge({Set<String>? leaveOut, bool? treatAsBackup}) =>
      service.apply(
        targetDiveId: 't',
        secondaryDiveIds: ['s'],
        leaveOutTankIds: leaveOut,
        treatAsBackup: treatAsBackup,
      );

  Future<void> addSwitch() => db
      .into(db.gasSwitches)
      .insert(
        GasSwitchesCompanion.insert(
          id: 'sw',
          diveId: 's',
          timestamp: 1500,
          tankId: 's-t1',
          createdAt: 0,
        ),
      );

  test('without the setting every unmatched cylinder is added', () async {
    await seedPair();
    await merge();
    expect(await mixes(), [21, 50, 99]);
  });

  test('a backup computer\'s unmatched cylinder is left out, and the matched '
      'one still records it', () async {
    await seedPair();
    await markBackup();
    await merge();

    final tanks = (await diveRepo.getDiveById('t'))!.tanks;
    expect(await mixes(), [21, 50]);
    expect(tanks.firstWhere((t) => t.gasMix.o2 == 21).sharedComputerIds, [
      'backup',
    ]);
  });

  test('a cylinder left out is recorded as removed by its computer, so a '
      're-parse does not add it back', () async {
    await seedPair();
    await markBackup();
    await merge();

    final record = await RemovedCylinders.read(db, 't');
    expect(record.removed, hasLength(1));
    expect(record.removed.single.o2Percent, 99);
    expect(
      record.removed.single.isParsedTank(computerId: 'backup', index: 1),
      isTrue,
    );
    expect(
      record.removed.single.isParsedTank(computerId: 'main', index: 1),
      isFalse,
    );
  });

  test(
    'the main computer\'s cylinders are added to a backup\'s dive',
    () async {
      await seedPair();
      await markBackup('main');
      await merge();
      expect(await mixes(), [21, 50, 99]);
    },
  );

  test('a cylinder with a pressure is kept', () async {
    await seedPair();
    await markBackup();
    await db.customStatement(
      "UPDATE dive_tanks SET start_pressure = 180 WHERE id = 's-t1'",
    );
    await merge();
    expect(await mixes(), [21, 50, 99]);
  });

  test('a cylinder with a gas switch is kept, with the switch', () async {
    await seedPair();
    await markBackup();
    await addSwitch();
    await merge();
    expect(await mixes(), [21, 50, 99]);
    expect(await db.select(db.gasSwitches).get(), hasLength(1));
  });

  test('a cylinder the diver edited is kept', () async {
    await seedPair();
    await markBackup();
    await db.customStatement(
      "UPDATE dive_tanks SET hand_set_fields = '[\"gasMix\"]' "
      "WHERE id = 's-t1'",
    );
    await merge();
    expect(await mixes(), [21, 50, 99]);
  });

  test('a dive with no cylinder of its own takes the backup\'s', () async {
    await seedDive('t', 'main', const []);
    await seedDive('s', 'backup', const [
      (21, TankRole.diluent),
      (99, TankRole.bailout),
    ]);
    await markBackup();
    await merge();
    expect(await mixes(), [21, 99]);
  });

  test('a suit inflation bottle alone does not count as a cylinder to '
      'breathe from', () async {
    await seedDive('t', 'main', const [(21, TankRole.suitInflation)]);
    await seedDive('s', 'backup', const [(32, TankRole.backGas)]);
    await markBackup();
    await merge();
    expect(await mixes(), [21, 32]);
  });

  test('the diver\'s choice outranks the setting both ways', () async {
    await seedPair();
    await markBackup();
    await merge(leaveOut: const {});
    expect(await mixes(), [21, 50, 99]);
  });

  test('a cylinder the diver leaves out goes with its gas switch', () async {
    await seedPair();
    await addSwitch();
    await merge(leaveOut: const {'s-t1'});
    expect(await mixes(), [21, 50]);
    expect(await db.select(db.gasSwitches).get(), isEmpty);
  });

  test('a choice naming a matched cylinder changes nothing', () async {
    await seedPair();
    await merge(leaveOut: const {'s-t0'});
    expect(await mixes(), [21, 50, 99]);
  });

  test('one import can treat the computer as a backup or not', () async {
    await seedPair();
    await merge(treatAsBackup: true);
    expect(await mixes(), [21, 50]);
  });

  test('one import can keep a backup computer\'s cylinders', () async {
    await seedPair();
    await markBackup();
    await merge(treatAsBackup: false);
    expect(await mixes(), [21, 50, 99]);
  });

  test('the one gas a backup was set to stays when none of its cylinders '
      'matched, or its recording would be analysed on air', () async {
    await seedDive('t', 'main', const [(32, TankRole.backGas)]);
    await seedDive('s', 'backup', const [
      (36, TankRole.backGas),
      (99, TankRole.deco),
    ]);
    await markBackup();
    await merge();
    expect(await mixes(), [32, 36]);
  });

  test('on a rebreather that is the diluent', () async {
    await seedDive('t', 'main', const [(21, TankRole.diluent)]);
    await seedDive('s', 'backup', const [
      (50, TankRole.bailout),
      (18, TankRole.diluent),
    ]);
    await markBackup();
    await merge();
    expect(await mixes(), [18, 21]);
  });

  for (final (what, column) in const [
    ('named', 'tank_name'),
    ('tagged', 'passport_id'),
  ]) {
    test('a cylinder the diver $what is kept', () async {
      await seedPair();
      await markBackup();
      await db.customStatement(
        "UPDATE dive_tanks SET $column = 'x' WHERE id = 's-t1'",
      );
      await merge();
      expect(await mixes(), [21, 50, 99]);
    });
  }

  test('each cylinder is judged by its own computer', () async {
    await seedPair();
    await markBackup();
    await db.customStatement(
      "INSERT INTO dive_computers (id, name, created_at, updated_at) "
      "VALUES ('third', 'third', 1, 1)",
    );
    await db.customStatement(
      "UPDATE dive_tanks SET computer_id = 'third' WHERE id = 's-t1'",
    );
    await merge();
    expect(await mixes(), [21, 50, 99]);
  });

  test('a cylinder added by hand to the backup\'s dive is kept', () async {
    await seedPair();
    await markBackup();
    await db.customStatement(
      "UPDATE dive_tanks SET computer_id = NULL, source_tank_index = NULL "
      "WHERE id = 's-t1'",
    );
    await merge();
    expect(await mixes(), [21, 50, 99]);
  });

  test('leaving out a cylinder of a dive without a computer records no '
      'removal, which would hide the other computer\'s', () async {
    await seedPair();
    await db.customStatement(
      "UPDATE dive_tanks SET computer_id = NULL WHERE dive_id = 's'",
    );
    await db.customStatement(
      "UPDATE dives SET computer_id = NULL WHERE id = 's'",
    );
    await db.customStatement(
      "UPDATE dive_data_sources SET computer_id = NULL WHERE dive_id = 's'",
    );
    await merge(leaveOut: const {'s-t1'});
    expect(await mixes(), [21, 50]);
    expect((await RemovedCylinders.read(db, 't')).removed, isEmpty);
  });

  test('undo brings back both dives with the cylinder', () async {
    await seedPair();
    await markBackup();
    final outcome = await service.apply(
      targetDiveId: 't',
      secondaryDiveIds: ['s'],
    );
    await service.undo(outcome.snapshot);

    expect(await mixes(), [21, 50]);
    expect((await diveRepo.getDiveById('s'))!.tanks, hasLength(2));
    expect((await RemovedCylinders.read(db, 't')).removed, isEmpty);
  });

  group('the gas the backup was set to stays', () {
    test('when only another of its cylinders matched', () async {
      await seedDive('t', 'main', const [
        (32, TankRole.backGas),
        (50, TankRole.deco),
      ]);
      await seedDive('s', 'backup', const [
        (36, TankRole.backGas),
        (50, TankRole.deco),
        (99, TankRole.deco),
      ]);
      await markBackup();
      await merge();
      expect(await mixes(), [32, 36, 50]);
    });

    test('on a rebreather too, beside a matched bailout', () async {
      await seedDive('t', 'main', const [
        (21, TankRole.diluent),
        (50, TankRole.bailout),
      ]);
      await seedDive('s', 'backup', const [
        (50, TankRole.bailout),
        (18, TankRole.diluent),
        (99, TankRole.bailout),
      ]);
      await markBackup();
      await merge();
      expect(await mixes(), [18, 21, 50]);
    });

    test('though a deco gas is listed before it', () async {
      await seedDive('t', 'main', const [(32, TankRole.backGas)]);
      await seedDive('s', 'backup', const [
        (99, TankRole.deco),
        (36, TankRole.backGas),
      ]);
      await markBackup();
      await merge();
      expect(await mixes(), [32, 36]);
    });

    test('and is not taken for a cylinder the diver added', () async {
      await seedDive('t', 'main', const [(32, TankRole.backGas)]);
      await seedDive('s', 'backup', const [
        (40, TankRole.backGas),
        (36, TankRole.backGas),
      ]);
      await db.customStatement(
        "UPDATE dive_tanks SET computer_id = NULL WHERE id = 's-t0'",
      );
      await markBackup();
      await merge();
      expect(await mixes(), [32, 36, 40]);
    });

    test('and is not taken for a placeholder the merge removes', () async {
      await db.customStatement(
        "INSERT INTO divers (id, name, created_at, updated_at) "
        "VALUES ('d', 'd', 1, 1)",
      );
      await DiverSettingsRepository().getOrCreateSettingsForDiver('d');
      final starter = (await readStarterCylinder('d'))!;
      await seedDive('t', 'main', const [(32, TankRole.backGas)]);
      await seedDive('s', 'backup', const [
        (21, TankRole.backGas),
        (36, TankRole.backGas),
      ]);
      await db.customStatement("UPDATE dives SET diver_id = 'd'");
      await (db.update(db.diveTanks)..where((t) => t.id.equals('s-t0'))).write(
        DiveTanksCompanion(
          computerId: const Value(null),
          volume: Value(starter.volume),
          workingPressure: Value(starter.workingPressure),
          tankMaterial: Value(starter.material?.name),
          presetName: Value(starter.presetName),
          startPressure: Value(starter.startPressure),
          endPressure: const Value(StarterCylinder.endPressure),
        ),
      );
      await markBackup();
      await merge();
      expect(await mixes(), [32, 36]);
    });
  });

  group('a cylinder another computer shares', () {
    /// `s-t1` is the backup's row, which computer `third` listed too.
    Future<void> shareWithThird() async {
      await db.customStatement(
        'INSERT INTO dive_computers (id, name, created_at, updated_at) '
        "VALUES ('third', 'third', 1, 1)",
      );
      await db.customStatement(
        "UPDATE dive_tanks SET shared_computer_ids = '[\"third\"]' "
        "WHERE id = 's-t1'",
      );
    }

    test('stays when that one is no backup', () async {
      await seedPair();
      await markBackup();
      await shareWithThird();
      await merge();
      expect(await mixes(), [21, 50, 99]);
    });

    test('stays when only this import treats the owner as a backup', () async {
      await seedPair();
      await shareWithThird();
      await merge(treatAsBackup: true);
      expect(await mixes(), [21, 50, 99]);
    });

    test('is left out when every one is a backup', () async {
      await seedDive('t', 'main', const [(21, TankRole.diluent)]);
      await seedDive('s', 'backup', const [
        (21, TankRole.diluent),
        (99, TankRole.bailout),
      ]);
      await markBackup();
      await shareWithThird();
      await markBackup('third');
      await db.customStatement(
        "UPDATE dive_tanks SET shared_computer_ids = '[\"third\"]' "
        "WHERE dive_id = 's'",
      );
      await merge();
      expect(await mixes(), [21]);
    });

    test('stays when it is the gas the other backup was set to', () async {
      await seedDive('t', 'main', const [(32, TankRole.backGas)]);
      await seedDive('s', 'backup', const [
        (36, TankRole.backGas),
        (40, TankRole.backGas),
      ]);
      await markBackup();
      await shareWithThird();
      await markBackup('third');
      await merge();
      expect(await mixes(), [32, 36, 40]);
    });
  });

  test('a cylinder an earlier merge brought from a main computer is not the '
      'backup\'s', () async {
    await seedPair();
    await markBackup();
    await db.customStatement(
      "INSERT INTO dive_computers (id, name, created_at, updated_at) "
      "VALUES ('third', 'third', 1, 1)",
    );
    await db.customStatement(
      "INSERT INTO dive_data_sources (id, dive_id, computer_id, is_primary, "
      "imported_at, created_at) VALUES ('src-third', 's', 'third', 0, 1, 1)",
    );
    // A merge stamps the dive's computer on every cylinder it copies, and
    // the source tells where each came from.
    await db.customStatement(
      "UPDATE dive_tanks SET source_id = 'src-third' WHERE id = 's-t1'",
    );
    await merge();
    expect(await mixes(), [21, 50, 99]);
  });

  group('a dive from a file', () {
    /// A file import names the computer on the dive only, and on its
    /// cylinders the source they came from.
    Future<void> seedFromFile() async {
      await seedPair();
      await markBackup();
      await db.customStatement(
        "UPDATE dive_tanks SET computer_id = NULL, source_id = 'src-s' "
        "WHERE dive_id = 's'",
      );
    }

    test('follows the setting of its computer', () async {
      await seedFromFile();
      await merge();
      expect(await mixes(), [21, 50]);
      expect(
        (await RemovedCylinders.read(db, 't')).removed.single.o2Percent,
        99,
      );
    });

    test('keeps a cylinder the diver added to it', () async {
      await seedFromFile();
      await db.customStatement(
        "UPDATE dive_tanks SET source_id = NULL WHERE id = 's-t1'",
      );
      await merge();
      expect(await mixes(), [21, 50, 99]);
    });
  });

  group('what the transmitter registry filled in', () {
    /// The backup's second channel feeds cylinder `gear`.
    Future<void> register() async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement(
        "INSERT INTO transmitters (id, dive_computer_id, channel_index, "
        "label, tank_role, equipment_id, transmitter_equipment_id, "
        "created_at, updated_at) "
        "VALUES ('x', 'backup', 1, 'T2', 'stage', 'gear', 'pod', 1, 1)",
      );
      await db.customStatement(
        "INSERT INTO cylinder_config_items (id, config_id, label, tank_role, "
        "transmitter_equipment_id, created_at, updated_at) "
        "VALUES ('i', 'c', ' Left stage ', 'stage', 'pod', 1, 1)",
      );
      await db.customStatement(
        "UPDATE dive_tanks SET source_tank_index = 1 WHERE id = 's-t1'",
      );
    }

    Future<List<double>> mergedWith(String column, String value) async {
      await seedPair();
      await markBackup();
      await register();
      await db.customStatement(
        "UPDATE dive_tanks SET $column = ? WHERE id = 's-t1'",
        [value],
      );
      await merge();
      return mixes();
    }

    test('is no gear link of the diver', () async {
      expect(await mergedWith('equipment_id', 'gear'), [21, 50]);
    });

    test('is no name the diver gave', () async {
      expect(await mergedWith('tank_name', 'Left stage'), [21, 50]);
    });

    test('is no gear link of the diver where the serial tells the '
        'transmitter', () async {
      await seedPair();
      await markBackup();
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement(
        "INSERT INTO transmitters (id, transmitter_serial, label, tank_role, "
        "equipment_id, created_at, updated_at) "
        "VALUES ('x', '076287', 'T2', 'stage', 'gear', 1, 1)",
      );
      await db.customStatement(
        "UPDATE dive_tanks SET source_tank_index = 1, equipment_id = 'gear', "
        "transmitter_serial = '76287' WHERE id = 's-t1'",
      );
      await merge();
      expect(await mixes(), [21, 50]);
    });

    test('is no edit once its setup is applied to existing dives', () async {
      await seedPair();
      await markBackup();
      await db.customStatement('PRAGMA foreign_keys = OFF');
      final transmitter = Transmitter(
        id: 'x',
        diveComputerId: 'backup',
        channelIndex: 1,
        label: 'T2',
        role: TankRole.stage,
        volumeL: 11.1,
        workingPressureBar: 207,
        material: TankMaterial.aluminum,
        presetName: 'al80',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      await TransmitterRepository().create(transmitter);
      await db.customStatement(
        "UPDATE dive_tanks SET source_tank_index = 1 WHERE id = 's-t1'",
      );
      final applied = await TransmitterRepository().applyToExistingDives(
        transmitter,
      );
      expect(applied.tanksUpdated, 1);
      await merge();
      expect(await mixes(), [21, 50]);
    });

    test('differs from a link the diver made', () async {
      expect(await mergedWith('equipment_id', 'other'), [21, 50, 99]);
    });

    test('differs from a name the diver gave', () async {
      expect(await mergedWith('tank_name', 'Right stage'), [21, 50, 99]);
    });
  });

  for (final (what, source, label, kept) in const [
    ('the diver made', 'manual', null, true),
    ('the diver made to several dives', 'manual', 'bulk_edit', true),
    (
      'the diver made on the dive page',
      'manual',
      'record_edit:dives:s:cylinders',
      true,
    ),
    (
      'saving a transmitter made',
      'manual',
      'record_edit:transmitters:x:setup',
      false,
    ),
    ('a connected agent made', 'agent', 'Fix the rated pressure', true),
    ('a sync brought', 'sync', null, true),
    ('a re-parse made', 'manual', 'reparse', false),
    ('a download made', 'download', null, false),
  ]) {
    test('a change $what, with no hand-set mark, '
        '${kept ? 'keeps' : 'does not keep'} a cylinder', () async {
      await seedPair();
      await markBackup();
      await db.customStatement(
        'INSERT INTO change_log_operations '
        '(id, source, label, started_at, ended_at) VALUES (?, ?, ?, 1, 1)',
        ['op', source, label],
      );
      await db.customStatement(
        'INSERT INTO change_log_events (id, operation_id, table_name, '
        'record_id, "action", changed_at, schema_version) '
        "VALUES (900001, 'op', 'dive_tanks', 's-t1', 'U', 1, 400)",
      );
      await db.customStatement(
        'INSERT INTO change_log_fields (event_id, column_name) '
        "VALUES (900001, 'working_pressure')",
      );
      await merge();
      expect(await mixes(), kept ? [21, 50, 99] : [21, 50]);
    });
  }

  test('a past-dive removal still sees an edit made before the '
      'merge', () async {
    await seedPair();
    await db.customStatement(
      'UPDATE dive_tanks SET source_tank_index = tank_order',
    );
    await db.customStatement(
      "UPDATE dive_tanks SET working_pressure = 232 WHERE id = 's-t1'",
    );
    await merge();
    await markBackup();

    final plan = await BackupCylinderSweep(db: db).plan('backup');
    expect(plan.isEmpty, isTrue);
  });

  test('unmatchedCylinders says what each holds and where it comes '
      'from', () async {
    await seedPair();
    await markBackup();
    final dives = await diveRepo.getDivesByIds(['t', 's']);
    final plan = const DiveConsolidationBuilder().build(
      dives,
      primaryDiveId: 't',
    );

    final bare = (await service.unmatchedCylinders(plan)).single;
    expect(bare.tankId, 's-t1');
    expect(bare.diveId, 's');
    expect(bare.hold, isNull);
    expect(bare.leftOutByDefault, isTrue);

    await addSwitch();
    final used = (await service.unmatchedCylinders(plan)).single;
    expect(used.hold, CylinderHold.readings);
    expect(used.leftOutByDefault, isFalse);
  });
}
