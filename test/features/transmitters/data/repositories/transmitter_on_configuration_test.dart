import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart'
    show DiveTank, DiveTanksCompanion;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/cylinder_configs/data/repositories/cylinder_config_repository.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';

import '../../../../helpers/test_database.dart';

/// A transmitter a configuration's cylinder names (issue #5323) is set up
/// by its configurations: it never nudges, and its own setup is never
/// written onto every dive that carries it.
void main() {
  late TransmitterRepository repo;
  late CylinderConfigRepository configs;
  final t0 = DateTime.utc(2026, 12, 1);

  Future<void> seed() async {
    final db = DatabaseService.instance.database;
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('diver-1', 'A', 1, 1)",
    );
    await db.customStatement(
      "INSERT INTO equipment (id, diver_id, name, type, created_at, "
      "updated_at) VALUES ('gps', 'diver-1', 'Swift GPS', 'transmitter', "
      "1, 1)",
    );
    await DiveRepository().createDive(
      domain.Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026, 11, 1, 10),
        diverId: 'diver-1',
      ),
    );
    await db
        .into(db.diveTanks)
        .insert(
          const DiveTanksCompanion(
            id: Value('tank-1'),
            diveId: Value('d1'),
            transmitterSerial: Value('111111'),
            tankRole: Value('backGas'),
          ),
        );
  }

  Future<Transmitter> createKey({double? volumeL}) => repo.create(
    Transmitter(
      id: 'k1',
      diverId: 'diver-1',
      transmitterSerial: '111111',
      transmitterEquipmentId: 'gps',
      label: 'GPS',
      role: TankRole.twinSet,
      volumeL: volumeL,
      createdAt: t0,
      updatedAt: t0,
    ),
  );

  Future<void> placeOnConfiguration({
    String diverId = 'diver-1',
    String? label,
    double? volumeL,
  }) async {
    final id = await configs.createConfig(diverId: diverId, name: 'Doubles');
    await configs.saveItems(id, [
      CylinderConfigItem(
        id: '',
        configId: id,
        label: label,
        tankRole: TankRole.twinSet,
        volumeL: volumeL,
        transmitterEquipmentId: 'gps',
        createdAt: t0,
        updatedAt: t0,
      ),
    ]);
  }

  Future<DiveTank> tank1() {
    final db = DatabaseService.instance.database;
    return (db.select(
      db.diveTanks,
    )..where((t) => t.id.equals('tank-1'))).getSingle();
  }

  setUp(() async {
    await setUpTestDatabase();
    repo = TransmitterRepository();
    configs = CylinderConfigRepository();
    await seed();
  });

  tearDown(() async => tearDownTestDatabase());

  test('a configuration cylinder keeps the transmitter it names', () async {
    await placeOnConfiguration();
    final config = (await configs.getAllConfigs(
      diverId: 'diver-1',
      includeItems: true,
    )).single;
    expect(config.items.single.transmitterEquipmentId, 'gps');
  });

  test('a key reads as on a configuration, and so as set up, once its item '
      'is placed', () async {
    await createKey();
    expect((await repo.getById('k1'))!.isSetUp, isFalse);

    await placeOnConfiguration();

    final key = (await repo.getById('k1'))!;
    expect(key.onConfiguration, isTrue);
    expect(key.isSetUp, isTrue);
    expect(await repo.serialsNeedingSetup('diver-1'), isEmpty);
  });

  test('an item reads as on a configuration before it has a key', () async {
    expect(await repo.isOnConfiguration('gps', diverId: 'diver-1'), isFalse);

    await placeOnConfiguration();

    expect(await repo.isOnConfiguration('gps', diverId: 'diver-1'), isTrue);
  });

  test('a key a newer version wrote, with a role and material this one does '
      'not know, reads as back gas in aluminium', () async {
    await DatabaseService.instance.database.customStatement(
      "INSERT INTO transmitters (id, diver_id, transmitter_serial, label, "
      "tank_role, tank_material, transmitter_equipment_id, is_configured, "
      "created_at, updated_at) VALUES ('k9', 'diver-1', '999999', 'New', "
      "'futureRole', 'futureMaterial', 'gps', 1, 1, 1)",
    );
    await placeOnConfiguration();

    final key = (await repo.getById('k9'))!;
    expect(key.role, TankRole.backGas);
    expect(key.material, TankMaterial.aluminum);
    expect(key.onConfiguration, isTrue);
  });

  test(
    'Apply to existing dives writes nothing for a placed transmitter',
    () async {
      final key = await createKey(volumeL: 24);
      expect((await repo.previewApplyToExistingDives(key)).tanksUpdated, 1);

      await placeOnConfiguration();

      expect((await repo.previewApplyToExistingDives(key)).tanksUpdated, 0);
      expect((await repo.applyToExistingDives(key)).tanksUpdated, 0);
    },
  );

  test('a file import sets a placed transmitter up from the one '
      'configuration its dive fits, not from the key', () async {
    await createKey(volumeL: 24);
    await placeOnConfiguration(label: 'Doubles', volumeL: 12);

    expect((await repo.applyToDives(['d1'])).tanksUpdated, 1);

    final tank = await tank1();
    expect(tank.tankRole, TankRole.twinSet.name);
    expect(tank.tankName, 'Doubles');
    expect(tank.volume, 12);
  });

  test('a file import gives a rebreather dive no open-circuit '
      'configuration', () async {
    await createKey(volumeL: 24);
    await placeOnConfiguration(volumeL: 12);
    await DatabaseService.instance.database.customStatement(
      "UPDATE dives SET dive_mode = 'ccr' WHERE id = 'd1'",
    );

    expect((await repo.applyToDives(['d1'])).tanksUpdated, 0);
    expect((await tank1()).tankRole, TankRole.backGas.name);
  });

  test('a dive with no diver keeps its key\'s fixed setup beside a '
      'diver\'s configuration', () async {
    final db = DatabaseService.instance.database;
    await db.customStatement(
      "UPDATE dives SET diver_id = NULL WHERE id = 'd1'",
    );
    await repo.create(
      Transmitter(
        id: 'k0',
        transmitterSerial: '111111',
        transmitterEquipmentId: 'gps',
        label: 'Loose',
        volumeL: 24,
        createdAt: t0,
        updatedAt: t0,
      ),
    );
    await placeOnConfiguration(label: 'Doubles', volumeL: 12);

    expect((await repo.applyToDives(['d1'])).tanksUpdated, 1);

    final tank = await tank1();
    expect(tank.volume, 24);
    // The key's label names the transmitter, not the cylinder (#5353).
    expect(tank.tankName, isNull);
  });

  test(
    'another diver\'s configuration does not place this diver\'s key',
    () async {
      await DatabaseService.instance.database.customStatement(
        "INSERT INTO divers (id, name, created_at, updated_at) "
        "VALUES ('diver-2', 'B', 1, 1)",
      );
      final key = await createKey(volumeL: 24);
      await placeOnConfiguration(diverId: 'diver-2');

      expect((await repo.getById('k1'))!.onConfiguration, isFalse);
      expect(await repo.isOnConfiguration('gps', diverId: 'diver-1'), isFalse);
      expect(await repo.isOnConfiguration('gps', diverId: 'diver-2'), isTrue);
      expect((await repo.previewApplyToExistingDives(key)).tanksUpdated, 1);
    },
  );

  test('deleting the transmitter item clears it from the cylinder', () async {
    await placeOnConfiguration();
    final db = DatabaseService.instance.database;
    await db.customStatement("DELETE FROM equipment WHERE id = 'gps'");

    final config = (await configs.getAllConfigs(
      diverId: 'diver-1',
      includeItems: true,
    )).single;
    expect(config.items.single.transmitterEquipmentId, isNull);
  });
}
