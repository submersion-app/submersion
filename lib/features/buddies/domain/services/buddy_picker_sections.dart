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
/// order; then the favourites, then everyone else. Every buddy appears
/// once: the first group section holding them, else Favourites, else All.
/// A group section in [foldedGroupIds] still claims its members, so folding
/// a big shop never repeats its staff below.
///
/// While [searching] the results are one list, in order, with no sections.
/// With no linked group the picker is as it was: favourites, then everyone
/// else, the favourites section left out when there are none.
List<PickerSection> buildBuddyPickerSections({
  required List<BuddyWithDiveCount> ordered,
  required List<BuddyGroup> linkedGroups,
  required Set<String> foldedGroupIds,
  required bool searching,
}) {
  if (searching) return [PickerAllSection(ordered)];
  final shown = <String>{};
  final sections = <PickerSection>[];
  for (final group in linkedGroups) {
    final ids = group.memberIds.toSet();
    final members = [
      for (final e in ordered)
        if (ids.contains(e.buddy.id) && shown.add(e.buddy.id)) e,
    ];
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
