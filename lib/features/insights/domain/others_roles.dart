/// The roles the other people on a dive held, for the Insights Social card
/// (issue #5581). No Flutter imports.
library;

import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/dive_roles/domain/services/dive_role_set.dart';

/// One `dive_buddies` row in scope: a person on a dive, with the scalar
/// primary role older app versions read.
class OthersRoleLink {
  const OthersRoleLink({
    required this.diveId,
    required this.buddyId,
    required this.buddyName,
    required this.scalarRole,
    required this.diveDiverId,
  });

  final String diveId;
  final String buddyId;
  final String buddyName;
  final String? scalarRole;

  /// The dive's owner, whose custom roles the dive can hold.
  final String? diveDiverId;
}

/// One `dive_buddy_roles` row in scope.
typedef OthersRoleJunctionRow = ({
  String diveId,
  String buddyId,
  String roleId,
});

/// A person who held a role, and on how many dives in scope.
class OthersRolePerson {
  const OthersRolePerson({
    required this.buddyId,
    required this.name,
    required this.diveCount,
  });

  final String buddyId;
  final String name;
  final int diveCount;
}

/// One role someone held on the dives in scope: on how many dives, and who.
class OthersRoleStat {
  const OthersRoleStat({
    required this.roleId,
    required this.diveCount,
    required this.people,
  });

  final String roleId;

  /// Dives on which at least one person held the role.
  final int diveCount;

  /// Everyone who held it, most dives first, then by name.
  final List<OthersRolePerson> people;
}

/// Groups [links] by the roles each person held, read by
/// `DiveRoleSet.resolveBuddy` from the scalar and the [junction] rows, the
/// rule the dive detail uses. A person linked to a dive twice is one person
/// on it (#3895), with the roles of the LAST of those links in [links], as
/// `DiveRoleLinkRepository` resolves them for the dive's page. A role for which [isVisible] is false (another diver's
/// custom role, or an id with no `dive_roles` row) is not counted. The rows
/// come in no particular order: the card puts them in the diver's.
List<OthersRoleStat> aggregateOthersRoles({
  required List<OthersRoleLink> links,
  required List<OthersRoleJunctionRow> junction,
  required bool Function(String roleId, String? diveDiverId) isVisible,
}) {
  final junctionByLink = <(String, String), List<String>>{};
  for (final row in junction) {
    junctionByLink
        .putIfAbsent((row.diveId, row.buddyId), () => [])
        .add(row.roleId);
  }

  final divesByRole = <String, Set<String>>{};
  final divesByRolePerson = <String, Map<String, Set<String>>>{};
  final names = <String, String>{};
  // The last link of each person on a dive wins, as on the dive's page.
  final byPerson = <(String, String), OthersRoleLink>{
    for (final link in links) (link.diveId, link.buddyId): link,
  };
  for (final link in byPerson.values) {
    names[link.buddyId] = link.buddyName;
    final roleIds = DiveRoleSet.resolveBuddy(
      scalar: link.scalarRole,
      junction: junctionByLink[(link.diveId, link.buddyId)] ?? const [],
    );
    for (final roleId in roleIds) {
      if (!isVisible(roleId, link.diveDiverId)) continue;
      divesByRole.putIfAbsent(roleId, () => {}).add(link.diveId);
      divesByRolePerson
          .putIfAbsent(roleId, () => {})
          .putIfAbsent(link.buddyId, () => {})
          .add(link.diveId);
    }
  }

  return [
    for (final MapEntry(key: roleId, value: dives) in divesByRole.entries)
      OthersRoleStat(
        roleId: roleId,
        diveCount: dives.length,
        people: _rankedPeople(divesByRolePerson[roleId]!, names),
      ),
  ];
}

List<OthersRolePerson> _rankedPeople(
  Map<String, Set<String>> divesByPerson,
  Map<String, String> names,
) {
  final people = [
    for (final MapEntry(key: id, value: dives) in divesByPerson.entries)
      OthersRolePerson(buddyId: id, name: names[id]!, diveCount: dives.length),
  ];
  final byName = foldedTextComparator<OthersRolePerson>(
    (p) => p.name,
    tieBreak: (p) => p.buddyId,
  );
  people.sort((a, b) {
    final byCount = b.diveCount.compareTo(a.diveCount);
    return byCount != 0 ? byCount : byName(a, b);
  });
  return List.unmodifiable(people);
}
