import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_merge_repository.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/tank_shared_computers.dart';

import '../../../../helpers/test_database.dart';

/// Issue #6410: the lists of computers on a cylinder and on a dive follow a
/// computer record that is merged into another.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    for (final id in const ['main', 'kept', 'twin', 'third']) {
      await db.customStatement(
        'INSERT INTO dive_computers (id, name, created_at, updated_at) '
        'VALUES (?, ?, 1, 1)',
        [id, id],
      );
    }
  });
  tearDown(() => tearDownTestDatabase());

  Future<void> dive(String id) => db.customStatement(
    'INSERT INTO dives (id, dive_date_time, computer_id, created_at, '
    "updated_at) VALUES (?, 1, 'main', 1, 1)",
    [id],
  );

  Future<void> tank(String id, String diveId, String owner, String? shared) =>
      db.customStatement(
        'INSERT INTO dive_tanks (id, dive_id, computer_id, '
        'shared_computer_ids) VALUES (?, ?, ?, ?)',
        [id, diveId, owner, shared],
      );

  Future<DiveTank> tankOf(String id) =>
      (db.select(db.diveTanks)..where((t) => t.id.equals(id))).getSingle();

  Future<void> merge() => DiveComputerMergeRepository().mergeComputers(
    survivorId: 'kept',
    duplicateIds: ['twin'],
  );

  test('a cylinder lists the kept record once, and never its own '
      'computer', () async {
    await dive('d');
    await tank('moved', 'd', 'main', '["twin","third"]');
    await tank('both', 'd', 'main', '["kept","twin"]');
    await tank('own', 'd', 'kept', '["twin"]');
    await merge();

    Future<List<String>?> sharers(String id) async =>
        decodeSharedComputerIds((await tankOf(id)).sharedComputerIds);
    expect(await sharers('moved'), ['kept', 'third']);
    expect(await sharers('both'), ['kept']);
    expect(await sharers('own'), isEmpty);
    // An edit to the row, which a peer's copy from before must not undo.
    expect((await tankOf('moved')).hlc, isNotNull);
  });

  test('a cylinder that names none of them is left alone', () async {
    await dive('d');
    await tank('other', 'd', 'main', '["third"]');
    await tank('unrecorded', 'd', 'main', null);
    await tank('unreadable', 'd', 'main', 'twin');
    await merge();

    for (final (id, shared) in const [
      ('other', '["third"]'),
      ('unrecorded', null),
      ('unreadable', 'twin'),
    ]) {
      final row = await tankOf(id);
      expect(row.sharedComputerIds, shared, reason: id);
      expect(row.hlc, isNull, reason: id);
    }
  });

  test('the removed cylinders of a dive move too, each once', () async {
    await dive('d');
    await const RemovedCylinders(
      reconciled: {'source'},
      removed: [
        RemovedCylinder(tankOrder: 1, sourceTankIndex: 1, computerId: 'kept'),
        RemovedCylinder(tankOrder: 1, sourceTankIndex: 1, computerId: 'twin'),
        RemovedCylinder(tankOrder: 2, sourceTankIndex: 2, computerId: 'third'),
      ],
    ).write(db, SyncRepository(database: db), diveId: 'd', now: 1);
    await merge();

    final record = await RemovedCylinders.read(db, 'd');
    expect(record.reconciled, {'source'});
    expect(
      [for (final c in record.removed) (c.computerId, c.sourceTankIndex)],
      [('kept', 1), ('third', 2)],
    );
  });

  test('a dive that names the record in a list alone is counted and '
      'restamped', () async {
    await dive('shared');
    await tank('t', 'shared', 'main', '["twin"]');
    await dive('removed');
    await const RemovedCylinders(
      removed: [RemovedCylinder(tankOrder: 1, computerId: 'twin')],
    ).write(db, SyncRepository(database: db), diveId: 'removed', now: 1);
    await dive('neither');

    final repository = DiveComputerMergeRepository();
    expect(
      await repository.affectedDiveIds(
        survivorId: 'kept',
        duplicateIds: ['twin'],
      ),
      {'shared', 'removed'},
    );
    await merge();
    final stamped = {
      for (final d in await db.select(db.dives).get())
        if (d.updatedAt > 1) d.id,
    };
    expect(stamped, {'shared', 'removed'});
  });
}
