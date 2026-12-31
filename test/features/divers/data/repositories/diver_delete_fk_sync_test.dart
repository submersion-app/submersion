import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';

import '../../../../helpers/test_database.dart';

/// Deleting a diver nulls the `computer_id` that other divers' dives and
/// data sources still point at, so the DELETE of that diver's computers
/// does not violate the FK.
///
/// Those rows are synced. Clearing them with raw SQL leaves `updated_at`
/// and the HLC where they were and marks nothing pending, so the change
/// never reaches a peer: the peer keeps the old computerId, and its next
/// last-writer-wins update carries that stale reference back. The series
/// tables next to these statements already stamp and mark; these have to
/// as well.
void main() {
  late DiverRepository repository;
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiverRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> insertDiver(String id, {bool isDefault = false}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: Value(id),
            name: Value(id),
            isDefault: Value(isDefault),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion(
            id: Value('settings-$id'),
            diverId: Value(id),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<int> pendingCountFor(String entityType, String recordId) async {
    final row = await db
        .customSelect(
          "SELECT COUNT(*) AS n FROM sync_records WHERE entity_type = ? "
          "AND record_id = ? AND sync_status = 'pending'",
          variables: [Variable<String>(entityType), Variable<String>(recordId)],
        )
        .getSingle();
    return row.read<int>('n');
  }

  test("a foreign dive's cleared computer is stamped and marked", () async {
    await insertDiver('diver-a');
    await insertDiver('diver-b');
    const stale = 1000;
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: 'comp-a',
            name: 'Perdix',
            diverId: const Value('diver-a'),
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    // Bob's dive, logged against Alice's computer.
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'dive-b',
            diverId: const Value('diver-b'),
            computerId: const Value('comp-a'),
            diveDateTime: stale,
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-b',
            diveId: 'dive-b',
            computerId: const Value('comp-a'),
            importedAt: DateTime.fromMillisecondsSinceEpoch(stale),
            createdAt: DateTime.fromMillisecondsSinceEpoch(stale),
          ),
        );

    await repository.deleteDiverWithReassignment('diver-a');

    final dive = await db
        .customSelect(
          "SELECT computer_id, updated_at FROM dives WHERE id = 'dive-b'",
        )
        .getSingle();
    expect(dive.readNullable<String>('computer_id'), isNull);
    expect(
      dive.read<int>('updated_at'),
      greaterThan(stale),
      reason: 'a peer cannot see a change that did not move updated_at',
    );
    expect(await pendingCountFor('dives', 'dive-b'), 1);

    // dive_data_sources carries no updated_at and no hlc: it is a clockless
    // child that syncs with its parent dive (entityHasUpdatedAt is false for
    // it), so what has to move is the parent's pending mark, above.
    final source = await db
        .customSelect(
          "SELECT computer_id FROM dive_data_sources WHERE id = 'src-b'",
        )
        .getSingle();
    expect(source.readNullable<String>('computer_id'), isNull);
  });

  test("a surviving ownerless dive's cylinder linked to the diver's gear "
      'is cleared and staged', () async {
    // An ownerless dive's cylinder carries Alice's gear on both tank links.
    // Gear on another profile's dive is handed over instead of deleted
    // (issue #2852), but an ownerless dive names no heir, so removing Alice
    // still deletes this gear; the links on the surviving tank must be
    // cleared (the cylinder link had no action before v210 and failed the
    // delete) and reach peers as a pending tank.
    await insertDiver('diver-a');
    await insertDiver('diver-b');
    const stale = 1000;
    for (final (id, type) in [('cyl-a', 'tank'), ('reg-a', 'regulator')]) {
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: id,
              name: id,
              type: type,
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
    }
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'dive-b',
            diveDateTime: stale,
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(id: 'tank-b', diveId: 'dive-b').copyWith(
            equipmentId: const Value('cyl-a'),
            regulatorEquipmentId: const Value('reg-a'),
            // An extra regulator of the deleted diver's too (#3375).
            extraRegulatorIds: const Value('["reg-a"]'),
          ),
        );

    await repository.deleteDiverWithReassignment('diver-a');

    final tank = await db
        .customSelect(
          'SELECT equipment_id, regulator_equipment_id, extra_regulator_ids '
          "FROM dive_tanks WHERE id = 'tank-b'",
        )
        .getSingle();
    expect(tank.readNullable<String>('equipment_id'), isNull);
    expect(tank.readNullable<String>('regulator_equipment_id'), isNull);
    expect(tank.readNullable<String>('extra_regulator_ids'), isNull);
    expect(await pendingCountFor('diveTanks', 'tank-b'), 1);
    expect(
      await pendingCountFor('dives', 'dive-b'),
      0,
      reason:
          'the pending tank is exported on its own; re-stamping the '
          'dive would let this copy overwrite newer edits to it',
    );
  });

  test(
    'a fill card another profile filled from is handed over to it',
    () async {
      // The card was shared with Bob and is no longer; his dive still names it
      // (issue #6093), as a cylinder or a regulator would keep it.
      await insertDiver('diver-a');
      await insertDiver('diver-b');
      const stale = 1000;
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: 'card-a',
              name: 'Nitrox card',
              type: 'fillCard',
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: 'dive-b',
              diverId: const Value('diver-b'),
              diveDateTime: stale,
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(id: 'tank-b', diveId: 'dive-b').copyWith(
              fillCardId: const Value('card-a'),
              fillCardFills: const Value(2),
            ),
          );

      await repository.deleteDiverWithReassignment('diver-a');

      final row = await db
          .customSelect(
            'SELECT t.fill_card_fills, e.diver_id FROM dive_tanks t '
            'JOIN equipment e ON e.id = t.fill_card_id',
          )
          .getSingle();
      expect(row.data, {'fill_card_fills': 2, 'diver_id': 'diver-b'});
    },
  );

  test("a profile's tank keeps its links to gear handed over to it", () async {
    // Bob's cylinder carries Alice's gear on both tank links, so deleting
    // Alice hands that gear to Bob (issue #2852) and the links stay.
    await insertDiver('diver-a');
    await insertDiver('diver-b');
    const stale = 1000;
    for (final (id, type) in [('cyl-a', 'tank'), ('reg-a', 'regulator')]) {
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: id,
              name: id,
              type: type,
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
    }
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'dive-b',
            diverId: const Value('diver-b'),
            diveDateTime: stale,
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(id: 'tank-b', diveId: 'dive-b').copyWith(
            equipmentId: const Value('cyl-a'),
            regulatorEquipmentId: const Value('reg-a'),
          ),
        );

    await repository.deleteDiverWithReassignment('diver-a');

    final tank = await db
        .customSelect(
          'SELECT equipment_id, regulator_equipment_id FROM dive_tanks '
          "WHERE id = 'tank-b'",
        )
        .getSingle();
    expect(tank.readNullable<String>('equipment_id'), 'cyl-a');
    expect(tank.readNullable<String>('regulator_equipment_id'), 'reg-a');
    final owners = await db
        .customSelect(
          "SELECT diver_id FROM equipment WHERE id IN ('cyl-a', 'reg-a')",
        )
        .get();
    expect(
      owners.map((r) => r.read<String>('diver_id')),
      everyElement('diver-b'),
    );
  });

  test("a foreign dive's tank naming the diver's computer is cleared "
      'and staged', () async {
    // Bob's tank was attributed to Alice's computer. Deleting Alice deletes
    // her computers, and the FK's ON DELETE SET NULL would clear the tank
    // with no clock: peers would never learn of it.
    await insertDiver('diver-a');
    await insertDiver('diver-b');
    const stale = 1000;
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: 'comp-a',
            name: 'Perdix',
            diverId: const Value('diver-a'),
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'dive-b',
            diverId: const Value('diver-b'),
            diveDateTime: stale,
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'tank-b',
            diveId: 'dive-b',
          ).copyWith(computerId: const Value('comp-a')),
        );
    // Alice's own dive and tank go with her: staging the tank first would
    // export an upsert for a row the same delete removes.
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'dive-a',
            diverId: const Value('diver-a'),
            diveDateTime: stale,
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'tank-a',
            diveId: 'dive-a',
          ).copyWith(computerId: const Value('comp-a')),
        );

    await repository.deleteDiverWithReassignment('diver-a');

    final tank = await db
        .customSelect(
          "SELECT computer_id, hlc FROM dive_tanks WHERE id = 'tank-b'",
        )
        .getSingle();
    expect(tank.readNullable<String>('computer_id'), isNull);
    expect(tank.readNullable<String>('hlc'), isNotNull);
    expect(await pendingCountFor('diveTanks', 'tank-b'), 1);
    expect(await pendingCountFor('dives', 'dive-b'), 0);
    expect(await pendingCountFor('diveTanks', 'tank-a'), 0);
  });

  test('a cleared data source marks its own dive pending', () async {
    // The dive itself never referenced the computer, so only the source
    // clear can be what publishes this change.
    await insertDiver('diver-a');
    await insertDiver('diver-b');
    const stale = 1000;
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: 'comp-a',
            name: 'Perdix',
            diverId: const Value('diver-a'),
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'dive-c',
            diverId: const Value('diver-b'),
            diveDateTime: stale,
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-c',
            diveId: 'dive-c',
            computerId: const Value('comp-a'),
            importedAt: DateTime.fromMillisecondsSinceEpoch(stale),
            createdAt: DateTime.fromMillisecondsSinceEpoch(stale),
          ),
        );

    await repository.deleteDiverWithReassignment('diver-a');

    final source = await db
        .customSelect(
          "SELECT computer_id FROM dive_data_sources WHERE id = 'src-c'",
        )
        .getSingle();
    expect(source.readNullable<String>('computer_id'), isNull);
    expect(await pendingCountFor('dives', 'dive-c'), 1);
  });

  test(
    'a surviving legacy dive_profiles row does not block the delete',
    () async {
      // The v183 rung drops dive_profiles only once its rows have moved into
      // the series table, so a device whose pack threw still carries it, and
      // its computer_id FK has no ON DELETE action. A row of that table on
      // another diver's dive fails `DELETE FROM dive_computers` with
      // SqliteException(787) and rolls the whole delete back, so the diver can
      // never be deleted on that device. DiveComputerRepository.deleteComputer
      // guards the same statement the same way (#823).
      await db.customStatement(
        'CREATE TABLE dive_profiles ('
        'id TEXT NOT NULL PRIMARY KEY, '
        'dive_id TEXT NOT NULL REFERENCES dives (id) ON DELETE CASCADE, '
        'computer_id TEXT REFERENCES dive_computers (id), '
        'timestamp INTEGER NOT NULL, '
        'depth REAL NOT NULL)',
      );
      await insertDiver('diver-a');
      await insertDiver('diver-b');
      const stale = 1000;
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion.insert(
              id: 'comp-a',
              name: 'Perdix',
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: 'dive-b',
              diverId: const Value('diver-b'),
              diveDateTime: stale,
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db.customStatement(
        'INSERT INTO dive_profiles (id, dive_id, computer_id, timestamp, depth) '
        'VALUES (?, ?, ?, ?, ?)',
        ['dp-b', 'dive-b', 'comp-a', 0, 1.0],
      );

      await repository.deleteDiverWithReassignment('diver-a');

      expect(
        await db
            .customSelect("SELECT id FROM divers WHERE id = 'diver-a'")
            .get(),
        isEmpty,
      );
      final profile = await db
          .customSelect(
            "SELECT computer_id FROM dive_profiles WHERE id = 'dp-b'",
          )
          .getSingle();
      expect(profile.readNullable<String>('computer_id'), isNull);
    },
  );

  test('a dive of the deleted diver is not marked pending', () async {
    // It is about to be deleted with its diver; marking it pending would
    // publish a row that no longer exists.
    await insertDiver('diver-a');
    const stale = 1000;
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: 'comp-a',
            name: 'Perdix',
            diverId: const Value('diver-a'),
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'dive-a',
            diverId: const Value('diver-a'),
            computerId: const Value('comp-a'),
            diveDateTime: stale,
            createdAt: stale,
            updatedAt: stale,
          ),
        );

    await repository.deleteDiverWithReassignment('diver-a');

    expect(await pendingCountFor('dives', 'dive-a'), 0);
  });
}
