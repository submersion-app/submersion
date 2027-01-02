import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_import/data/services/dive_export_facts.dart';
import 'package:submersion/features/divers/data/repositories/diver_weight_entry_repository.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    await db.customSelect('SELECT 1').get();
  });

  tearDown(() => db.close());

  Future<void> addDive(
    String id, {
    String? computerId,
    String? siteId,
    String? hlc,
    String? diverId,
    int updatedAt = 4242,
  }) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diveDateTime: 0,
          computerId: Value(computerId),
          siteId: Value(siteId),
          hlc: Value(hlc),
          diverId: Value(diverId),
          createdAt: 1,
          updatedAt: updatedAt,
        ),
      );

  Future<void> addSite(String id, {String? hlc, int updatedAt = 1}) => db
      .into(db.diveSites)
      .insert(
        DiveSitesCompanion.insert(
          id: id,
          name: id,
          hlc: Value(hlc),
          createdAt: 1,
          updatedAt: updatedAt,
        ),
      );

  Future<void> addComputer(String id, String manufacturer, String model) => db
      .into(db.diveComputers)
      .insert(
        DiveComputersCompanion.insert(
          id: id,
          name: model,
          manufacturer: Value(manufacturer),
          model: Value(model),
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  Future<void> addSource(String diveId, String? computerId, {String? model}) =>
      db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: 'src-$diveId-$computerId',
              diveId: diveId,
              computerId: Value(computerId),
              computerModel: Value(model),
              importedAt: DateTime.utc(2024),
              createdAt: DateTime.utc(2024),
            ),
          );

  test('reads the version of a dive from a dive computer', () async {
    await addComputer('perdix', 'Shearwater', 'Perdix');
    await addDive('d1', computerId: 'perdix');

    final facts = await readDiveExportFacts(db, 'd1');

    expect(facts!.syncVersion, 4242 * 1000000);
    expect(facts.recordedByAppleWatch, isFalse);
  });

  test('takes the version from the HLC, not the editing clock', () async {
    await addDive(
      'd1',
      hlc: const Hlc(1000, 5, 'node').toString(),
      updatedAt: 999999,
    );

    expect((await readDiveExportFacts(db, 'd1'))!.syncVersion, 1000000005);
  });

  test('moves the version with a later edit of the site', () async {
    await addSite('reef', hlc: const Hlc(2000, 1, 'node').toString());
    await addDive(
      'd1',
      siteId: 'reef',
      hlc: const Hlc(1000, 5, 'node').toString(),
    );

    expect((await readDiveExportFacts(db, 'd1'))!.syncVersion, 2000000001);
  });

  test('keeps the dive version when the site changed earlier', () async {
    await addSite('reef', updatedAt: 10);
    await addDive(
      'd1',
      siteId: 'reef',
      hlc: const Hlc(1000, 5, 'node').toString(),
    );

    expect((await readDiveExportFacts(db, 'd1'))!.syncVersion, 1000000005);
  });

  test('sees an Apple Watch that recorded the dive', () async {
    await addComputer('watch', 'Apple', 'Apple Watch');
    await addDive('d1', computerId: 'watch');

    expect((await readDiveExportFacts(db, 'd1'))!.recordedByAppleWatch, isTrue);
  });

  test('sees an Apple Watch merged in as another source', () async {
    await addComputer('perdix', 'Shearwater', 'Perdix');
    await addComputer('watch', 'Apple', 'Apple Watch');
    await addDive('d1', computerId: 'perdix');
    await addSource('d1', 'perdix');
    await addSource('d1', 'watch');

    expect((await readDiveExportFacts(db, 'd1'))!.recordedByAppleWatch, isTrue);
  });

  test('reads the diver the dive belongs to', () async {
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'ann',
            name: 'Ann',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await addDive('d1', diverId: 'ann');
    await addDive('d2');

    expect((await readDiveExportFacts(db, 'd1'))!.diverId, 'ann');
    expect((await readDiveExportFacts(db, 'd2'))!.diverId, isNull);
  });

  test('names the weight changed last among those of one day', () async {
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'ann',
            name: 'Ann',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    final weights = DiverWeightEntryRepository(db);
    // Whichever way the ids sort, the later change wins.
    for (final (id, updated) in [('a', 2), ('b', 3), ('c', 1)]) {
      await db
          .into(db.diverWeightEntries)
          .insert(
            DiverWeightEntriesCompanion.insert(
              id: id,
              diverId: 'ann',
              measuredAt: -Duration.millisecondsPerDay * 2,
              weightKg: 70,
              createdAt: 1,
              updatedAt: updated,
            ),
          );
    }
    await addDive('d1', diverId: 'ann');

    expect((await readDiveExportFacts(db, 'd1'))!.energyRevision, 'weight:b:3');
    expect(
      (await weights.entryAtOrBefore(
        'ann',
        DateTime.fromMillisecondsSinceEpoch(0),
      ))!.id,
      'b',
    );
  });

  test('names a weight of the day over one stored with its time', () async {
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'ann',
            name: 'Ann',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    for (final (id, at, updated) in [
      ('released', DateTime(1969, 12, 30, 8), 1),
      ('today', DateTime(1969, 12, 30), 2),
    ]) {
      await db
          .into(db.diverWeightEntries)
          .insert(
            DiverWeightEntriesCompanion.insert(
              id: id,
              diverId: 'ann',
              measuredAt: at.millisecondsSinceEpoch,
              weightKg: 70,
              createdAt: 1,
              updatedAt: updated,
            ),
          );
    }
    await addDive('d1', diverId: 'ann');

    expect(
      (await readDiveExportFacts(db, 'd1'))!.energyRevision,
      'weight:today:2',
    );
  });

  test('names a weight logged later on the day of the dive', () async {
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'ann',
            name: 'Ann',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    for (final (id, at) in [
      ('older', DateTime(2026, 5, 1)),
      ('evening', DateTime(2026, 6, 1, 18)),
      ('next', DateTime(2026, 6, 2)),
    ]) {
      await db
          .into(db.diverWeightEntries)
          .insert(
            DiverWeightEntriesCompanion.insert(
              id: id,
              diverId: 'ann',
              measuredAt: at.millisecondsSinceEpoch,
              weightKg: 70,
              createdAt: 1,
              updatedAt: 1,
            ),
          );
    }
    await addDive('d1', diverId: 'ann');
    await db
        .update(db.dives)
        .write(
          DivesCompanion(
            diveDateTime: Value(
              DateTime.utc(2026, 6, 1, 10).millisecondsSinceEpoch,
            ),
          ),
        );

    expect(
      (await readDiveExportFacts(db, 'd1'))!.energyRevision,
      'weight:evening:1',
    );
  });

  test('sees an Apple Watch whose computer was deleted, by its name', () async {
    await addComputer('perdix', 'Shearwater', 'Perdix');
    await addDive('d1', computerId: 'perdix');
    await addSource('d1', 'perdix');
    expect(
      (await readDiveExportFacts(db, 'd1'))!.recordedByAppleWatch,
      isFalse,
    );

    await addSource('d1', null, model: 'Apple Watch');

    expect((await readDiveExportFacts(db, 'd1'))!.recordedByAppleWatch, isTrue);
  });

  group('energy imported from Apple Health', () {
    setUp(() async {
      await addComputer('perdix', 'Shearwater', 'Perdix');
      await addComputer('watch', 'Apple', 'Apple Watch');
      await addDive('d1', computerId: 'perdix');
      await DiveEnergyRepository(db).upsertImported(
        diveId: 'd1',
        activeKilocalories: 150,
        sourceId: 'workout-1',
        sourceName: 'Apple Watch',
      );
    });

    Future<String?> revision() async =>
        (await readDiveExportFacts(db, 'd1'))!.energyRevision;

    test('marks the dive as one Health has', () async {
      expect(await revision(), 'external');

      await addSource('d1', 'perdix');
      await addSource('d1', 'watch');
      expect(await revision(), 'external');
    });

    test('no longer does once its recording has left the dive', () async {
      // A split or a removal on another device reaches this one as a deleted
      // source, while the energy is this device's own.
      await addSource('d1', 'perdix');

      expect(await revision(), isNull);
    });

    for (final model in ['Apple Watch', 'Apple Apple Watch']) {
      test('still does after the computer was deleted, as "$model"', () async {
        await addSource('d1', 'perdix');
        await addSource('d1', null, model: model);

        expect(await revision(), 'external');
      });
    }
  });

  test('reads the facts of many dives at once, leaving out the gone', () async {
    await addComputer('watch', 'Apple', 'Apple Watch');
    await addDive('d1', hlc: const Hlc(1000, 5, 'node').toString());
    await addDive('d2', computerId: 'watch');

    final facts = await readDiveExportFactsFor(db, ['d1', 'd2', 'gone']);

    expect(facts.keys, unorderedEquals(['d1', 'd2']));
    expect(facts['d1']!.syncVersion, 1000000005);
    expect(facts['d1']!.recordedByAppleWatch, isFalse);
    expect(facts['d2']!.recordedByAppleWatch, isTrue);
  });

  test('is null for a dive that is gone', () async {
    expect(await readDiveExportFacts(db, 'gone'), isNull);
  });
}
