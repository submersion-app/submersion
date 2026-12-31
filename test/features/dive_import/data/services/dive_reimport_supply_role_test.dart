import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;

import '../../../../helpers/test_database.dart';

/// A resync gives a CCR dive imported from Shearwater Cloud before the
/// supply roles (issue #5933) its oxygen supply and diluent, so the oxygen
/// cylinder does not end up a back gas holding the pure oxygen the file now
/// reads. The role came off the transmitter's name, so it keeps that source.
void main() {
  late AppDatabase db;
  late DiveReimportService service;
  const diveId = 'dive-1';

  setUp(() async {
    db = await setUpTestDatabase();
    service = DiveReimportService(db: db);
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('diver1', 'A', 1, 1)",
    );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: 1000,
            createdAt: 1000,
            updatedAt: 1000,
          ).copyWith(diverId: const Value('diver1')),
        );
  });

  tearDown(tearDownTestDatabase);

  /// The oxygen cylinder as the import stored it: back gas holding the
  /// export's first gas profile.
  Future<void> seedOxygen({
    String role = 'backGas',
    String? roleSource,
    String? handSetFields,
    String? serial = '222',
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion.insert(
          id: 'oxygen',
          diveId: diveId,
          tankOrder: const Value(0),
          startPressure: const Value(140),
          o2Percent: const Value(10),
          hePercent: const Value(70),
          tankRole: Value(role),
          roleSource: Value(roleSource),
          transmitterSerial: Value(serial),
          handSetFields: Value(handSetFields),
        ),
      );

  Map<String, dynamic> fileOxygen({String? serial = '222'}) => {
    'startPressure': 140.0,
    'gasMix': const GasMix(o2: 100.0, he: 0.0),
    'transmitterSerial': ?serial,
    'role': TankRole.oxygenSupply.name,
    'roleSource': TankRoleSource.transmitterName.name,
  };

  Future<void> resync(List<Map<String, dynamic>> tanks) =>
      service.applyReimport(
        diveId: diveId,
        diveData: {'tanks': tanks},
        now: DateTime(2026, 12, 20),
      );

  Future<DiveTank> stored() => (db.select(
    db.diveTanks,
  )..where((t) => t.id.equals('oxygen'))).getSingle();

  test('a stored back gas the file reads as the oxygen supply becomes one, '
      'marked as read off the name', () async {
    await seedOxygen();

    await resync([fileOxygen()]);

    final tank = await stored();
    expect(tank.o2Percent, 100.0);
    expect(tank.tankRole, TankRole.oxygenSupply.name);
    expect(tank.roleSource, TankRoleSource.transmitterName.name);
  });

  test('a stored back gas the file reads as the diluent becomes one', () async {
    await seedOxygen();

    await resync([
      {
        ...fileOxygen(),
        'gasMix': const GasMix(o2: 10.0, he: 70.0),
        'role': TankRole.diluent.name,
      },
    ]);

    final tank = await stored();
    expect(tank.tankRole, TankRole.diluent.name);
    expect(tank.roleSource, TankRoleSource.transmitterName.name);
  });

  test(
    'a role the file states outright leaves the stored back gas alone',
    () async {
      // Subsurface and Diving Log state the role, so they stored it from the
      // first import: a back gas now is the diver's choice.
      await seedOxygen();

      await resync([
        {
          for (final e in fileOxygen().entries)
            if (e.key != 'roleSource') e.key: e.value,
          'gasMix': const GasMix(o2: 10.0, he: 70.0),
          'role': TankRole.diluent.name,
        },
      ]);

      final tank = await stored();
      expect(tank.tankRole, 'backGas');
      expect(tank.roleSource, isNull);
    },
  );

  test('another stored role stays', () async {
    await seedOxygen(role: 'bailout');

    await resync([fileOxygen()]);

    final tank = await stored();
    expect(tank.tankRole, 'bailout');
    expect(tank.roleSource, isNull);
  });

  test('a back gas the diver marked as set by hand stays', () async {
    await seedOxygen(handSetFields: '["role"]');

    await resync([fileOxygen()]);

    expect((await stored()).tankRole, 'backGas');
  });

  test('a cylinder paired only by position keeps its role', () async {
    // No serial on either side and no start pressure in the file: the
    // cylinders pair by order alone, which is no evidence that this is the
    // oxygen cylinder, though the file's gas still reaches it.
    await seedOxygen(serial: null);

    await resync([
      {
        for (final e in fileOxygen(serial: null).entries)
          if (e.key != 'startPressure') e.key: e.value,
        'order': 0,
      },
    ]);

    final tank = await stored();
    expect(tank.o2Percent, 100.0);
    expect(tank.tankRole, 'backGas');
    expect(tank.roleSource, isNull);
  });
}
