import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/others_roles.dart';

import '../../../../helpers/test_database.dart';

/// The Roles of others card (issue #5581): the roles the other people on a
/// dive held, read by the rule the dive detail uses.
void main() {
  late AppDatabase db;
  late InsightsRepository repository;
  final now = DateTime(2026, 1, 1).millisecondsSinceEpoch;

  Future<void> dive(String id, {String diver = 'me', int? depth}) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diverId: Value(diver),
          diveDateTime: now,
          maxDepth: Value(depth?.toDouble()),
          createdAt: now,
          updatedAt: now,
        ),
      );

  Future<void> buddy(String id, String name) => db
      .into(db.buddies)
      .insert(
        BuddiesCompanion.insert(
          id: id,
          name: name,
          createdAt: now,
          updatedAt: now,
        ),
      );

  Future<void> link(
    String diveId,
    String buddyId,
    String role, {
    List<String> junction = const [],
  }) async {
    await db
        .into(db.diveBuddies)
        .insert(
          DiveBuddiesCompanion.insert(
            id: '$diveId-$buddyId-$role',
            diveId: diveId,
            buddyId: buddyId,
            role: Value(role),
            createdAt: now,
          ),
        );
    for (final roleId in junction) {
      await db
          .into(db.diveBuddyRoles)
          .insert(
            DiveBuddyRolesCompanion.insert(
              id: '$diveId-$buddyId-$roleId',
              diveId: diveId,
              buddyId: buddyId,
              roleId: roleId,
              createdAt: now,
            ),
          );
    }
  }

  setUp(() async {
    db = await setUpTestDatabase();
    repository = InsightsRepository();
    for (final id in ['me', 'other']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: id,
              createdAt: now,
              updatedAt: now,
            ),
          );
    }
    for (final (id, owner) in [('captain', 'me'), ('their-role', 'other')]) {
      await db
          .into(db.diveRoles)
          .insert(
            DiveRolesCompanion.insert(
              id: id,
              diverId: Value(owner),
              name: id,
              createdAt: now,
              updatedAt: now,
            ),
          );
    }
    await buddy('anna', 'Anna');
    await buddy('ben', 'Ben');
    await buddy('lea', 'Lea');
    await buddy('sam', 'Sam');

    await dive('a', depth: 30);
    await link('a', 'anna', 'student');
    await link('a', 'ben', 'student');
    await link('a', 'lea', 'diveGuide', junction: ['diveGuide', 'diveMaster']);
    await link('a', 'sam', 'captain');
    await dive('b', depth: 10);
    await link('b', 'anna', 'student');
    await link('b', 'ben', 'otherDiver');
    // Another diver's custom role is not borrowed.
    await link('b', 'sam', 'their-role');
    // Another diver's dive.
    await dive('c', diver: 'other');
    await link('c', 'anna', 'instructor');
  });

  tearDown(tearDownTestDatabase);

  Future<Map<String, OthersRoleStat>> stats({
    DiveFilterState filter = const DiveFilterState(),
  }) async => {
    for (final s in await repository.getOthersRoleStats(
      diverId: 'me',
      filter: filter,
    ))
      s.roleId: s,
  };

  test('counts dives and people per role on the diver\'s dives', () async {
    final byRole = await stats();
    expect(byRole.keys.toSet(), {
      'student',
      'diveGuide',
      'diveMaster',
      'captain',
      'otherDiver',
    });
    expect(byRole['student']!.diveCount, 2);
    expect(
      [for (final p in byRole['student']!.people) (p.name, p.diveCount)],
      [('Anna', 2), ('Ben', 1)],
    );
    expect(byRole['diveMaster']!.people.single.name, 'Lea');
    expect(byRole['otherDiver']!.people.single.name, 'Ben');
  });

  test('the Insights filter narrows the dives', () async {
    final byRole = await stats(filter: const DiveFilterState(minDepth: 20));
    expect(byRole['student']!.diveCount, 1);
    expect(byRole.containsKey('otherDiver'), isFalse);
  });

  test('without a diver every diver\'s dives count', () async {
    final all = await repository.getOthersRoleStats();
    expect([for (final s in all) s.roleId], contains('instructor'));
  });
}
