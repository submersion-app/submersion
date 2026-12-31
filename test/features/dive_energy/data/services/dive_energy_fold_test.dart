import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_energy/data/services/dive_energy_fold.dart';

import '../../../../helpers/test_database.dart';

/// Active energy through a combine of dives done one after another.
void main() {
  late AppDatabase db;
  late DiveEnergyRepository energy;

  setUp(() async {
    db = await setUpTestDatabase();
    energy = DiveEnergyRepository();
    for (final id in ['a', 'b', 'merged']) {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: id,
              diveDateTime: 0,
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    }
  });

  tearDown(tearDownTestDatabase);

  Future<void> imported(String diveId, double kcal) => energy.upsertImported(
    diveId: diveId,
    activeKilocalories: kcal,
    sourceId: 'com.apple.workout',
    sourceName: 'Apple Watch',
  );

  test('a newer import wins when both rows have the same provenance', () async {
    await imported('a', 120);
    await imported('b', 180);
    final rows = await db.select(db.diveEnergyRecords).get();
    final older = rows
        .singleWhere((r) => r.diveId == 'a')
        .copyWith(updatedAt: 1);
    final newer = rows
        .singleWhere((r) => r.diveId == 'b')
        .copyWith(updatedAt: 2);
    final ranked = [older, newer]..sort(DiveEnergyRepository.compareRows);
    expect(ranked.first.activeKilocalories, 180);
  });

  Future<void> estimated(String diveId, double kcal) => energy.upsertEstimate(
    diveId: diveId,
    activeKilocalories: kcal,
    method: 'met',
    algorithmVersion: '1',
    inputs: const {},
    parameters: const {},
  );

  /// The combined dive's calories by provenance.
  Future<Map<String, double>> carried() async {
    await DiveEnergyFold(db).carry(
      rows: await DiveEnergyFold.read(db, ['a', 'b']),
      segmentIds: ['a', 'b'],
      toDiveId: 'merged',
      now: 9,
    );
    return {
      for (final r in await energy.candidatesForDive('merged'))
        r.provenance.name: r.activeKilocalories,
    };
  }

  test('adds up what the segments recorded', () async {
    await imported('a', 120);
    await imported('b', 80);

    expect(await carried(), {'imported': 200});
  });

  test('counts a segment that only has an estimate', () async {
    await imported('a', 120);
    await estimated('b', 60);

    expect(await carried(), {'imported': 180});
  });

  test('leaves estimates alone to be made again for the whole dive', () async {
    await estimated('a', 50);
    await estimated('b', 60);

    expect(await carried(), isEmpty);
  });

  test("keeps the diver's correction apart from what was recorded", () async {
    await imported('a', 120);
    await imported('b', 80);
    await energy.setManualOverride(diveId: 'a', activeKilocalories: 300);

    expect(await carried(), {'imported': 200, 'manual': 380});
  });

  test('gives a combined dive nothing its segments lacked', () async {
    await energy.setManualOverride(diveId: 'merged', activeKilocalories: 5);

    expect(await carried(), {'manual': 5});
  });
}
