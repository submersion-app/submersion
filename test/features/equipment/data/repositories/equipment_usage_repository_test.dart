import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_usage_repository.dart';
import 'package:submersion/features/equipment/domain/reports/cost_of_ownership.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late EquipmentUsageRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = EquipmentUsageRepository();
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'me',
            name: 'me',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'them',
            name: 'them',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
  });
  tearDown(tearDownTestDatabase);

  Future<void> item(String id) => db
      .into(db.equipment)
      .insert(
        EquipmentCompanion.insert(
          id: id,
          name: id,
          type: 'other',
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  Future<void> dive(
    String id, {
    int day = 1,
    int? runtime,
    int? bottomTime,
    bool excluded = false,
    bool planned = false,
    String diver = 'me',
  }) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diveDateTime: DateTime.utc(2026, 1, day).millisecondsSinceEpoch,
          createdAt: 1,
          updatedAt: 1,
          diverId: Value(diver),
          runtime: Value(runtime),
          bottomTime: Value(bottomTime),
          excludedFromStats: Value(excluded),
          isPlanned: Value(planned),
        ),
      );

  Future<void> link(String diveId, String equipmentId) => db
      .into(db.diveEquipment)
      .insert(
        DiveEquipmentCompanion.insert(diveId: diveId, equipmentId: equipmentId),
      );

  Future<void> tank(
    String id,
    String diveId, {
    String? cylinder,
    String? regulator,
    String? extras,
    String? serial,
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion.insert(id: id, diveId: diveId).copyWith(
          equipmentId: Value(cylinder),
          regulatorEquipmentId: Value(regulator),
          extraRegulatorIds: Value(extras),
          transmitterSerial: Value(serial),
        ),
      );

  group('getUsageTotals', () {
    test(
      'gear linked only through a tank counts a dive and its hours',
      () async {
        await item('al80');
        await dive('d1', runtime: 3600);
        await tank('k1', 'd1', cylinder: 'al80');

        final usage = await repository.getUsageTotals(diverId: 'me');
        expect(usage['al80'], const GearUsageTotals(diveCount: 1, hours: 1));
      },
    );

    test('a tank regulator and an extra regulator count', () async {
      await item('r1');
      await item('r2');
      await dive('d1', runtime: 1800);
      await tank('k1', 'd1', regulator: 'r1', extras: '["r2"]');

      final usage = await repository.getUsageTotals(diverId: 'me');
      expect(usage['r1']?.diveCount, 1);
      expect(usage['r2']?.diveCount, 1);
    });

    test('a registered transmitter serial counts', () async {
      await item('tx');
      await dive('d1', runtime: 1800);
      await tank('k1', 'd1', serial: 'A1');
      await db
          .into(db.transmitters)
          .insert(
            TransmittersCompanion.insert(
              id: 't1',
              label: 't1',
              tankRole: 'backGas',
              createdAt: 1,
              updatedAt: 1,
              diverId: const Value('me'),
              transmitterSerial: const Value('A1'),
              transmitterEquipmentId: const Value('tx'),
            ),
          );

      final usage = await repository.getUsageTotals(diverId: 'me');
      expect(usage['tx']?.diveCount, 1);
    });

    test('a dive linked three ways counts once, hours once', () async {
      await item('reg');
      await dive('d1', runtime: 3600);
      await link('d1', 'reg');
      await tank('k1', 'd1', regulator: 'reg');
      await tank('k2', 'd1', regulator: 'reg');

      final usage = await repository.getUsageTotals(diverId: 'me');
      expect(usage['reg'], const GearUsageTotals(diveCount: 1, hours: 1));
    });

    test(
      'runtime wins, then bottom time, zero runtime falls through',
      () async {
        await item('a');
        await dive('d1', runtime: 3600, bottomTime: 1800);
        await dive('d2', runtime: 0, bottomTime: 1800);
        await dive('d3');
        await link('d1', 'a');
        await link('d2', 'a');
        await link('d3', 'a');

        final usage = await repository.getUsageTotals(diverId: 'me');
        expect(usage['a'], const GearUsageTotals(diveCount: 3, hours: 1.5));
      },
    );

    test('excluded and planned dives are left out', () async {
      await item('a');
      await dive('d1', runtime: 3600);
      await dive('d2', runtime: 3600, excluded: true);
      await dive('d3', runtime: 3600, planned: true);
      await link('d1', 'a');
      await link('d2', 'a');
      await link('d3', 'a');

      final usage = await repository.getUsageTotals(diverId: 'me');
      expect(usage['a']?.diveCount, 1);
    });

    test("another diver's dives are left out", () async {
      await item('a');
      await dive('d1', runtime: 3600, diver: 'them');
      await link('d1', 'a');

      expect(await repository.getUsageTotals(diverId: 'me'), isEmpty);
    });
  });

  group('getLastDiveDates', () {
    test('keeps an excluded dive and drops a planned one', () async {
      await item('a');
      await dive('d1', day: 1);
      await dive('d2', day: 2, excluded: true);
      await dive('d3', day: 3, planned: true);
      await link('d1', 'a');
      await link('d2', 'a');
      await link('d3', 'a');

      final last = await repository.getLastDiveDates(diverId: 'me');
      expect(last['a'], DateTime.utc(2026, 1, 2));
    });

    test('reads as the wall clock, flagged UTC', () async {
      await item('a');
      await dive('d1', day: 5);
      await link('d1', 'a');

      final last = await repository.getLastDiveDates(diverId: 'me');
      expect(last['a']!.isUtc, isTrue);
      expect(last['a']!.day, 5);
    });
  });

  group('getStatsDiveCount', () {
    test('counts only dives that count toward statistics', () async {
      await dive('d1');
      await dive('d2', excluded: true);
      await dive('d3', planned: true);
      await dive('d4', diver: 'them');

      expect(await repository.getStatsDiveCount(diverId: 'me'), 1);
    });
  });

  test('watchChanges fires when a gear link changes', () async {
    await item('a');
    await dive('d1');
    final tick = expectLater(repository.watchChanges(), emits(anything));
    await link('d1', 'a');
    await tick;
  });

  // A configuration decides which of two items sharing a serial a dive
  // counts for (#3367).
  test('watchChanges fires when a configuration changes', () async {
    Future<void> expectTick(String insert, TableInfo table) async {
      final tick = expectLater(
        repository.watchChanges().timeout(const Duration(seconds: 5)),
        emits(anything),
      );
      await db.customInsert(insert, updates: {table});
      await tick;
    }

    await expectTick(
      "INSERT INTO cylinder_configs (id, diver_id, name, created_at, "
      "updated_at) VALUES ('cfg', 'me', 'Doubles', 1, 1)",
      db.cylinderConfigs,
    );
    await expectTick(
      'INSERT INTO cylinder_config_items (id, config_id, tank_role, '
      "created_at, updated_at) VALUES ('i1', 'cfg', 'backGas', 1, 1)",
      db.cylinderConfigItems,
    );
  });

  group('getDiveUse (#3326)', () {
    test('counts each dive once and names the last', () async {
      await item('rental');
      await item('unused');
      await dive('d1', day: 1);
      await dive('d2', day: 5, excluded: true);
      await dive('d3', day: 9, planned: true);
      await dive('d4', day: 20, diver: 'them');
      // Linked both as gear and through a tank: still one dive.
      await link('d1', 'rental');
      await tank('k1', 'd1', regulator: 'rental');
      await link('d2', 'rental');
      await link('d3', 'rental');
      await link('d4', 'rental');

      final use = await repository.getDiveUse(diverId: 'me');
      expect(use, {'rental': (dives: 2, lastDive: DateTime.utc(2026, 1, 5))});

      final all = await repository.getDiveUse();
      expect(all['rental'], (dives: 3, lastDive: DateTime.utc(2026, 1, 20)));
    });

    test('names only the gear of the status asked for', () async {
      await item('rental');
      await item('mine');
      await (db.update(db.equipment)..where((t) => t.id.equals('rental')))
          .write(const EquipmentCompanion(status: Value('rental')));
      await dive('d1', day: 1);
      await link('d1', 'rental');
      await link('d1', 'mine');

      final use = await repository.getDiveUse(
        diverId: 'me',
        status: EquipmentStatus.rental,
      );
      expect(use.keys, ['rental']);
    });

    test('a failed read is thrown, not read as never dived', () async {
      await db.customStatement('ALTER TABLE dives RENAME TO dives_gone');

      await expectLater(
        repository.getDiveUse(diverId: 'me'),
        throwsA(isA<Exception>()),
      );
    });

    test('agrees with the item page\'s Dives row', () async {
      await item('rental');
      for (var day = 1; day <= 4; day++) {
        await dive('d$day', day: day, excluded: day == 2, planned: day == 4);
        await link('d$day', 'rental');
      }

      final use = await repository.getDiveUse(diverId: 'me');
      expect(
        use['rental']!.dives,
        await EquipmentRepository().getDiveCountForEquipment(
          'rental',
          diverId: 'me',
        ),
      );
    });
  });
}
