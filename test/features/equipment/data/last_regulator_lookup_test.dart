import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';

import '../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  setUp(() async {
    db = await setUpTestDatabase();
  });
  tearDown(tearDownTestDatabase);

  test('returns the regulator from the newest dive using the preset', () async {
    Future<void> dive(String id, int ms, String preset, String? reg) async {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: id,
              diveDateTime: ms,
              createdAt: ms,
              updatedAt: ms,
            ),
          );
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(id: 't-$id', diveId: id).copyWith(
              presetName: Value(preset),
              regulatorEquipmentId: Value(reg),
            ),
          );
    }

    // The regulator ids are foreign keys, so the items must exist.
    for (final id in ['reg-a', 'reg-b', 'reg-c']) {
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: id,
              name: id,
              type: 'regulator',
              createdAt: 1,
              updatedAt: 1,
            ),
          );
    }
    await dive('old', 1000, 'al80', 'reg-a');
    await dive('new', 2000, 'al80', 'reg-b');
    await dive('newest-unset', 3000, 'al80', null);
    await dive('other', 4000, 'hp100', 'reg-c');

    final repo = EquipmentRepository();
    expect(await repo.getLastRegulatorsForPreset('al80'), ['reg-b']);
    expect(await repo.getLastRegulatorsForPreset('hp100'), ['reg-c']);
    expect(await repo.getLastRegulatorsForPreset('lp85'), isEmpty);
  });

  // Issue #5166: a plan can be dated months ahead.
  test('a logged dive regulator comes before a later plan one', () async {
    Future<void> dive(
      String id,
      int ms,
      String reg, {
      bool planned = false,
    }) async {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: id,
              diveDateTime: ms,
              createdAt: ms,
              updatedAt: ms,
            ).copyWith(isPlanned: Value(planned)),
          );
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(id: 't-$id', diveId: id).copyWith(
              presetName: const Value('al80'),
              regulatorEquipmentId: Value(reg),
            ),
          );
    }

    for (final id in ['reg-logged', 'reg-planned']) {
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: id,
              name: id,
              type: 'regulator',
              createdAt: 1,
              updatedAt: 1,
            ),
          );
    }
    await dive('logged', 1000, 'reg-logged');
    await dive('plan', 2000, 'reg-planned', planned: true);

    expect(await EquipmentRepository().getLastRegulatorsForPreset('al80'), [
      'reg-logged',
    ]);
  });

  test('skips a regulator that has since left the kit (#3210)', () async {
    // Prefilling a new tank with gear retired or sold would put it back in
    // use; the newest pairing still in the kit wins instead.
    Future<void> reg(
      String id, {
      String status = 'active',
      bool active = true,
    }) => db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: id,
            name: id,
            type: 'regulator',
            createdAt: 1,
            updatedAt: 1,
          ).copyWith(status: Value(status), isActive: Value(active)),
        );
    Future<void> dive(String id, int ms, String r) async {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: id,
              diveDateTime: ms,
              createdAt: ms,
              updatedAt: ms,
            ),
          );
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(id: 't-$id', diveId: id).copyWith(
              presetName: const Value('al80'),
              regulatorEquipmentId: Value(r),
            ),
          );
    }

    await reg('kept');
    await reg('retired', status: 'retired', active: false);
    await reg('sold', status: 'sold', active: false);
    await reg('legacy', active: false);
    // Rented for one trip (#3326).
    await reg('rented', status: 'rental', active: false);
    await dive('e', 5000, 'rented');
    await dive('a', 1000, 'kept');
    await dive('b', 2000, 'retired');
    await dive('c', 3000, 'sold');
    await dive('d', 4000, 'legacy');

    final repo = EquipmentRepository();
    expect(await repo.getLastRegulatorsForPreset('al80'), ['kept']);

    // One the diver keeps with their own gear is offered like any other.
    await reg('shop', status: 'rental');
    await dive('f', 6000, 'shop');
    expect(await repo.getLastRegulatorsForPreset('al80'), ['shop']);
  });

  group('scoped to one diver (#5233)', () {
    // A diver must never be handed a regulator that is not theirs: they
    // cannot see it in the picker, and could not have breathed from it.
    setUp(() async {
      for (final id in ['alice', 'bob']) {
        await db
            .into(db.divers)
            .insert(
              DiversCompanion.insert(
                id: id,
                name: id,
                createdAt: 1,
                updatedAt: 1,
              ),
            );
      }
    });

    Future<void> reg(String id, String owner) => db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: id,
            name: id,
            type: 'regulator',
            createdAt: 1,
            updatedAt: 1,
          ).copyWith(diverId: Value(owner)),
        );

    Future<void> dive(String id, String diver, int ms, String regId) async {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: id,
              diveDateTime: ms,
              createdAt: ms,
              updatedAt: ms,
            ).copyWith(diverId: Value(diver)),
          );
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(id: 't-$id', diveId: id).copyWith(
              presetName: const Value('al80'),
              regulatorEquipmentId: Value(regId),
            ),
          );
    }

    Future<List<String>> lastFor(String diverId) => EquipmentRepository()
        .getLastRegulatorsForPreset('al80', diverId: diverId);

    test('only reads the given diver\'s dives', () async {
      await reg('bobs-reg', 'bob');
      await dive('bob-dive', 'bob', 1000, 'bobs-reg');

      expect(await lastFor('alice'), isEmpty);
      expect(await lastFor('bob'), ['bobs-reg']);
    });

    test('the diver\'s own older dive wins over another diver\'s newer '
        'one', () async {
      await reg('alices-reg', 'alice');
      await reg('bobs-reg', 'bob');
      await dive('alice-dive', 'alice', 1000, 'alices-reg');
      await dive('bob-dive', 'bob', 2000, 'bobs-reg');

      expect(await lastFor('alice'), ['alices-reg']);
    });

    test('skips a regulator the diver cannot see, even on their own '
        'dive', () async {
      // The tank the bug wrote: Alice's dive carrying Bob's regulator.
      // Prefilling from it would hand Alice Bob's gear on every new tank.
      await reg('alices-reg', 'alice');
      await reg('bobs-reg', 'bob');
      await dive('alice-old', 'alice', 1000, 'alices-reg');
      await dive('alice-bugged', 'alice', 2000, 'bobs-reg');

      expect(await lastFor('alice'), ['alices-reg']);
    });

    test('keeps a regulator shared with the diver', () async {
      await reg('bobs-reg', 'bob');
      await db
          .into(db.equipmentShares)
          .insert(
            EquipmentSharesCompanion.insert(
              id: 'share-1',
              equipmentId: 'bobs-reg',
              diverId: 'alice',
              createdAt: 1,
            ),
          );
      await dive('alice-dive', 'alice', 1000, 'bobs-reg');

      expect(await lastFor('alice'), ['bobs-reg']);
    });

    test('drops a hidden extra regulator but keeps a visible first', () async {
      await reg('alices-reg', 'alice');
      await reg('bobs-reg', 'bob');
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: 'alice-dive',
              diveDateTime: 1000,
              createdAt: 1000,
              updatedAt: 1000,
            ).copyWith(diverId: const Value('alice')),
          );
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(
              id: 't-alice',
              diveId: 'alice-dive',
            ).copyWith(
              presetName: const Value('al80'),
              regulatorEquipmentId: const Value('alices-reg'),
              extraRegulatorIds: const Value('["bobs-reg"]'),
            ),
          );

      expect(await lastFor('alice'), ['alices-reg']);
    });
  });

  group('every regulator on the tank (#3375)', () {
    Future<void> reg(String id, {String status = 'active'}) => db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: id,
            name: id,
            type: 'regulator',
            createdAt: 1,
            updatedAt: 1,
          ).copyWith(
            status: Value(status),
            isActive: Value(status == 'active'),
          ),
        );
    Future<void> dive(String id, int ms, String first, String? extras) async {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: id,
              diveDateTime: ms,
              createdAt: ms,
              updatedAt: ms,
            ),
          );
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(id: 't-$id', diveId: id).copyWith(
              presetName: const Value('d12'),
              regulatorEquipmentId: Value(first),
              extraRegulatorIds: Value(extras),
            ),
          );
    }

    test('returns the first and the extras, in order', () async {
      await reg('r1');
      await reg('r2');
      await dive('a', 1000, 'r1', '["r2"]');
      expect(await EquipmentRepository().getLastRegulatorsForPreset('d12'), [
        'r1',
        'r2',
      ]);
    });

    test('drops a regulator that has left the kit', () async {
      await reg('r1');
      await reg('r2', status: 'retired');
      await dive('a', 1000, 'r1', '["r2"]');
      expect(await EquipmentRepository().getLastRegulatorsForPreset('d12'), [
        'r1',
      ]);
    });

    test('a tank whose regulators all left the kit falls back to an older '
        'one', () async {
      await reg('r1');
      await reg('r2', status: 'sold');
      await reg('r3', status: 'retired');
      await dive('old', 1000, 'r1', null);
      await dive('new', 2000, 'r2', '["r3"]');
      expect(await EquipmentRepository().getLastRegulatorsForPreset('d12'), [
        'r1',
      ]);
    });

    test('a tank with extras but no first regulator is still read', () async {
      // Normalised on every local write, but a synced row can arrive this
      // way; its extras are still the regulators on that cylinder.
      await reg('r1');
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: 'a',
              diveDateTime: 1000,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(id: 't-a', diveId: 'a').copyWith(
              presetName: const Value('d12'),
              extraRegulatorIds: const Value('["r1"]'),
            ),
          );
      expect(await EquipmentRepository().getLastRegulatorsForPreset('d12'), [
        'r1',
      ]);
    });
  });
}
