import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart'
    show GasMix;

import '../../../../helpers/test_database.dart';

/// A cylinder value the diver set by hand stays through a resync from the
/// stored file, as it does through a re-parse, unless the diver chooses the
/// file's value in the single-dive review (issue #5057).
void main() {
  late AppDatabase db;
  late DiveReimportService service;
  const diveId = 'dive-1';
  final now = DateTime(2026, 12, 6);

  setUp(() async {
    db = await setUpTestDatabase();
    service = DiveReimportService(db: db);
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
    // The back gas the diver corrected: the old import stored EAN50 and a
    // 50 bar end, the diver set trimix 18/45 and 60 bar. The start, which
    // pairs the file's cylinder with this one, is the file's.
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'back',
            diveId: diveId,
            tankOrder: const Value(0),
            startPressure: const Value(200),
            endPressure: const Value(60),
            o2Percent: const Value(18),
            hePercent: const Value(45),
            volume: const Value(12),
            handSetFields: const Value('["endPressure","gasMix"]'),
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  // The file pairs its cylinder with the stored one by order and start.
  final fileData = <String, dynamic>{
    'tanks': [
      {
        'order': 0,
        'startPressure': 200.0,
        'endPressure': 50.0,
        'gasMix': const GasMix(o2: 50),
      },
    ],
  };

  Future<DiveTank> back() =>
      (db.select(db.diveTanks)..where((t) => t.id.equals('back'))).getSingle();

  Future<void> resync({Iterable<HandSetReviewChange> replace = const []}) =>
      service.applyReimport(
        diveId: diveId,
        diveData: fileData,
        now: now,
        replaceHandSet: replace,
      );

  test('a resync keeps the values the diver set by hand', () async {
    await resync();

    final row = await back();
    expect((row.o2Percent, row.hePercent), (18.0, 45.0));
    expect(row.endPressure, 60.0);
    expect(row.handSetFields, '["endPressure","gasMix"]');
  });

  test('a value the diver did not set takes the file\'s', () async {
    await (db.update(db.diveTanks)..where((t) => t.id.equals('back'))).write(
      const DiveTanksCompanion(handSetFields: Value('["gasMix"]')),
    );

    await resync();

    final row = await back();
    expect((row.o2Percent, row.hePercent), (18.0, 45.0));
    expect(row.endPressure, 50.0);
  });

  test('the preview lists each kept value and writes nothing', () async {
    final changes = await service.previewHandSetChanges(
      diveId: diveId,
      diveData: fileData,
    );

    expect(
      [
        for (final c in changes.cast<CylinderHandSetChange>())
          (
            c.tankId,
            c.cylinderNumber,
            c.field,
            c.storedValue,
            c.parsedValue,
            c.workingPressureBar,
          ),
      ],
      [
        (
          'back',
          1,
          CylinderHandSetField.gasMix,
          (18.0, 45.0),
          (50.0, 0.0),
          null,
        ),
        ('back', 1, CylinderHandSetField.endPressure, 60.0, 50.0, null),
      ],
    );
    expect((await back()).endPressure, 60.0);
  });

  test('a value whose file value matches is not listed', () async {
    await (db.update(db.diveTanks)..where((t) => t.id.equals('back'))).write(
      const DiveTanksCompanion(endPressure: Value(50)),
    );

    final changes = await service.previewHandSetChanges(
      diveId: diveId,
      diveData: fileData,
    );

    expect(
      [for (final c in changes.cast<CylinderHandSetChange>()) c.field],
      [CylinderHandSetField.gasMix],
    );
  });

  test(
    'a value the diver chose the file for is replaced and unmarked',
    () async {
      final changes = await service.previewHandSetChanges(
        diveId: diveId,
        diveData: fileData,
      );
      final gas = changes.cast<CylinderHandSetChange>().firstWhere(
        (c) => c.field == CylinderHandSetField.gasMix,
      );

      await resync(replace: [gas]);

      final row = await back();
      expect((row.o2Percent, row.hePercent), (50.0, 0.0));
      expect(row.endPressure, 60.0);
      expect(row.handSetFields, '["endPressure"]');
    },
  );

  test(
    'a replace whose stored value changed since the preview is kept',
    () async {
      final changes = await service.previewHandSetChanges(
        diveId: diveId,
        diveData: fileData,
      );
      // A sync lands another value before the diver confirms.
      await (db.update(db.diveTanks)..where((t) => t.id.equals('back'))).write(
        const DiveTanksCompanion(o2Percent: Value(21), hePercent: Value(35)),
      );

      await resync(replace: changes);

      final row = await back();
      expect((row.o2Percent, row.hePercent), (21.0, 35.0));
      // The end pressure the preview showed is still stored: replaced.
      expect(row.endPressure, 50.0);
      expect(row.handSetFields, '["gasMix"]');
    },
  );

  test(
    'a dive with a second source lists no cylinder and keeps them',
    () async {
      for (final (id, primary) in [('src-1', true), ('src-2', false)]) {
        await db
            .into(db.diveDataSources)
            .insert(
              DiveDataSourcesCompanion.insert(
                id: id,
                diveId: diveId,
                isPrimary: Value(primary),
                importedAt: now,
                createdAt: now,
              ),
            );
      }

      final changes = await service.previewHandSetChanges(
        diveId: diveId,
        diveData: fileData,
      );
      await resync();

      expect(changes, isEmpty);
      final row = await back();
      expect((row.o2Percent, row.hePercent), (18.0, 45.0));
      expect(row.endPressure, 60.0);
    },
  );

  // A file import whose parser gave no order stored every cylinder at 0:
  // each is numbered by its place, as the dive page numbers it.
  test('cylinders that share an order are numbered by their place', () async {
    await (db.update(db.diveTanks)..where((t) => t.id.equals('back'))).write(
      const DiveTanksCompanion(handSetFields: Value('["gasMix"]')),
    );
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'stage',
            diveId: diveId,
            tankOrder: const Value(0),
            startPressure: const Value(180),
            o2Percent: const Value(21),
            hePercent: const Value(35),
            handSetFields: const Value('["gasMix"]'),
          ),
        );

    final changes = await service.previewHandSetChanges(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'startPressure': 200.0, 'gasMix': const GasMix(o2: 50)},
          {'startPressure': 180.0, 'gasMix': const GasMix(o2: 32)},
        ],
      },
    );

    expect(
      [
        for (final c in changes.cast<CylinderHandSetChange>())
          (c.tankId, c.cylinderNumber),
      ],
      [('back', 1), ('stage', 2)],
    );
  });

  test('dive and cylinder changes are listed together, dive first', () async {
    await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
      const DivesCompanion(
        maxDepth: Value(30),
        handSetFields: Value('["maxDepth"]'),
      ),
    );

    final changes = await service.previewHandSetChanges(
      diveId: diveId,
      diveData: {...fileData, 'maxDepth': 31.5},
    );

    expect(changes.first, isA<HandSetChange>());
    expect(changes.skip(1), everyElement(isA<CylinderHandSetChange>()));
    expect(changes, hasLength(3));
  });
}
