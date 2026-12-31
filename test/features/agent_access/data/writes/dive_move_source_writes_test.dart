import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/records/record_catalog.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/change_set.dart';
import 'package:submersion/features/agent_access/data/writes/write_applier.dart';
import 'package:submersion/features/agent_access/data/writes/write_catalog.dart';
import 'package:submersion/features/agent_access/data/writes/write_planner.dart';
import 'package:submersion/features/agent_access/domain/write_confirmer.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';

class _Allow implements WriteConfirmer {
  @override
  Future<bool> confirm(WriteConfirmation request) async => true;
}

/// An agent moving a dive moves it as Settings > Fix dive times and the
/// editor's Save do: its primary source's window goes with it (#3655), and
/// the new start is the diver's, so a resync keeps it.
void main() {
  late AppDatabase db;
  late WriteCatalog writes;
  const t = kSeedTime;
  const entry = 1710408600000; // 2024-03-14T09:30:00Z
  const hour = 3600000;

  Future<void> seed() async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd1',
            diverId: const Value(kDiverA),
            diveDateTime: entry,
            createdAt: t,
            updatedAt: t,
            entryTime: const Value(entry),
            exitTime: const Value(entry + hour),
            runtime: const Value(3600),
          ),
        );
    for (final (id, primary) in [('primary', true), ('other', false)]) {
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion(
              id: Value(id),
              diveId: const Value('d1'),
              isPrimary: Value(primary),
              entryTime: Value(
                DateTime.fromMillisecondsSinceEpoch(entry, isUtc: true),
              ),
              exitTime: Value(
                DateTime.fromMillisecondsSinceEpoch(entry + hour, isUtc: true),
              ),
              importedAt: Value(DateTime.fromMillisecondsSinceEpoch(t)),
              createdAt: Value(DateTime.fromMillisecondsSinceEpoch(t)),
            ),
          );
    }
  }

  Future<void> moveByTwoHours() async {
    final plan =
        await WritePlanner(
          writes: writes,
          records: RecordCatalog(RecordRepositories()),
        ).preview(
          db,
          ChangeSet.parse({
            'label': 'Move',
            'operations': [
              {
                'op': 'update',
                'entity': 'dives',
                'id': 'd1',
                'fields': {'date_time': '2024-03-14T11:30:00Z'},
              },
            ],
          }),
          resolveDiver: (id) async => id ?? kDiverA,
        );
    await WriteApplier(
      catalog: writes,
      changeLog: ChangeLogRepository(),
      confirmer: _Allow(),
      confirmEnabled: () => false,
      afterDiveWrites: (_) {},
    ).apply(db, plan);
  }

  Future<DiveDataSourcesData> source(String id) => (db.select(
    db.diveDataSources,
  )..where((s) => s.id.equals(id))).getSingle();

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    await seedTwoDivers(db);
    writes = WriteCatalog(RecordRepositories());
    await seed();
  });

  tearDown(() => tearDownTestDatabase());

  test('moves the primary source window with the dive', () async {
    await moveByTwoHours();

    final dive = await (db.select(
      db.dives,
    )..where((d) => d.id.equals('d1'))).getSingle();
    expect(dive.entryTime, entry + 2 * hour);
    final primary = await source('primary');
    expect(primary.entryTime!.millisecondsSinceEpoch, entry + 2 * hour);
    expect(primary.exitTime!.millisecondsSinceEpoch, entry + 3 * hour);
    // Another computer's clock is its own and stays where it was.
    expect((await source('other')).entryTime!.millisecondsSinceEpoch, entry);
  });

  test('marks the moved start as set by hand, as the editor does', () async {
    await moveByTwoHours();

    final dive = await (db.select(
      db.dives,
    )..where((d) => d.id.equals('d1'))).getSingle();
    expect(
      HandSetMarks.decode(dive.handSetFields),
      contains(HandSetField.entryTime.name),
    );
  });

  test('marks the moved source pending for sync', () async {
    await db.delete(db.syncRecords).go();

    await moveByTwoHours();

    final pending = await db.select(db.syncRecords).get();
    expect({
      for (final r in pending) '${r.entityType}/${r.recordId}',
    }, containsAll(['dives/d1', 'diveDataSources/primary']));
    expect(
      pending.where((r) => r.recordId == 'other'),
      isEmpty,
      reason: 'a source that did not move is not restamped',
    );
  });
}
