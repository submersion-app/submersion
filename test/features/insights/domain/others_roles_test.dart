import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/insights/domain/others_roles.dart';

/// The roles the other people on a dive held (issue #5581).
void main() {
  OthersRoleLink link(
    String dive,
    String buddy, {
    String? role = 'buddy',
    String name = '',
    String? diveDiverId = 'me',
  }) => OthersRoleLink(
    diveId: dive,
    buddyId: buddy,
    buddyName: name.isEmpty ? buddy : name,
    scalarRole: role,
    diveDiverId: diveDiverId,
  );

  bool everyRoleVisible(String roleId, String? diveDiverId) => true;

  Map<String, OthersRoleStat> byRole(List<OthersRoleStat> stats) => {
    for (final s in stats) s.roleId: s,
  };

  test('counts dives per role once, however many people held it', () {
    final stats = byRole(
      aggregateOthersRoles(
        links: [
          link('d1', 'anna', role: 'student'),
          link('d1', 'ben', role: 'student'),
          link('d1', 'lea', role: 'diveGuide'),
          link('d2', 'anna', role: 'student'),
        ],
        junction: const [],
        isVisible: everyRoleVisible,
      ),
    );
    expect(stats['student']!.diveCount, 2);
    expect(stats['student']!.people.length, 2);
    expect(stats['diveGuide']!.diveCount, 1);
  });

  test('the people of a role list most dives first, then by name', () {
    final stats = byRole(
      aggregateOthersRoles(
        links: [
          link('d1', 'z', name: 'Zoe', role: 'student'),
          link('d1', 'a', name: 'Anna', role: 'student'),
          link('d2', 'z', name: 'Zoe', role: 'student'),
          link('d3', 'b', name: 'Ben', role: 'student'),
        ],
        junction: const [],
        isVisible: everyRoleVisible,
      ),
    );
    expect(
      [for (final p in stats['student']!.people) (p.name, p.diveCount)],
      [('Zoe', 2), ('Anna', 1), ('Ben', 1)],
    );
  });

  test('one person with two roles counts under both', () {
    final stats = byRole(
      aggregateOthersRoles(
        links: [link('d1', 'lea', role: 'diveGuide')],
        junction: const [
          (diveId: 'd1', buddyId: 'lea', roleId: 'diveGuide'),
          (diveId: 'd1', buddyId: 'lea', roleId: 'diveMaster'),
        ],
        isVisible: everyRoleVisible,
      ),
    );
    expect(stats.keys.toSet(), {'diveGuide', 'diveMaster'});
  });

  test('the junction counts only while its primary role is the scalar', () {
    // An older app version changed the scalar after the junction was
    // written: the scalar is the newer truth (DiveRoleSet.resolveBuddy).
    final stats = byRole(
      aggregateOthersRoles(
        links: [link('d1', 'lea', role: 'student')],
        junction: const [
          (diveId: 'd1', buddyId: 'lea', roleId: 'diveGuide'),
          (diveId: 'd1', buddyId: 'lea', roleId: 'diveMaster'),
        ],
        isVisible: everyRoleVisible,
      ),
    );
    expect(stats.keys, ['student']);
  });

  test('a link with no scalar role is a buddy', () {
    final stats = byRole(
      aggregateOthersRoles(
        links: [link('d1', 'anna', role: null)],
        junction: const [],
        isVisible: everyRoleVisible,
      ),
    );
    expect(stats.keys, ['buddy']);
  });

  test('a person linked to a dive twice counts once', () {
    final stats = byRole(
      aggregateOthersRoles(
        links: [
          link('d1', 'anna', role: 'student'),
          link('d1', 'anna', role: 'student'),
        ],
        junction: const [],
        isVisible: everyRoleVisible,
      ),
    );
    expect(stats['student']!.diveCount, 1);
    expect(stats['student']!.people.single.diveCount, 1);
  });

  test('a person linked to a dive twice takes the last link\'s roles, as '
      'the dive page does', () {
    final stats = byRole(
      aggregateOthersRoles(
        links: [
          link('d1', 'lea', role: 'student'),
          link('d1', 'lea', role: 'diveGuide'),
        ],
        junction: const [],
        isVisible: everyRoleVisible,
      ),
    );
    expect(stats.keys, ['diveGuide']);
    expect(stats['diveGuide']!.people.single.diveCount, 1);
  });

  test('a role the dive owner cannot see is left out', () {
    final stats = aggregateOthersRoles(
      links: [
        link('d1', 'anna', role: 'otherDiversRole'),
        link('d1', 'ben', role: 'student'),
      ],
      junction: const [],
      isVisible: (roleId, _) => roleId != 'otherDiversRole',
    );
    expect([for (final s in stats) s.roleId], ['student']);
  });

  test('nothing in scope gives no rows', () {
    expect(
      aggregateOthersRoles(
        links: const [],
        junction: const [],
        isVisible: everyRoleVisible,
      ),
      isEmpty,
    );
  });
}
