import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/records/record_catalog.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/change_set.dart';
import 'package:submersion/features/agent_access/data/writes/write_applier.dart';
import 'package:submersion/features/agent_access/data/writes/write_catalog.dart';
import 'package:submersion/features/agent_access/data/writes/write_plan.dart';
import 'package:submersion/features/agent_access/data/writes/write_planner.dart';
import 'package:submersion/features/agent_access/domain/write_confirmer.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';

class _Allow implements WriteConfirmer {
  @override
  Future<bool> confirm(WriteConfirmation request) async => true;
}

/// An agent's weather edit follows the editor's rules (#5336): a new sky
/// clears the forecast's code, and words on fetched weather make it the
/// diver's own.
void main() {
  late AppDatabase db;
  late WriteCatalog writes;
  const t = kSeedTime;
  const entry = 1710408600000; // 2024-03-14T09:30:00Z

  Future<void> dive({
    int? weatherCode = 0,
    String? cloudCover = 'clear',
    String? source = 'openMeteo',
  }) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: 'd1',
          diverId: const Value(kDiverA),
          diveDateTime: entry,
          createdAt: t,
          updatedAt: t,
          entryTime: const Value(entry),
          weatherCode: Value(weatherCode),
          cloudCover: Value(cloudCover),
          weatherSource: Value(source),
        ),
      );

  Future<Dive> row() =>
      (db.select(db.dives)..where((d) => d.id.equals('d1'))).getSingle();

  Future<WritePlan> preview(Map<String, Object?> fields) =>
      WritePlanner(
        writes: writes,
        records: RecordCatalog(RecordRepositories()),
      ).preview(
        db,
        ChangeSet.parse({
          'label': 'Weather',
          'operations': [
            {'op': 'update', 'entity': 'dives', 'id': 'd1', 'fields': fields},
          ],
        }),
        resolveDiver: (id) async => id ?? kDiverA,
      );

  Future<WriteResult> apply(WritePlan plan) => WriteApplier(
    catalog: writes,
    changeLog: ChangeLogRepository(),
    confirmer: _Allow(),
    confirmEnabled: () => false,
    afterDiveWrites: (_) {},
  ).apply(db, plan);

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    await seedTwoDivers(db);
    writes = WriteCatalog(RecordRepositories());
  });

  tearDown(() => tearDownTestDatabase());

  test('a new sky clears the forecast\'s weather code', () async {
    await dive();

    final plan = await preview({'cloud_cover': 'overcast'});
    final fields = plan.items.single.fields;
    expect(fields['weather_code']!.newValue, isNull);
    expect(fields['weather_code']!.indirect, isTrue);
    await apply(plan);

    final saved = await row();
    expect(saved.cloudCover, 'overcast');
    expect(saved.weatherCode, isNull);
  });

  test('a new precipitation clears the code too', () async {
    await dive();

    await apply(await preview({'precipitation': 'rain'}));

    expect((await row()).weatherCode, isNull);
  });

  test('a sky with the code named keeps that code', () async {
    await dive();

    await apply(await preview({'cloud_cover': 'overcast', 'weather_code': 0}));

    final saved = await row();
    expect(saved.cloudCover, 'overcast');
    expect(saved.weatherCode, 0);
  });

  test('a sky restated as stored leaves the code alone', () async {
    await dive();

    final plan = await preview({
      'cloud_cover': 'clear',
      'humidity_percent': 60,
    });
    expect(plan.items.single.fields.keys, isNot(contains('weather_code')));
    await apply(plan);

    expect((await row()).weatherCode, 0);
  });

  test('words on fetched weather make it the diver\'s own', () async {
    await dive();

    final plan = await preview({'weather_description': 'Squall at the stop'});
    expect(plan.items.single.fields['weather_source']!.newValue, 'manual');
    await apply(plan);

    final saved = await row();
    expect(saved.weatherDescription, 'Squall at the stop');
    expect(saved.weatherSource, 'manual');
  });

  test('words on the diver\'s own weather leave the source alone', () async {
    await dive(source: null);

    await apply(await preview({'weather_description': 'Calm'}));

    expect((await row()).weatherSource, isNull);
  });
}
