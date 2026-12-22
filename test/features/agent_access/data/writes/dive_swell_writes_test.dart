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
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/write_confirmer.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';

class _Allow implements WriteConfirmer {
  @override
  Future<bool> confirm(WriteConfirmation request) async => true;
}

/// Issue #5197: an agent records a dive's swell as a height or a range, and
/// the dive keeps one shape, as visibility does (issue #4294).
void main() {
  late AppDatabase db;
  late WriteCatalog writes;
  const t = kSeedTime;
  const entry = 1710408600000; // 2024-03-14T09:30:00Z

  Future<void> dive(String id, {double? height, double? minM, double? maxM}) =>
      db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: id,
              diverId: const Value(kDiverA),
              diveDateTime: entry,
              createdAt: t,
              updatedAt: t,
              entryTime: const Value(entry),
              swellHeight: Value(height),
              swellMinMeters: Value(minM),
              swellMaxMeters: Value(maxM),
            ),
          );

  Future<Dive> row(String id) =>
      (db.select(db.dives)..where((d) => d.id.equals(id))).getSingle();

  Future<Dive> created() =>
      (db.select(db.dives)..where((d) => d.id.isNotIn(['d1']))).getSingle();

  Future<WritePlan> preview(List<Map<String, Object?>> operations) =>
      WritePlanner(
        writes: writes,
        records: RecordCatalog(RecordRepositories()),
      ).preview(
        db,
        ChangeSet.parse({'label': 'Paper log', 'operations': operations}),
        resolveDiver: (id) async => id ?? kDiverA,
      );

  Future<WriteResult> apply(WritePlan plan) => WriteApplier(
    catalog: writes,
    changeLog: ChangeLogRepository(),
    confirmer: _Allow(),
    confirmEnabled: () => false,
    afterDiveWrites: (_) {},
  ).apply(db, plan);

  Map<String, Object?> update(Map<String, Object?> fields) => {
    'op': 'update',
    'entity': 'dives',
    'id': 'd1',
    'fields': fields,
  };

  Map<String, Object?> create(Map<String, Object?> fields) => {
    'op': 'create',
    'entity': 'dives',
    'fields': {'date_time': '2024-03-14T09:30:00Z', ...fields},
  };

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    await seedTwoDivers(db);
    writes = WriteCatalog(RecordRepositories());
  });

  tearDown(() => tearDownTestDatabase());

  group('swell', () {
    test('a height clears a stored range', () async {
      await dive('d1', minM: 0.5, maxM: 1.25);

      final plan = await preview([
        update({'swell_height_m': 0.8}),
      ]);
      final fields = plan.items.single.fields;
      expect(fields['swell_min_m']!.newValue, isNull);
      expect(fields['swell_min_m']!.indirect, isTrue);
      await apply(plan);

      final saved = await row('d1');
      expect(saved.swellHeight, 0.8);
      expect(saved.swellMinMeters, isNull);
      expect(saved.swellMaxMeters, isNull);
    });

    test('a range clears a stored height', () async {
      await dive('d1', height: 0.8);

      await apply(
        await preview([
          update({'swell_min_m': 0.1, 'swell_max_m': 0.5}),
        ]),
      );

      final saved = await row('d1');
      expect(saved.swellHeight, isNull);
      expect(saved.swellMinMeters, 0.1);
      expect(saved.swellMaxMeters, 0.5);
    });

    test('a range end that crosses the stored other end is refused', () async {
      await dive('d1', minM: 0.1, maxM: 0.5);

      final plan = await preview([
        update({'swell_min_m': 0.8}),
      ]);

      expect(plan.items.single.block?.reason, BlockReason.invalidValue);
      expect(plan.items.single.block?.detail, contains('swell_max_m'));
    });

    test('a height and a range in one change are refused', () async {
      await dive('d1');

      final plan = await preview([
        update({'swell_height_m': 0.8, 'swell_min_m': 0.5}),
      ]);

      expect(plan.items.single.block?.reason, BlockReason.invalidValue);
    });

    test('a create stores a range', () async {
      await apply(
        await preview([
          create({'swell_min_m': 1.25}),
        ]),
      );

      final dive = await created();
      expect(dive.swellMinMeters, 1.25);
      expect(dive.swellMaxMeters, isNull);
    });
  });
}
