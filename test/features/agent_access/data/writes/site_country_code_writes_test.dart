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

/// A site whose country text was stored without its code (an import) gets
/// the code when an agent writes the same country again.
void main() {
  late AppDatabase db;
  late WriteCatalog writes;

  Future<void> site(String id, {String? country, String? code}) => db
      .into(db.diveSites)
      .insert(
        DiveSitesCompanion.insert(
          id: id,
          name: id,
          createdAt: kSeedTime,
          updatedAt: kSeedTime,
          diverId: const Value(kDiverA),
          country: Value(country),
          countryCode: Value(code),
        ),
      );

  Future<String?> storedCode(String id) async => (await (db.select(
    db.diveSites,
  )..where((s) => s.id.equals(id))).getSingle()).countryCode;

  Future<WritePlan> preview(Map<String, Object?> fields) =>
      WritePlanner(
        writes: writes,
        records: RecordCatalog(RecordRepositories()),
      ).preview(
        db,
        ChangeSet.parse({
          'label': 'Country codes',
          'operations': [
            {'op': 'update', 'entity': 'sites', 'id': 's1', 'fields': fields},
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

  test('the same country fills a missing code', () async {
    await site('s1', country: 'BQ');

    final plan = await preview({'country': 'BQ'});

    expect(plan.unchanged, isEmpty);
    final change = plan.items.single.fields['country_code']!;
    expect(change.oldValue, isNull);
    expect(change.newValue, 'BQ');
    expect(change.indirect, isTrue);
    await apply(plan);
    expect(await storedCode('s1'), 'BQ');
  });

  test('the same country with its code stored is unchanged', () async {
    await site('s1', country: 'Bonaire', code: 'BQ');

    final plan = await preview({'country': 'Bonaire'});

    expect(plan.items, isEmpty);
    expect(plan.unchanged, hasLength(1));
  });

  test('a stored code the text cannot read is kept', () async {
    // A geocoder's code for a name the recognizer does not know.
    await site('s1', country: 'Korea', code: 'KR');

    final plan = await preview({'country': 'Korea'});

    expect(plan.unchanged, hasLength(1));
    expect(await storedCode('s1'), 'KR');
  });

  test('a new country shows its new code', () async {
    await site('s1', country: 'Italy', code: 'IT');

    final plan = await preview({'country': 'Malta'});

    expect(plan.items.single.fields['country_code']?.newValue, 'MT');
    await apply(plan);
    expect(await storedCode('s1'), 'MT');
  });
}
