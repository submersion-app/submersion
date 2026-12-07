import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/data/repositories/observation_inputs_queries.dart';
import 'package:submersion/features/insights/domain/observations/observation_inputs.dart';

import '../../../../helpers/test_database.dart';

/// Issue #5361: someone whose primary role on a dive is Other Diver was on
/// the dive without being the diver's buddy, so no buddy statistic counts
/// them. Every dive here belongs to diver A.
///
/// - a: only Sam, as Other Diver; the diver's own role is Solo.
/// - b: only Sam, as Other Diver; no own role.
/// - c: Ana, as Buddy.
/// - d: Sam twice (legacy rows): Other Diver and Buddy. One row counts.
/// - e: only Lee, as Other Diver beside Instructor (primary Other Diver).
void main() {
  late AppDatabase db;
  late InsightsRepository repository;
  final now = DateTime.utc(2026, 1, 1).millisecondsSinceEpoch;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = InsightsRepository();
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: const Value('A'),
            name: const Value('A'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    for (final (i, id) in ['a', 'b', 'c', 'd', 'e'].indexed) {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion(
              id: Value(id),
              diverId: const Value('A'),
              diverRole: Value(id == 'a' ? DiveRole.soloId : null),
              diveDateTime: Value(now + i * 86400000),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    }
    for (final name in ['Sam', 'Ana', 'Lee']) {
      await db
          .into(db.buddies)
          .insert(
            BuddiesCompanion(
              id: Value(name.toLowerCase()),
              diverId: const Value('A'),
              name: Value(name),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    }
    Future<void> link(String id, String dive, String buddy, String role) => db
        .into(db.diveBuddies)
        .insert(
          DiveBuddiesCompanion(
            id: Value(id),
            diveId: Value(dive),
            buddyId: Value(buddy),
            role: Value(role),
            createdAt: Value(now),
          ),
        );
    await link('l1', 'a', 'sam', DiveRole.otherDiverId);
    await link('l2', 'b', 'sam', DiveRole.otherDiverId);
    await link('l3', 'c', 'ana', DiveRole.buddyId);
    await link('l4', 'd', 'sam', DiveRole.otherDiverId);
    await link('l5', 'd', 'sam', DiveRole.buddyId);
    await link('l6', 'e', 'lee', DiveRole.otherDiverId);
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  test('Solo vs buddy counts no Other Diver as a buddy', () async {
    final counts = await repository.getSoloVsBuddyCount(diverId: 'A');
    expect(counts, (solo: 1, buddy: 2, notRecorded: 2));
  });

  test('Solo vs buddy drill-in opens the same dives it counts', () async {
    final ids = await repository.getSoloVsBuddyDiveIds(diverId: 'A');
    expect(ids.solo, ['a']);
    expect(ids.buddy.toSet(), {'c', 'd'});
    expect(ids.notRecorded.toSet(), {'b', 'e'});
  });

  test('focus factor rows read no Other Diver as a buddy', () async {
    final rows = await repository.getFocusFactorRows(
      diverId: 'A',
      visibilityScales: const VisibilityScales.uniform(
        VisibilityScale.tropical,
      ),
    );
    expect(
      {for (final r in rows) r.diveId: r.buddyKey},
      {'a': 'solo', 'b': null, 'c': 'buddy', 'd': 'buddy', 'e': null},
    );
  });

  test('Top Buddies counts only dives where the person was a buddy', () async {
    final top = await repository.getTopBuddies(diverId: 'A');
    expect({for (final r in top) r.name: r.count}, {'Ana': 1, 'Sam': 1});
  });

  test('observation inputs list no Other Diver as a dive buddy', () async {
    final dives = await ObservationInputsQueries().dives(diverId: 'A');
    expect(
      {for (final d in dives) d.id: d.buddies},
      {
        'a': const <ObservationBuddy>[],
        'b': const <ObservationBuddy>[],
        'c': const [ObservationBuddy(id: 'ana', name: 'Ana')],
        'd': const [ObservationBuddy(id: 'sam', name: 'Sam')],
        'e': const <ObservationBuddy>[],
      },
    );
  });
}
