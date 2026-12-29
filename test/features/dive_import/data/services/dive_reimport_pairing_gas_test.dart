import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart'
    show GasMix;

import '../../../../helpers/test_database.dart';

/// A resync never pairs a file cylinder with a stored one breathing another
/// gas. The editor numbers the cylinders left after a removal from 0, while
/// Subsurface, MacDive, DL7 and Ratio number the file's by position, so after
/// a removal every `order` after it names the wrong stored cylinder; when
/// every cylinder was filled to the same pressure, nothing else told them
/// apart, and the resync wrote each file gas onto its neighbour.
void main() {
  late AppDatabase db;
  const diveId = 'dive-1';

  setUp(() async {
    db = await setUpTestDatabase();
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: 1000,
            createdAt: 1000,
            updatedAt: 1000,
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  Future<void> seed(String id, int order, double o2, {String? handSetFields}) =>
      db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(
              id: id,
              diveId: diveId,
              tankOrder: Value(order),
              o2Percent: Value(o2),
              startPressure: const Value(200),
              handSetFields: Value(handSetFields),
            ),
          );

  Future<DiveTank> row(String id) =>
      (db.select(db.diveTanks)..where((t) => t.id.equals(id))).getSingle();

  Future<List<DiveTank>> rows() =>
      (db.select(db.diveTanks)..where((t) => t.diveId.equals(diveId))).get();

  Map<String, dynamic> fileTank(int order, double o2, double end) => {
    'order': order,
    'gasMix': GasMix(o2: o2),
    'startPressure': 200.0,
    'endPressure': end,
  };

  // Air, EAN32 and EAN50, all filled to 200 bar.
  final file = {
    'tanks': [fileTank(0, 21, 60), fileTank(1, 32, 70), fileTank(2, 50, 120)],
  };

  test('after the diver removed the first cylinder, the others keep their '
      'own gas and take their own pressures', () async {
    // The diver removed the air cylinder: EAN32 and EAN50 were renumbered
    // 0 and 1.
    await seed('tank-32', 0, 32);
    await seed('tank-50', 1, 50);
    await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
      DivesCompanion(
        removedCylinders: Value(
          const RemovedCylinders(reconciled: {''}).withRemoved([
            const RemovedCylinder(tankOrder: 0, startPressure: 200),
          ]).encode(),
        ),
      ),
    );

    await DiveReimportService(db: db).applyReimport(
      diveId: diveId,
      diveData: file,
      now: DateTime(2026, 12, 12),
    );

    final ean32 = await row('tank-32');
    expect(ean32.o2Percent, 32);
    expect(ean32.endPressure, 70);
    final ean50 = await row('tank-50');
    expect(ean50.o2Percent, 50);
    expect(ean50.endPressure, 120);
    // The air cylinder the diver removed stays removed.
    expect(await rows(), hasLength(2));
  });

  test(
    'after the diver reordered the cylinders, each keeps its own gas',
    () async {
      // The diver moved EAN50 ahead of EAN32 in the editor; the file still
      // lists EAN32 first.
      await seed('tank-50', 0, 50);
      await seed('tank-32', 1, 32);

      await DiveReimportService(db: db).applyReimport(
        diveId: diveId,
        diveData: {
          'tanks': [fileTank(0, 32, 70), fileTank(1, 50, 120)],
        },
        now: DateTime(2026, 12, 12),
      );

      expect((await row('tank-32')).o2Percent, 32);
      expect((await row('tank-32')).endPressure, 70);
      expect((await row('tank-50')).o2Percent, 50);
      expect((await row('tank-50')).endPressure, 120);
    },
  );

  test('a gas a parser fix corrects still reaches the cylinder its start '
      'pressure names', () async {
    // The import read 21 %; the fixed parser reads 32 %. The start pressure
    // still says which cylinder it is.
    await seed('tank-0', 0, 21);

    await DiveReimportService(db: db).applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [fileTank(0, 32, 70)],
      },
      now: DateTime(2026, 12, 12),
    );

    final fixed = await row('tank-0');
    expect(fixed.o2Percent, 32);
    expect(fixed.endPressure, 70);
    expect(await rows(), hasLength(1));
  });

  test('a gas a parser fix corrects on one of two cylinders of one mix '
      'reaches it by order when the file gives no start pressures', () async {
    // Both imported as air; the fixed parser reads the second as EAN32. The
    // file lists air too, so the stored mixes alone look like a shifted
    // order, but no stored cylinder breathes EAN32: a mix changed.
    await seed('tank-0', 0, 21);
    await seed('tank-1', 1, 21);

    await DiveReimportService(db: db).applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'order': 0, 'gasMix': const GasMix(o2: 21), 'endPressure': 60.0},
          {'order': 1, 'gasMix': const GasMix(o2: 32), 'endPressure': 70.0},
        ],
      },
      now: DateTime(2026, 12, 12),
    );

    final fixed = await row('tank-1');
    expect(fixed.o2Percent, 32);
    expect(fixed.endPressure, 70);
    expect((await row('tank-0')).endPressure, 60);
    expect(await rows(), hasLength(2));
  });

  test('a cylinder a parser fix finds ahead of the others is added after '
      'them, never at a number a stored cylinder holds', () async {
    await seed('tank-air', 0, 21);
    await seed('tank-32', 1, 32);
    await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
      DivesCompanion(
        removedCylinders: Value(
          const RemovedCylinders(reconciled: {''}).encode(),
        ),
      ),
    );

    await DiveReimportService(db: db).applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          fileTank(0, 80, 150),
          fileTank(1, 21, 60),
          fileTank(2, 32, 70),
        ],
      },
      now: DateTime(2026, 12, 12),
    );

    expect((await row('tank-air')).endPressure, 60);
    expect((await row('tank-32')).endPressure, 70);
    final all = await rows();
    expect(all, hasLength(3));
    final added = all.singleWhere((r) => r.o2Percent == 80);
    expect(added.tankOrder, 3);
    expect({for (final r in all) r.tankOrder}, hasLength(3));
  });

  test(
    'a stored mix the diver corrected by hand still pairs by order',
    () async {
      // Analysed at 31 % and marked: the corrected mix is no contradiction.
      await seed('tank-0', 0, 21);
      await seed('tank-1', 1, 31, handSetFields: '["gasMix"]');
      await seed('tank-2', 2, 50);

      await DiveReimportService(db: db).applyReimport(
        diveId: diveId,
        diveData: file,
        now: DateTime(2026, 12, 12),
      );

      final corrected = await row('tank-1');
      expect(corrected.o2Percent, 31);
      expect(corrected.endPressure, 70);
    },
  );

  test('the preview pairs the cylinders as the resync does, so a value the '
      'diver chose to replace is replaced', () async {
    // A removed cylinder whose gas the file does not list turns the gas
    // evidence off for the resync; a preview that left the removed
    // cylinders out would pair by gas and offer another cylinder's value.
    await seed('tank-32', 0, 32, handSetFields: '["endPressure"]');
    await seed('tank-50', 1, 50);
    await (db.update(db.diveTanks)..where((t) => t.id.equals('tank-32'))).write(
      const DiveTanksCompanion(endPressure: Value(99)),
    );
    await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
      DivesCompanion(
        removedCylinders: Value(
          const RemovedCylinders(reconciled: {''}).withRemoved([
            const RemovedCylinder(tankOrder: 2, startPressure: 200),
          ]).encode(),
        ),
      ),
    );
    final swapped = {
      'tanks': [fileTank(0, 50, 120), fileTank(1, 32, 70)],
    };
    final service = DiveReimportService(db: db);

    final changes = await service.previewHandSetChanges(
      diveId: diveId,
      diveData: swapped,
    );
    await service.applyReimport(
      diveId: diveId,
      diveData: swapped,
      now: DateTime(2026, 12, 12),
      replaceHandSet: changes,
    );

    final marked = changes.whereType<CylinderHandSetChange>().toList();
    expect(marked, hasLength(1));
    final replaced = await row(marked.single.tankId);
    expect(replaced.handSetFields, anyOf(isNull, '[]'));
    expect(replaced.endPressure, isNot(99));
  });
}
