/// The people on a dive in the diver's own order of dive roles (issue
/// #5581). Display only: each [BuddyWithRole.roles] keeps the canonical
/// `DiveRoleSet` order, whose first entry is the stored primary role.
/// No Flutter imports.
library;

import 'package:submersion/core/ordering/id_order.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';

/// [people] grouped by role: each person by the best-placed of their roles
/// in [ranks] (an id's position in the diver's order), then by name (case-
/// and accent-folded), then by buddy id. A role missing from [ranks] ranks
/// after every known role. With empty [ranks] (the roles not loaded yet)
/// [people] keep their given order, so the list does not sort by name for
/// a frame and then jump. Returns a new list.
List<BuddyWithRole> buddiesInRoleOrder(
  Iterable<BuddyWithRole> people,
  Map<String, int> ranks,
) {
  if (ranks.isEmpty) return [...people];
  final unranked = ranks.length;
  int rankOf(BuddyWithRole person) => person.roles
      .map((r) => ranks[r.id] ?? unranked)
      .fold(unranked, (best, rank) => rank < best ? rank : best);
  final byName = foldedTextComparator<BuddyWithRole>(
    (p) => p.buddy.name,
    tieBreak: (p) => p.buddy.id,
  );
  return [...people]..sort((a, b) {
    final byRank = rankOf(a).compareTo(rankOf(b));
    return byRank != 0 ? byRank : byName(a, b);
  });
}

/// [roles] in the diver's order, for display; see [sortedByIdRank].
List<DiveRole> rolesInDiverOrder(List<DiveRole> roles, Map<String, int> ranks) {
  final byId = {for (final r in roles) r.id: r};
  return [
    for (final id in sortedByIdRank([for (final r in roles) r.id], ranks))
      byId[id]!,
  ];
}
