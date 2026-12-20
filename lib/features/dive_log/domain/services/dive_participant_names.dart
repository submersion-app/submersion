import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/services/buddies_by_role_order.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';

/// The Buddy and Dive Master text of a [Dive], shared by the dive list's table
/// columns and the CSV, Excel and PADI PDF exports so they cannot disagree.
///
/// The `dive_buddies` junction (#553) is the source of truth for modern dives.
/// The legacy free-text [Dive.buddy] / [Dive.diveMaster] scalars are only a
/// whole-dive fallback, used only when the junction is empty (a legacy dive
/// that only ever used the scalars, or a code path that did not hydrate
/// [Dive.buddies]). Once the junction holds any participant the dive is
/// treated as junction-authoritative and both frozen, never-migrated scalars
/// are ignored. Stale legacy text therefore cannot leak onto a modern dive, nor
/// duplicate a name the junction already shows.
///
/// Either source is normalized the same way: names are trimmed and a blank one
/// is nobody, matching how the dive detail page reads the scalar (#1831).
extension DiveParticipantNames on Dive {
  /// Every recorded participant holding no guide/divemaster role (see
  /// [_guideRoleIds]), comma-joined; null when there is no one to show.
  /// Someone who is both buddy and guide is listed as a guide only (#1221).
  String? get resolvedBuddyNames =>
      buddies.isEmpty ? _nonBlank(buddy) : _joinedNames(guides: false);

  /// Every recorded participant holding a guide/divemaster role,
  /// comma-joined; null when there is no one to show.
  String? get resolvedDiveMasterNames =>
      buddies.isEmpty ? _nonBlank(diveMaster) : _joinedNames(guides: true);

  /// [resolvedBuddyNames] with each buddy's name suffix, as the dive list
  /// shows them so same-named buddies can be told apart (issue #5795). The
  /// exports keep [resolvedBuddyNames]: the suffix is never part of a name.
  ///
  /// [roleRanks] (`diveRoleRanksProvider`: each role id's place in the
  /// diver's own order) lists people by role, then by name, as the dive
  /// detail's Buddies card does (issue #5938); see [buddiesInRoleOrder].
  /// Without it they keep the order [Dive.buddies] holds.
  String? resolvedBuddyLabels({Map<String, int> roleRanks = const {}}) =>
      buddies.isEmpty
      ? _nonBlank(buddy)
      : _joinedNames(guides: false, labelOf: _label, roleRanks: roleRanks);

  /// [resolvedDiveMasterNames] with each guide's name suffix (issue #5795),
  /// in the diver's role order when [roleRanks] is given (issue #5938).
  String? resolvedDiveMasterLabels({Map<String, int> roleRanks = const {}}) =>
      buddies.isEmpty
      ? _nonBlank(diveMaster)
      : _joinedNames(guides: true, labelOf: _label, roleRanks: roleRanks);

  /// The linked participants [resolvedBuddyNames] lists: no guide or
  /// divemaster role (#2984, the buddy column's cell filters).
  List<BuddyWithRole> get nonGuideBuddies =>
      buddies.where((b) => !b.roleIds.any(_guideRoleIds.contains)).toList();

  String? _joinedNames({
    required bool guides,
    String Function(Buddy buddy) labelOf = _name,
    Map<String, int> roleRanks = const {},
  }) {
    final people = buddies.where(
      (b) => b.roleIds.any(_guideRoleIds.contains) == guides,
    );
    final names = buddiesInRoleOrder(people, roleRanks)
        .where((b) => b.buddy.name.trim().isNotEmpty)
        .map((b) => labelOf(b.buddy))
        .toList();
    return names.isEmpty ? null : names.join(', ');
  }
}

String _name(Buddy buddy) => buddy.name.trim();

String _label(Buddy buddy) => buddyLabel(buddy.name.trim(), buddy.nameSuffix);

/// [text] trimmed, or null when nothing but whitespace is left.
String? _nonBlank(String? text) {
  final trimmed = text?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

/// `dive_roles` ids representing someone guiding the dive rather than a peer
/// buddy: the built-in dive guide and dive master roles (#553). Narrower than
/// [DiveRole.leaderIds], which also counts instructors.
const _guideRoleIds = {DiveRole.diveGuideId, DiveRole.diveMasterId};
