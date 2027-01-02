import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/features/dive_import/data/services/health_export_candidates.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    await db.customSelect('SELECT 1').get();
    for (final id in ['a', 'b']) {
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

  tearDown(() => db.close());

  Future<void> addDive(
    String id, {
    String diverId = 'a',
    DateTime? at,
    bool planned = false,
    bool draft = false,
    String? importSource,
    String? computerId,
    String? siteId,
    String? hlc,
    int updatedAt = 10,
  }) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diverId: Value(diverId),
          diveDateTime: (at ?? DateTime.utc(2024, 6, 2)).millisecondsSinceEpoch,
          isPlanned: Value(planned),
          isDraft: Value(draft),
          importSource: Value(importSource),
          computerId: Value(computerId),
          siteId: Value(siteId),
          hlc: Value(hlc),
          createdAt: 1,
          updatedAt: updatedAt,
        ),
      );

  test('lists the diver\'s dives Health may hold, oldest first', () async {
    await addDive('late', at: DateTime.utc(2024, 6, 3), updatedAt: 30);
    await addDive('early', at: DateTime.utc(2024, 6, 2), updatedAt: 20);
    await addDive('before', at: DateTime.utc(2024, 5, 31));
    await addDive('other', diverId: 'b');
    await addDive('planned', planned: true);
    await addDive('draft', draft: true);
    await addDive('watch', importSource: 'appleWatch');
    await addDive(
      'garmin',
      importSource: 'garmin',
      at: DateTime.utc(2024, 6, 4),
    );

    final candidates = await readHealthExportCandidates(
      db,
      diverId: 'a',
      since: DateTime.utc(2024, 6, 1),
    );

    expect(candidates, [
      (id: 'early', syncVersion: 20000000),
      (id: 'late', syncVersion: 30000000),
      (id: 'garmin', syncVersion: 10000000),
    ]);
  });

  test('leaves out dives an Apple Watch also recorded', () async {
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: 'watch',
            name: 'Apple Watch',
            manufacturer: const Value('Apple'),
            model: const Value('Apple Watch'),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await addDive('watched', computerId: 'watch');
    await addDive('plain', at: DateTime.utc(2024, 6, 3));

    final candidates = await readHealthExportCandidates(
      db,
      diverId: 'a',
      since: DateTime.utc(2024, 6, 1),
    );

    expect(candidates.map((c) => c.id), ['plain']);
  });

  for (final model in ['Apple Watch', 'Apple Apple Watch']) {
    test('leaves out a dive with a recording named "$model"', () async {
      // The name is all that is left once the computer is deleted.
      await addDive('watched');
      await addDive('plain', at: DateTime.utc(2024, 6, 3));
      for (final (dive, name) in [('watched', model), ('plain', 'Perdix')]) {
        await db
            .into(db.diveDataSources)
            .insert(
              DiveDataSourcesCompanion.insert(
                id: 'src-$dive',
                diveId: dive,
                computerModel: Value(name),
                importedAt: DateTime.utc(2024),
                createdAt: DateTime.utc(2024),
              ),
            );
      }

      final candidates = await readHealthExportCandidates(
        db,
        diverId: 'a',
        since: DateTime.utc(2024, 6, 1),
      );

      expect(candidates.map((c) => c.id), ['plain']);
    });
  }

  test('versions a dive by its HLC and its site\'s', () async {
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion.insert(
            id: 'reef',
            name: 'Reef',
            hlc: Value(const Hlc(3000, 2, 'n').toString()),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await addDive(
      'd1',
      siteId: 'reef',
      hlc: const Hlc(1000, 0, 'n').toString(),
    );
    await addDive(
      'd2',
      at: DateTime.utc(2024, 6, 3),
      hlc: const Hlc(1000, 9, 'n').toString(),
      updatedAt: 999999,
    );

    final candidates = await readHealthExportCandidates(
      db,
      diverId: 'a',
      since: DateTime.utc(2024, 6, 1),
    );

    expect(candidates, [
      (id: 'd1', syncVersion: 3000000002),
      (id: 'd2', syncVersion: 1000000009),
    ]);
  });
}
