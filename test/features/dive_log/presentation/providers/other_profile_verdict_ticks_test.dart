import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/query/domain/query_json.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/courses/data/repositories/course_requirement_repository.dart';
import 'package:submersion/features/courses/domain/entities/course_requirement.dart';
import 'package:submersion/features/courses/presentation/providers/course_requirement_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_list_count_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_summary_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/debug_log_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../../../helpers/test_log_file_service.dart';

/// Another profile's service and deco verdicts are worked out for each query,
/// not mirrored into the caches the active diver's queries follow. So its
/// list has to follow the tables those verdicts come from, or a synced
/// schedule leaves the old rows and counts on screen.
void main() {
  late AppDatabase db;

  final overdue = ConditionNode(
    FieldPath(['gear', 'serviceDue']),
    QueryOp.eq,
    const EnumValue('overdue'),
  );

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      "INSERT INTO divers (id,name,created_at,updated_at) "
      "VALUES ('me','Me',1,1),('other','Other',1,1)",
    );
    await db.customStatement(
      "INSERT INTO courses (id,diver_id,name,agency,start_date,created_at,"
      "updated_at) VALUES ('c','other','Course','padi',1,1,1)",
    );
    await db.customStatement(
      "INSERT INTO equipment (id,diver_id,name,type,created_at,updated_at) "
      "VALUES ('reg','other','Reg','regulator',1,1)",
    );
    for (final id in ['serviced', 'plain']) {
      await db.customStatement(
        "INSERT INTO dives (id,diver_id,dive_date_time,max_depth,runtime,"
        "created_at,updated_at) VALUES (?,'other',1000,20,1800,1,1)",
        [id],
      );
    }
    await db.customStatement(
      "INSERT INTO dive_equipment (dive_id,equipment_id) "
      "VALUES ('serviced','reg')",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<ProviderContainer> containerFor(QueryNode query) async {
    final c = ProviderContainer(
      overrides: [
        ...(await getBaseOverrides()).cast(),
        // The deco pass opens a container of its own for the listed diver.
        logFileServiceProvider.overrideWithValue(testLogFileService()),
      ],
    );
    addTearDown(c.dispose);
    (c.read(currentDiverIdProvider.notifier) as MockCurrentDiverIdNotifier)
            .state =
        'me';
    c.read(pushedDiveOwnerProvider.notifier).state = 'other';
    c.read(diveFilterProvider.notifier).state = DiveFilterState(query: query);
    return c;
  }

  Future<void> until(String what, Object? Function() read, Object? want) async {
    for (var i = 0; i < 300; i++) {
      if (equals(want).matches(read(), {})) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('$what stayed at ${read()}, wanted $want');
  }

  test('an overdue schedule synced for the listed diver refreshes everything '
      'that shows their filtered dives', () async {
    await CourseRequirementRepository().createRequirement(
      courseId: 'c',
      name: 'Prerequisite',
      kind: RequirementKind.diveQuery,
      targetCount: 1,
      queryJson: jsonEncode(queryNodeToJson(overdue)),
    );
    final c = await containerFor(overdue);
    final filter = c.read(diveFilterProvider);
    for (final p in <ProviderListenable<Object?>>[
      paginatedDiveListProvider,
      queryFilteredDiveIdsProvider(filter),
      orderedDiveIdsProvider,
      diveTableCountProvider,
      diveListScopedStatisticsProvider,
      courseProgressProvider('c'),
    ]) {
      addTearDown(c.listen(p, (_, _) {}).close);
    }
    final shown = <String, Object? Function()>{
      'list': () => c.read(paginatedDiveListProvider).value?.totalCount,
      'id set': () =>
          c.read(queryFilteredDiveIdsProvider(filter)).value?.length,
      'detail order': () => c.read(orderedDiveIdsProvider).value?.length,
      'table count': () => c.read(diveTableCountProvider)?.shown,
      'summary': () =>
          c.read(diveListScopedStatisticsProvider).value?.totalDives,
      'course tile': () => c
          .read(courseProgressProvider('c'))
          .value
          ?.requirements
          .single
          .derivedAmount,
    };
    for (final MapEntry(key: what, value: read) in shown.entries) {
      await until(what, read, 0);
    }

    await db.customInsert(
      "INSERT INTO service_schedules (id,equipment_id,service_kind_id,"
      "interval_days,anchor_date,created_at,updated_at) "
      "VALUES ('s','reg','regulator-service',30,1,1,1)",
      updates: {db.serviceSchedules},
    );

    for (final MapEntry(key: what, value: read) in shown.entries) {
      await until(what, read, 1);
    }
  });

  test('a settings edit synced for the listed diver re-runs their deco '
      'query', () async {
    final c = await containerFor(
      ConditionNode(FieldPath(['deco']), QueryOp.eq, const BoolValue(true)),
    );
    var runs = 0;
    addTearDown(
      c.listen(orderedDiveIdsProvider, (_, next) {
        if (next.hasValue && !next.isLoading) runs++;
      }).close,
    );
    await until('first run', () => runs > 0, true);
    // The first pass writes the verdicts it found, which re-runs the query.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final settled = runs;

    // Their gradient factors, as a sync applies them.
    await db.customInsert(
      "INSERT INTO diver_settings (id,diver_id,created_at,updated_at) "
      "VALUES ('set','other',1,2)",
      updates: {db.diverSettings},
    );
    await until('re-run', () => runs > settled, true);
  });

  test('the active diver\'s own list follows only what it did', () async {
    final c = await containerFor(overdue);
    c.read(pushedDiveOwnerProvider.notifier).state = null;
    var runs = 0;
    addTearDown(
      c.listen(orderedDiveIdsProvider, (_, next) {
        if (next.hasValue && !next.isLoading) runs++;
      }).close,
    );
    await until('first run', () => runs > 0, true);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final settled = runs;
    // Their verdicts come through the cache, which this leaves as it is.
    await db.customInsert(
      'INSERT INTO service_kinds (id,name,created_at,updated_at) '
      'VALUES (?,?,1,1)',
      variables: [Variable.withString('k'), Variable.withString('Kind')],
      updates: {db.serviceKinds},
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(runs, settled);
  });
}
