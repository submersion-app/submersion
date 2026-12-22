import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';

import '../../../../helpers/test_database.dart';

/// A merge, split or uncombine writes cylinders from others; a cylinder
/// keeps a mark only where its value is still the one the diver marked
/// (issue #5057), as the dive's own marks do (issue #4909).
void main() {
  late AppDatabase db;
  var clock = 0;
  Future<String> issueRowClock() async => 'clock-${++clock}';

  setUp(() async {
    db = await setUpTestDatabase();
    for (final id in ['a', 'b']) {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: id,
              diveDateTime: 1000,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
    }
  });

  tearDown(tearDownTestDatabase);

  Future<DiveTank> insert(
    String id, {
    String diveId = 'a',
    double start = 200,
    double end = 50,
    double o2 = 21,
    String? marks,
  }) async {
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: id,
            diveId: diveId,
            startPressure: Value(start),
            endPressure: Value(end),
            o2Percent: Value(o2),
            handSetFields: Value(marks),
          ),
        );
    return (db.select(db.diveTanks)..where((t) => t.id.equals(id))).getSingle();
  }

  Future<DiveTank> row(String id) =>
      (db.select(db.diveTanks)..where((t) => t.id.equals(id))).getSingle();

  Future<void> carry(Map<String, List<DiveTank>> sources) =>
      carryCylinderHandSetMarks(db, sources, issueRowClock: issueRowClock);

  test('a copied cylinder keeps the marks of the values it copied', () async {
    final source = await insert('src', o2: 32, marks: '["gasMix"]');
    await insert('copy', diveId: 'b', o2: 32);

    await carry({
      'copy': [source],
    });

    final copy = await row('copy');
    expect(copy.handSetFields, '["gasMix"]');
    expect(copy.hlc, isNotNull);
  });

  test('a value the operation recomputed loses its mark', () async {
    // Uncombine gives each half its own span of the shared cylinder.
    final source = await insert(
      'src',
      start: 200,
      end: 50,
      marks: '["endPressure","startPressure"]',
    );
    await insert('half', diveId: 'b', start: 200, end: 120);

    await carry({
      'half': [source],
    });

    expect((await row('half')).handSetFields, '["startPressure"]');
  });

  test(
    'a folded cylinder takes a mark from whichever source it matches',
    () async {
      // The first half's start and the last half's end survive a fold; the
      // first half's end-pressure mark marked a value the fold dropped.
      final first = await insert(
        'first',
        start: 200,
        end: 120,
        marks: '["endPressure","startPressure"]',
      );
      final last = await insert(
        'last',
        diveId: 'b',
        start: 115,
        end: 50,
        marks: '["endPressure"]',
      );
      await insert('folded', diveId: 'b', start: 200, end: 50);

      await carry({
        'folded': [first, last],
      });

      expect(
        (await row('folded')).handSetFields,
        '["endPressure","startPressure"]',
      );
    },
  );

  test('the target\'s own marks are replaced, not added to', () async {
    // A row written over in place: the old end-pressure mark no longer
    // matches its source's value.
    final before = await insert('t', end: 60, marks: '["endPressure"]');
    await (db.update(db.diveTanks)..where((t) => t.id.equals('t'))).write(
      const DiveTanksCompanion(endPressure: Value(80)),
    );

    await carry({
      't': [before],
    });

    expect((await row('t')).handSetFields, isNull);
  });

  test('a key a newer version wrote is carried as it is', () async {
    final source = await insert('src', marks: '["newerField"]');
    await insert('copy', diveId: 'b', start: 180);

    await carry({
      'copy': [source],
    });

    expect((await row('copy')).handSetFields, '["newerField"]');
  });

  test('a cylinder whose marks do not change is not written', () async {
    final source = await insert('src', o2: 32, marks: '["gasMix"]');
    await insert('copy', diveId: 'b', o2: 32, marks: '["gasMix"]');

    await carry({
      'copy': [source],
    });

    expect((await row('copy')).hlc, isNull);
  });
}
