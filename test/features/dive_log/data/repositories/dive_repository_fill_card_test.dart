import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart'
    show AppDatabase, DiversCompanion;
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_share_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

import '../../../../helpers/fill_cards.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../../../helpers/write_after_read.dart';

/// The fill card a dive's tank names, through the dive repository (issue
/// #6093).
void main() {
  late AppDatabase db;
  late DiveRepository dives;
  late EquipmentRepository gear;
  late WriteAfterRead other;

  setUp(() async {
    other = WriteAfterRead();
    db = await setUpInterceptedTestDatabase(other);
    dives = DiveRepository();
    gear = EquipmentRepository();
    for (final id in ['ann', 'bob']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: id,
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    }
    await gear.createEquipment(fillCard(id: 'mine', diverId: 'ann'));
    await gear.createEquipment(fillCard(id: 'theirs', diverId: 'bob'));
    await gear.createEquipment(
      const EquipmentItem(
        id: 'reg',
        diverId: 'ann',
        name: 'Reg',
        type: EquipmentType.regulator,
      ),
    );
  });
  tearDown(tearDownTestDatabase);

  Dive dive(DiveTank tank) => createTestDiveWithBottomTime(
    id: 'd1',
  ).copyWith(diverId: 'ann', tanks: [tank]);

  Future<(String?, int?)> stored() async {
    final row = await db
        .customSelect(
          'SELECT fill_card_id, fill_card_fills FROM dive_tanks '
          'WHERE dive_id = ?',
          variables: [Variable.withString('d1')],
        )
        .getSingle();
    return (
      row.readNullable<String>('fill_card_id'),
      row.readNullable<int>('fill_card_fills'),
    );
  }

  test('a tank keeps its card and fills through every read and edit', () async {
    await dives.createDive(
      dive(const DiveTank(id: 't', fillCardId: 'mine', fillCardFills: 2)),
    );
    final loaded = (await dives.getDiveById('d1'))!;
    expect(loaded.tanks.single.fillCardId, 'mine');
    expect(loaded.tanks.single.fillCardFills, 2);
    final listed = (await dives.getDivesByIds(['d1'])).single;
    expect(listed.tanks.single.fillCardId, 'mine');
    expect(listed.tanks.single.fillCardFills, 2);

    await dives.updateDive(
      loaded.copyWith(tanks: [loaded.tanks.single.copyWith(endPressure: 60)]),
    );
    expect(await stored(), ('mine', 2));

    await dives.updateDive(
      loaded.copyWith(
        tanks: [loaded.tanks.single.copyWith(clearFillCard: true)],
      ),
    );
    expect(await stored(), (null, null));
  });

  test('a card deleted or unshared while a dive is saved leaves no gap '
      'between the check and the write', () async {
    // The check's last read is the one of the shares.
    void meanwhile(String write) => other.arm(
      after: (sql, args) =>
          sql.contains('equipment_shares') && args.contains('fillCard'),
      writes: [write],
    );
    const tank = DiveTank(id: 't', fillCardId: 'mine', fillCardFills: 1);
    meanwhile("DELETE FROM equipment WHERE id = 'mine'");
    await dives.createDive(dive(tank));
    expect(await stored(), ('mine', 1));

    await dives.updateDive(dive(tank.copyWith(clearFillCard: true)));
    meanwhile("DELETE FROM equipment WHERE id = 'mine'");
    await dives.updateDive(dive(tank));
    expect(await stored(), ('mine', 1));
  });

  test('a tank added in an edit stores its card', () async {
    await dives.createDive(dive(const DiveTank(id: 't')));
    final loaded = (await dives.getDiveById('d1'))!;
    await dives.updateDive(
      loaded.copyWith(
        tanks: [const DiveTank(id: 'new', fillCardId: 'mine')],
      ),
    );
    expect(await stored(), ('mine', 1));
  });

  test('a link to other gear, or another diver\'s card, is dropped', () async {
    for (final id in ['reg', 'theirs', 'nothing']) {
      await dives.createDive(
        dive(DiveTank(id: 't', fillCardId: id, fillCardFills: 1)),
      );
      expect(await stored(), (null, null), reason: id);
      await dives.deleteDive('d1');
    }
  });

  test('a hose has no card', () async {
    await dives.createDive(
      dive(
        const DiveTank(
          id: 't',
          role: TankRole.surfaceSupply,
          fillCardId: 'mine',
          fillCardFills: 1,
        ),
      ),
    );
    expect(await stored(), (null, null));
  });

  test('a shared card works, and its fills outlive the sharing', () async {
    final shares = EquipmentShareRepository();
    await shares.setShares(
      equipmentId: 'theirs',
      diverIds: {'ann'},
      actingDiverId: 'bob',
    );
    await dives.createDive(
      dive(const DiveTank(id: 't', fillCardId: 'theirs', fillCardFills: 1)),
    );
    expect(await stored(), ('theirs', 1));

    await shares.unshare(
      equipmentId: 'theirs',
      diverId: 'ann',
      actingDiverId: 'bob',
    );
    final loaded = (await dives.getDiveById('d1'))!;
    await dives.updateDive(
      loaded.copyWith(tanks: [loaded.tanks.single.copyWith(endPressure: 50)]),
    );
    // The fill happened: the card must not gain it back.
    expect(await stored(), ('theirs', 1));

    // But a new tank cannot be filled from it now.
    await dives.updateDive(
      loaded.copyWith(
        tanks: [const DiveTank(id: 'new', fillCardId: 'theirs')],
      ),
    );
    expect(await stored(), (null, null));
  });
}
