import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';

import '../../../../helpers/test_database.dart';

/// A resync from the original file stamps and stages only the rows whose
/// values it changed (issue #5529). The dive, its source row and its
/// cylinders resolve whole-row by clock, so a fresh stamp on a row the file
/// left as it was makes this device's copy beat an edit made on another
/// device that has not synced yet.
void main() {
  late AppDatabase db;
  late DiveReimportService service;

  setUp(() async {
    db = await setUpTestDatabase();
    service = DiveReimportService(db: db);
  });

  tearDown(tearDownTestDatabase);

  const diveId = 'dive-1';

  Future<void> seedDive() async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: 1000,
            notes: const Value('great viz'),
            createdAt: 1000,
            updatedAt: 1000,
          ),
        );
    final at = DateTime.utc(2026, 9, 3);
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-1'),
            diveId: const Value(diveId),
            isPrimary: const Value(true),
            sourceFormat: const Value('uddf'),
            sourceFileName: const Value('log.uddf'),
            importedAt: Value(at),
            createdAt: Value(at),
          ),
        );
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'tank-a',
            diveId: diveId,
            tankOrder: const Value(0),
            startPressure: const Value(200),
          ),
        );
    // A stage the diver added in the editor: no source, and at an order the
    // file never names, so the resync leaves it alone.
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'divers-stage',
            diveId: diveId,
            tankOrder: const Value(3),
            tankName: const Value('Stage'),
          ),
        );
  }

  Map<String, dynamic> fileDive() => {
    'maxDepth': 18.0,
    'avgDepth': 11.0,
    'tanks': [
      {'order': 0, 'startPressure': 200.0, 'endPressure': 60.0},
    ],
  };

  Future<void> resync() async {
    final result = await service.applyReimport(
      diveId: diveId,
      diveData: fileDive(),
      now: DateTime(2026, 9, 3),
    );
    expect(result.updated, isTrue);
  }

  Future<String?> hlcOf(String table, String id) async =>
      (await db
              .customSelect(
                'SELECT hlc FROM $table WHERE id = ?',
                variables: [Variable.withString(id)],
              )
              .getSingle())
          .read<String?>('hlc');

  Future<Set<String>> pending(String entityType) async => {
    for (final r in await db.select(db.syncRecords).get())
      if (r.entityType == entityType) r.recordId,
  };

  test('a resync that changes something stages what it changed', () async {
    await seedDive();

    await resync();

    expect(await pending('dives'), {diveId});
    expect(await pending('diveTanks'), contains('tank-a'));
    expect(await pending('diveDataSources'), {'src-1'});
  });

  test('a cylinder the diver added is neither attributed, stamped nor '
      'staged', () async {
    await seedDive();
    final before = await hlcOf('dive_tanks', 'divers-stage');

    await resync();

    expect(await pending('diveTanks'), isNot(contains('divers-stage')));
    expect(await hlcOf('dive_tanks', 'divers-stage'), before);
    final stage = await (db.select(
      db.diveTanks,
    )..where((t) => t.id.equals('divers-stage'))).getSingle();
    expect(stage.sourceId, isNull);
  });

  test('a resync that changes nothing stamps and stages nothing on the '
      'dive, its source or its cylinders', () async {
    await seedDive();
    await resync();
    await db.customStatement('DELETE FROM sync_records');
    final dive = await hlcOf('dives', diveId);
    final source = await hlcOf('dive_data_sources', 'src-1');
    final tank = await hlcOf('dive_tanks', 'tank-a');

    await resync();

    expect(await pending('dives'), isEmpty);
    expect(await pending('diveDataSources'), isEmpty);
    expect(await pending('diveTanks'), isEmpty);
    expect(await hlcOf('dives', diveId), dive);
    expect(await hlcOf('dive_data_sources', 'src-1'), source);
    expect(await hlcOf('dive_tanks', 'tank-a'), tank);
  });

  test('a resync of an air-integrated dive leaves the dive row alone when '
      'nothing on it changed', () async {
    // The pressure series sync as rows of their own; stamping the dive for
    // them would let this device's copy beat another device's newer edit.
    await seedDive();
    Map<String, dynamic> airIntegrated() => {
      ...fileDive(),
      'profile': [
        for (final (t, depth, bar) in [(0, 0.0, 200.0), (600, 18.0, 60.0)])
          {
            'timestamp': t,
            'depth': depth,
            'allTankPressures': [
              {'tankIndex': 0, 'pressure': bar},
            ],
          },
      ],
    };
    Future<void> resyncAirIntegrated() => service.applyReimport(
      diveId: diveId,
      diveData: airIntegrated(),
      now: DateTime(2026, 9, 3),
    );
    await resyncAirIntegrated();
    expect(
      await db.select(db.tankPressureSeries).get(),
      isNotEmpty,
      reason: 'the file\'s pressures were written',
    );
    await db.customStatement('DELETE FROM sync_records');
    final dive = await hlcOf('dives', diveId);

    await resyncAirIntegrated();

    expect(await pending('dives'), isEmpty);
    expect(await hlcOf('dives', diveId), dive);
  });
}
