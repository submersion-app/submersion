import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

import '../../../../helpers/test_database.dart';

/// Most used gear counts a cylinder linked only through the transmitter
/// registry (`dive_tanks.equipment_id`), and a dive carrying the same
/// item through both paths counts once (condition phase 4b).
void main() {
  late AppDatabase db;
  late InsightsRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = InsightsRepository();
  });
  tearDown(tearDownTestDatabase);

  Future<void> equipment(String id, String type) => db
      .into(db.equipment)
      .insert(
        EquipmentCompanion.insert(
          id: id,
          name: id,
          type: type,
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  Future<void> dive(String id, int day) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diveDateTime: DateTime.utc(2026, 1, day).millisecondsSinceEpoch,
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  Future<void> link(String diveId, String equipmentId) => db
      .into(db.diveEquipment)
      .insert(
        DiveEquipmentCompanion.insert(diveId: diveId, equipmentId: equipmentId),
      );

  Future<void> linkVia(String diveId, String equipmentId, String via) => db
      .into(db.diveEquipment)
      .insert(
        DiveEquipmentCompanion.insert(
          diveId: diveId,
          equipmentId: equipmentId,
        ).copyWith(viaEquipmentId: Value(via)),
      );

  Future<void> tank(String id, String diveId, String equipmentId) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion.insert(
          id: id,
          diveId: diveId,
        ).copyWith(equipmentId: Value(equipmentId)),
      );

  test('cylinders count through dive tanks, once per dive', () async {
    await equipment('al80', 'tank');
    await equipment('reg', 'regulator');
    await dive('d1', 1);
    await dive('d2', 2);
    await tank('k1', 'd1', 'al80');
    await tank('k2', 'd2', 'al80');
    await link('d1', 'reg');
    // The regulator also rides a tank row on d1: still one dive.
    await tank('k3', 'd1', 'reg');

    final ranking = await repository.getMostUsedGear();
    expect(ranking.map((r) => '${r.id}:${r.count}'), ['al80:2', 'reg:1']);
  });

  test('gear not owned is left out until it joins the kit (#3326)', () async {
    Future<void> status(String id, String name, {bool isActive = true}) =>
        (db.update(db.equipment)..where((t) => t.id.equals(id))).write(
          EquipmentCompanion(status: Value(name), isActive: Value(isActive)),
        );
    for (final id in ['bcd', 'rental', 'old', 'wish']) {
      await equipment(id, 'bcd');
    }
    await status('rental', 'rental', isActive: false);
    await status('old', 'retired');
    await status('wish', 'wanted');
    for (var day = 1; day <= 3; day++) {
      await dive('d$day', day);
      await link('d$day', 'rental');
    }
    for (final id in ['bcd', 'old', 'wish']) {
      await link('d1', id);
    }

    // Retired and Wanted items keep counting, as before.
    expect((await repository.getMostUsedGear()).map((r) => r.id), [
      'bcd',
      'old',
      'wish',
    ]);
    // The left-out item takes no place in a limited list either.
    expect((await repository.getMostUsedGear(limit: 1)).single.id, 'bcd');

    // Kept with the diver's own gear, and then bought.
    for (final name in ['rental', 'active']) {
      await status('rental', name);
      final first = (await repository.getMostUsedGear()).first;
      expect('${first.id}:${first.count}', 'rental:3', reason: name);
    }
  });

  test('reports hours in value, each dive once', () async {
    await equipment('reg', 'regulator');
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd1',
            diveDateTime: 1000,
            createdAt: 1,
            updatedAt: 1,
          ).copyWith(runtime: const Value(5400)),
        );
    await link('d1', 'reg');
    await tank('k1', 'd1', 'reg');

    final ranking = await repository.getMostUsedGear();
    expect(ranking.single.count, 1);
    expect(ranking.single.value, 1.5);
  });

  test('hands back the brand and the stored type apart', () async {
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: 'reg',
            name: 'reg',
            type: 'regulator',
            createdAt: 1,
            updatedAt: 1,
          ).copyWith(brand: const Value('Apeks')),
        );
    await dive('d1', 1);
    await link('d1', 'reg');

    final item = (await repository.getMostUsedGear()).single;
    expect(item.subtitle, 'Apeks');
    expect(item.kind, 'regulator');
  });

  test('a null limit returns every item, the default stops at ten', () async {
    for (var i = 0; i < 12; i++) {
      await equipment('e$i', 'other');
      await dive('d$i', i + 1);
      await link('d$i', 'e$i');
    }

    expect(await repository.getMostUsedGear(limit: null), hasLength(12));
    expect(await repository.getMostUsedGear(), hasLength(10));
  });

  test('a registered transmitter serial counts', () async {
    await equipment('tx', 'transmitter');
    await dive('d1', 1);
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'k1',
            diveId: 'd1',
          ).copyWith(transmitterSerial: const Value('A1')),
        );
    await db
        .into(db.transmitters)
        .insert(
          TransmittersCompanion.insert(
            id: 't1',
            label: 't1',
            tankRole: 'backGas',
            createdAt: 1,
            updatedAt: 1,
            transmitterSerial: const Value('A1'),
            transmitterEquipmentId: const Value('tx'),
          ),
        );

    final ranking = await repository.getMostUsedGear();
    expect(ranking.single.id, 'tx');
  });

  test('tank regulators count, first and extra (#3375)', () async {
    await equipment('r1', 'regulator');
    await equipment('r2', 'regulator');
    await dive('d1', 1);
    await dive('d2', 2);
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(id: 'k1', diveId: 'd1').copyWith(
            regulatorEquipmentId: const Value('r1'),
            extraRegulatorIds: const Value('["r2"]'),
          ),
        );
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'k2',
            diveId: 'd2',
          ).copyWith(regulatorEquipmentId: const Value('r1')),
        );

    final ranking = await repository.getMostUsedGear();
    expect(ranking.map((r) => '${r.id}:${r.count}'), ['r1:2', 'r2:1']);
  });

  test(
    'an assembly whose parts are on the dive leaves its row out (#5295)',
    () async {
      for (final id in ['buoy', 'spool', 'reel', 'smbSpool', 'smbReel']) {
        await equipment(id, 'smb');
      }
      await dive('d1', 1);
      await dive('d2', 2);
      await link('d1', 'smbSpool');
      await linkVia('d1', 'buoy', 'smbSpool');
      await linkVia('d1', 'spool', 'smbSpool');
      await link('d2', 'smbReel');
      await linkVia('d2', 'buoy', 'smbReel');
      await linkVia('d2', 'reel', 'smbReel');

      final ranking = await repository.getMostUsedGear();
      expect(ranking.map((r) => '${r.id}:${r.count}').toSet(), {
        'buoy:2',
        'spool:1',
        'reel:1',
      });
    },
  );

  test('nested assemblies count only the leaf parts (#5295)', () async {
    for (final id in ['rig', 'smb', 'buoy', 'spool']) {
      await equipment(id, 'other');
    }
    await dive('d1', 1);
    await link('d1', 'rig');
    await linkVia('d1', 'smb', 'rig');
    await linkVia('d1', 'buoy', 'smb');
    await linkVia('d1', 'spool', 'smb');

    final ranking = await repository.getMostUsedGear();
    expect(ranking.map((r) => r.id).toSet(), {'buoy', 'spool'});
  });

  test('an assembly dived without its parts still counts (#5295)', () async {
    await equipment('smb', 'other');
    await equipment('buoy', 'other');
    await dive('d1', 1);
    await dive('d2', 2);
    // d1 predates the template: only the assembly row is on it.
    await link('d1', 'smb');
    await link('d2', 'smb');
    await linkVia('d2', 'buoy', 'smb');

    final ranking = await repository.getMostUsedGear();
    expect(ranking.map((r) => '${r.id}:${r.count}').toSet(), {
      'smb:1',
      'buoy:1',
    });
  });

  test('items tied on dives order by name ignoring case', () async {
    // Binary order would put C before b.
    for (final id in ['C', 'A', 'b']) {
      await equipment(id, 'other');
    }
    await dive('d1', 1);
    for (final id in ['C', 'A', 'b']) {
      await link('d1', id);
    }

    final ranking = await repository.getMostUsedGear();
    expect(ranking.map((r) => r.id), ['A', 'b', 'C']);
  });

  test('a corrupt provenance loop hides none of its members', () async {
    for (final id in ['a', 'b', 'self', 'part']) {
      await equipment(id, 'other');
    }
    await dive('d1', 1);
    // A sync merge can leave a via loop; GearTree promotes a member to root.
    await linkVia('d1', 'a', 'b');
    await linkVia('d1', 'b', 'a');
    await linkVia('d1', 'self', 'self');
    await linkVia('d1', 'part', 'self');

    final ranking = await repository.getMostUsedGear();
    expect(ranking.map((r) => r.id).toSet(), {'a', 'b', 'self', 'part'});
  });

  test(
    'an orphaned part does not hide an assembly on the dive another way',
    () async {
      await equipment('reg', 'regulator');
      await equipment('hose', 'other');
      await dive('d1', 1);
      // The regulator rides only the tank; its gear-list row is gone, so the
      // hose is an orphan the dive's gear tree shows as top-level gear.
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(
              id: 'k1',
              diveId: 'd1',
            ).copyWith(regulatorEquipmentId: const Value('reg')),
          );
      await linkVia('d1', 'hose', 'reg');

      final ranking = await repository.getMostUsedGear();
      expect(ranking.map((r) => r.id).toSet(), {'reg', 'hose'});
    },
  );
}
