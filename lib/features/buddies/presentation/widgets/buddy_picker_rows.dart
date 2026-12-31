import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/domain/services/buddy_picker_sections.dart';

/// A single row in the Add-buddy list: a section header, a foldable group
/// header (issue #5814), a divider between favourites and the rest, or a
/// buddy entry.
class BuddyPickerRow {
  final String? header;
  final BuddyGroup? group;
  final int groupCount;
  final bool groupFolded;
  final bool isDivider;
  final BuddyWithDiveCount? entry;

  const BuddyPickerRow.header(this.header)
    : group = null,
      groupCount = 0,
      groupFolded = false,
      isDivider = false,
      entry = null;

  const BuddyPickerRow.group(
    BuddyGroup this.group, {
    required this.groupCount,
    required this.groupFolded,
  }) : header = null,
       isDivider = false,
       entry = null;

  const BuddyPickerRow.divider()
    : header = null,
      group = null,
      groupCount = 0,
      groupFolded = false,
      isDivider = true,
      entry = null;

  const BuddyPickerRow.entry(BuddyWithDiveCount value)
    : header = null,
      group = null,
      groupCount = 0,
      groupFolded = false,
      isDivider = false,
      entry = value;
}

/// The picker's rows for [sections]. With no group section the list is as
/// it always was: the favourites under their header, a divider, then the
/// rest with no header. After a shop's sections everyone else gets an "All
/// buddies" header, so the end of the shop's people is plain.
List<BuddyPickerRow> buddyPickerRows(
  List<PickerSection> sections, {
  required String favoritesLabel,
  required String allLabel,
}) {
  final hasGroups = sections.any((s) => s is PickerGroupSection);
  final rows = <BuddyPickerRow>[];
  for (final section in sections) {
    switch (section) {
      case PickerGroupSection(:final group, :final members, :final folded):
        rows.add(
          BuddyPickerRow.group(
            group,
            groupCount: members.length,
            groupFolded: folded,
          ),
        );
        if (!folded) rows.addAll(members.map(BuddyPickerRow.entry));
      case PickerFavoritesSection(:final entries):
        rows
          ..add(BuddyPickerRow.header(favoritesLabel))
          ..addAll(entries.map(BuddyPickerRow.entry));
      case PickerAllSection(:final entries):
        if (entries.isEmpty) break;
        if (hasGroups) {
          rows.add(BuddyPickerRow.header(allLabel));
        } else if (rows.isNotEmpty) {
          rows.add(const BuddyPickerRow.divider());
        }
        rows.addAll(entries.map(BuddyPickerRow.entry));
    }
  }
  return rows;
}
