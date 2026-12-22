import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/bulk_dive_edit_service.dart';
import 'package:submersion/features/dive_log/domain/entities/bulk_edit_request.dart';
import 'package:submersion/features/dive_log/domain/entities/bulk_edit_snapshot.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';

import '../../../../helpers/test_database.dart';

/// Bulk edit and the table editor mark the computer-written values they set,
/// as the dive page's Save does, so a re-parse keeps them (issue #4909).
void main() {
  late AppDatabase db;
  late BulkDiveEditService service;
  late DiveRepository diveRepo;

  setUp(() async {
    db = await setUpTestDatabase();
    diveRepo = DiveRepository();
    service = BulkDiveEditService(
      diveRepo,
      BuddyRepository(),
      SpeciesRepository(),
    );
    for (final (id, gfLow) in [('d1', 30), ('d2', 40)]) {
      await diveRepo.createDive(
        domain.Dive(
          id: id,
          dateTime: DateTime(2026, 1, 1),
          gradientFactorLow: gfLow,
        ),
      );
    }
  });

  tearDown(tearDownTestDatabase);

  Future<Map<String, String?>> marks() async => {
    for (final row in await db.select(db.dives).get())
      row.id: row.handSetFields,
  };

  test('marks a set value on the dives it changed', () async {
    await service.apply(
      const BulkEditRequest(
        diveIds: ['d1', 'd2'],
        scalars: DivesCompanion(gradientFactorLow: Value(40)),
      ),
    );
    expect(await marks(), {'d1': '["gradientFactorLow"]', 'd2': null});
  });

  test('a value that is not computer-written marks nothing', () async {
    await service.apply(
      const BulkEditRequest(
        diveIds: ['d1'],
        scalars: DivesCompanion(rating: Value(4)),
      ),
    );
    expect(await marks(), {'d1': null, 'd2': null});
  });

  test('undo takes the mark back', () async {
    final snapshot = await service.apply(
      const BulkEditRequest(
        diveIds: ['d1'],
        scalars: DivesCompanion(gradientFactorLow: Value(50)),
      ),
    );
    await service.undo(snapshot);
    expect(await marks(), {'d1': null, 'd2': null});
  });

  // A cylinder value the edit sets is the diver's too (issue #5057).
  group('cylinders', () {
    setUp(() async {
      for (final (diveId, tankId, o2) in [
        ('d1', 't1', 21.0),
        ('d2', 't2', 32.0),
      ]) {
        await db
            .into(db.diveTanks)
            .insert(
              DiveTanksCompanion.insert(
                id: tankId,
                diveId: diveId,
                o2Percent: Value(o2),
                volume: const Value(12),
              ),
            );
      }
    });

    Future<Map<String, String?>> tankMarks() async => {
      for (final row in await db.select(db.diveTanks).get())
        row.id: row.handSetFields,
    };

    Future<BulkEditSnapshot> setSpecs(
      domain.DiveTank specs,
      Set<TankSpecField> fields,
    ) => service.apply(
      BulkEditRequest(
        diveIds: const ['d1', 'd2'],
        ops: [TankSpecsOp(specs: specs, fields: fields)],
      ),
    );

    test('a spec edit marks the gas mix on the cylinders it changed', () async {
      await setSpecs(
        const domain.DiveTank(id: 'spec', gasMix: domain.GasMix(o2: 32)),
        {TankSpecField.gasMix},
      );
      expect(await tankMarks(), {'t1': '["gasMix"]', 't2': null});
    });

    test('a spec edit marks the volume it changed', () async {
      await setSpecs(const domain.DiveTank(id: 'spec', volume: 15), {
        TankSpecField.volume,
      });
      expect(await tankMarks(), {'t1': '["volume"]', 't2': '["volume"]'});
    });

    // A large log's selection holds more cylinders than one statement can
    // bind, so the marks are written a chunk at a time.
    test('marks every cylinder of a large selection', () async {
      await db.batch((batch) {
        batch.insertAll(db.diveTanks, [
          for (var i = 0; i < 1000; i++)
            DiveTanksCompanion.insert(
              id: 'extra-$i',
              diveId: 'd1',
              volume: const Value(12),
            ),
        ]);
      });

      await setSpecs(const domain.DiveTank(id: 'spec', volume: 15), {
        TankSpecField.volume,
      });

      final marks = (await tankMarks()).values.toSet();
      expect(marks, {'["volume"]'});
    });

    test('a value no parse writes marks nothing', () async {
      await setSpecs(const domain.DiveTank(id: 'spec', name: 'Primary'), {
        TankSpecField.name,
      });
      expect(await tankMarks(), {'t1': null, 't2': null});
    });

    test('undo takes the cylinder mark back', () async {
      final snapshot = await setSpecs(
        const domain.DiveTank(id: 'spec', gasMix: domain.GasMix(o2: 32)),
        {TankSpecField.gasMix},
      );
      await service.undo(snapshot);
      expect(await tankMarks(), {'t1': null, 't2': null});
    });

    test('added or replaced cylinders are not marked', () async {
      for (final mode in [BulkCollectionMode.add, BulkCollectionMode.replace]) {
        await service.apply(
          BulkEditRequest(
            diveIds: const ['d1'],
            ops: [
              TanksOp(
                mode: mode,
                tanks: const [
                  domain.DiveTank(id: 'new', gasMix: domain.GasMix(o2: 50)),
                ],
              ),
            ],
          ),
        );
      }
      final rows = await (db.select(
        db.diveTanks,
      )..where((t) => t.diveId.equals('d1'))).get();
      expect(rows, isNotEmpty);
      expect([for (final r in rows) r.handSetFields], everyElement(isNull));
    });
  });
}
