import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';

/// One section of the dive buddy picker (issue #5814).
sealed class PickerSection {
  const PickerSection();
}

/// The members of a group linked to the dive's centre: that shop's people.
/// A [folded] section shows its header and none of its [members].
class PickerGroupSection extends PickerSection {
  final BuddyGroup group;
  final List<BuddyWithDiveCount> members;
  final bool folded;

  const PickerGroupSection({
    required this.group,
    required this.members,
    required this.folded,
  });
}

/// The diver's favourites not already shown in a group section.
class PickerFavoritesSection extends PickerSection {
  final List<BuddyWithDiveCount> entries;

  const PickerFavoritesSection(this.entries);
}

/// Everyone not shown above.
class PickerAllSection extends PickerSection {
  final List<BuddyWithDiveCount> entries;

  const PickerAllSection(this.entries);
}

/// The picker's sections for a dive whose centre is linked to
/// [linkedGroups] (alphabetical, as the repository returns them).
///
/// [ordered] is the picker's list in its displayed order, favourites first.
/// Each linked group with any of these buddies gets a section, in that
/// order, listing all of them: a buddy in two of the shop's groups shows
/// under both. Then the favourites, then everyone else, each leaving out
/// whoever a group section shows. A group section in [foldedGroupIds]
/// still claims its members, so folding a big shop never repeats its staff
/// below.
///
/// While [searching], or with no linked group, the shop sections are left
/// out and the picker is as it was: favourites, then everyone else, the
/// favourites section left out when there are none.
///
/// [flat] gives [ordered] as one section, with no shop sections and no
/// favourites section: the Last Dive order (issue #6026).
List<PickerSection> buildBuddyPickerSections({
  required List<BuddyWithDiveCount> ordered,
  required List<BuddyGroup> linkedGroups,
  required Set<String> foldedGroupIds,
  required bool searching,
  bool flat = false,
}) {
  if (flat) return [PickerAllSection(ordered)];
  final shown = <String>{};
  final sections = <PickerSection>[];
  for (final group in searching ? const <BuddyGroup>[] : linkedGroups) {
    final ids = group.memberIds.toSet();
    final members = [
      for (final e in ordered)
        if (ids.contains(e.buddy.id)) e,
    ];
    shown.addAll(members.map((e) => e.buddy.id));
    if (members.isEmpty) continue;
    sections.add(
      PickerGroupSection(
        group: group,
        members: members,
        folded: foldedGroupIds.contains(group.id),
      ),
    );
  }

  final favorites = [
    for (final e in ordered)
      if (e.buddy.isFavorite && !shown.contains(e.buddy.id)) e,
  ];
  if (favorites.isNotEmpty) {
    sections.add(PickerFavoritesSection(favorites));
    shown.addAll(favorites.map((e) => e.buddy.id));
  }
  sections.add(
    PickerAllSection([
      for (final e in ordered)
        if (!shown.contains(e.buddy.id)) e,
    ]),
  );
  return sections;
}
