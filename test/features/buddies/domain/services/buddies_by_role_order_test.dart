import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/services/buddies_by_role_order.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';

/// The people on a dive in the diver's own role order (issue #5581).
void main() {
  final epoch = DateTime.fromMillisecondsSinceEpoch(0);

  DiveRole role(String id) =>
      DiveRole(id: id, name: id, createdAt: epoch, updatedAt: epoch);

  BuddyWithRole person(String id, String name, List<String> roleIds) =>
      BuddyWithRole(
        buddy: Buddy(id: id, name: name, createdAt: epoch, updatedAt: epoch),
        roles: [for (final r in roleIds) role(r)],
      );

  List<String> names(List<BuddyWithRole> people) => [
    for (final p in people) p.buddy.name,
  ];

  final ranks = {'diveGuide': 0, 'buddy': 1, 'student': 2};

  test('groups by role rank, then by name', () {
    final people = [
      person('1', 'Zoe', ['student']),
      person('2', 'Anna', ['student']),
      person('3', 'Max', ['buddy']),
      person('4', 'Lea', ['diveGuide']),
    ];
    expect(names(buddiesInRoleOrder(people, ranks)), [
      'Lea',
      'Max',
      'Anna',
      'Zoe',
    ]);
  });

  test('a person with several roles ranks by the best-placed one', () {
    final people = [
      person('1', 'Anna', ['buddy']),
      person('2', 'Ben', ['student', 'diveGuide']),
    ];
    expect(names(buddiesInRoleOrder(people, ranks)), ['Ben', 'Anna']);
  });

  test('an unknown role ranks after every known one', () {
    final people = [
      person('1', 'Anna', ['captain']),
      person('2', 'Ben', ['student']),
    ];
    expect(names(buddiesInRoleOrder(people, ranks)), ['Ben', 'Anna']);
  });

  test('names fold case and accents, ties break by id', () {
    final people = [
      person('b', 'emil', ['buddy']),
      person('c', 'Élise', ['buddy']),
      person('a', 'Emil', ['buddy']),
    ];
    final sorted = buddiesInRoleOrder(people, ranks);
    expect([for (final p in sorted) p.buddy.id], ['c', 'a', 'b']);
  });

  test('each person keeps their stored roles; displayed roles follow the '
      'diver order', () {
    final ben = person('2', 'Ben', ['student', 'diveGuide']);
    final sorted = buddiesInRoleOrder([ben], ranks);
    expect(sorted.single.roleIds, ['student', 'diveGuide']);
    expect(
      [for (final r in rolesInDiverOrder(ben.roles, ranks)) r.id],
      ['diveGuide', 'student'],
    );
  });

  test('with no ranks the people keep their order and the input is left '
      'alone', () {
    final people = [
      person('1', 'Zoe', ['student']),
      person('2', 'Anna', ['buddy']),
    ];
    expect(names(buddiesInRoleOrder(people, const {})), ['Zoe', 'Anna']);
    expect(names(people), ['Zoe', 'Anna']);
  });
}
