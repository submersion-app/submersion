import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_group.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';

/// How the Buddies list is grouped (issue #5814): not at all, by buddy
/// group, or by tag. Saved per diver in `diver_settings.buddy_list_group_by`.
enum BuddyGroupBy { none, group, tag }

/// The key of the section holding buddies in no group. Never a real group
/// id, which is never empty.
const String buddyNoGroupKey = '';

/// The key of the section holding buddies with no tag: not
/// [buddyNoGroupKey], so folding one leaves the other as it was (the folds
/// are shared by both groupings). Never a real tag id.
const String buddyNoTagKey = '\u0001';

/// One row of the grouped Buddies list: a section header or a buddy.
sealed class BuddyListRow {
  const BuddyListRow();
}

/// A section header: a buddy group, a tag, or the final "no group" section,
/// all collapsible, or a plain heading of the flat list. [count] is the section's buddies, folded or not.
class BuddyListHeader extends BuddyListRow {
  final String key;
  final String label;
  final int count;

  /// Whether the group links a dive centre (a shop's people).
  final bool isShop;

  /// The tag's colour, for a tag header.
  final String? colorHex;

  const BuddyListHeader({
    required this.key,
    required this.label,
    required this.count,
    this.isShop = false,
    this.colorHex,
  });
}

/// A buddy under a header. A buddy in two groups appears twice, so
/// [rowKey] (`'<section key>\u0000<buddy id>'`) keeps every row's key
/// unique while selection keeps using the buddy id.
class BuddyListEntry extends BuddyListRow {
  final String rowKey;
  final BuddyWithDiveCount entry;

  const BuddyListEntry({required this.rowKey, required this.entry});
}

/// The rows of the Buddies list grouped by [groupBy].
///
/// [sorted] is the list in its displayed order (favourites first), kept
/// inside every section. Sections are alphabetical (case and accents
/// folded), with the buddies in no group, or carrying no tag, last under
/// [noneLabel]. A group with no members still gets its header, so a new
/// group shows. A header whose key is in [folded] keeps its count and lists
/// no one. [BuddyGroupBy.none] returns the plain entries.
///
/// [hideEmptyGroups] leaves out groups none of [sorted] belongs to, for a
/// list a query has narrowed, where empty headers would bury the matches.
List<BuddyListRow> buildGroupedBuddyRows({
  required List<BuddyWithDiveCount> sorted,
  required BuddyGroupBy groupBy,
  required List<BuddyGroup> groups,
  required Map<String, Set<String>> membership,
  required Map<String, List<Tag>> tagsByBuddy,
  required Set<String> folded,
  required String noneLabel,
  bool hideEmptyGroups = false,
}) {
  if (groupBy == BuddyGroupBy.none) {
    return [
      for (final e in sorted) BuddyListEntry(rowKey: e.buddy.id, entry: e),
    ];
  }

  final headers = <BuddyListHeader>[];
  final members = <String, List<BuddyWithDiveCount>>{};
  final none = <BuddyWithDiveCount>[];

  switch (groupBy) {
    case BuddyGroupBy.group:
      final known = {for (final g in groups) g.id};
      for (final g in groups) {
        members[g.id] = [];
      }
      for (final e in sorted) {
        final ids = (membership[e.buddy.id] ?? const <String>{}).where(
          known.contains,
        );
        if (ids.isEmpty) none.add(e);
        for (final id in ids) {
          members[id]!.add(e);
        }
      }
      for (final g in groups) {
        if (hideEmptyGroups && members[g.id]!.isEmpty) continue;
        headers.add(
          BuddyListHeader(
            key: g.id,
            label: g.name,
            count: members[g.id]!.length,
            isShop: g.isShop,
          ),
        );
      }
    case BuddyGroupBy.tag:
      final tagsById = <String, Tag>{};
      for (final e in sorted) {
        final tags = tagsByBuddy[e.buddy.id] ?? const <Tag>[];
        if (tags.isEmpty) none.add(e);
        for (final tag in tags) {
          tagsById[tag.id] = tag;
          (members[tag.id] ??= []).add(e);
        }
      }
      for (final tag in tagsById.values) {
        headers.add(
          BuddyListHeader(
            key: tag.id,
            label: tag.name,
            count: members[tag.id]!.length,
            colorHex: tag.colorHex,
          ),
        );
      }
    case BuddyGroupBy.none:
      break;
  }

  headers.sort((a, b) => compareTextForSort(a.label, b.label));
  if (none.isNotEmpty) {
    final noneKey = groupBy == BuddyGroupBy.tag
        ? buddyNoTagKey
        : buddyNoGroupKey;
    headers.add(
      BuddyListHeader(key: noneKey, label: noneLabel, count: none.length),
    );
    members[noneKey] = none;
  }

  return [
    for (final header in headers) ...[
      header,
      if (!folded.contains(header.key))
        for (final e in members[header.key]!)
          BuddyListEntry(rowKey: '${header.key}\u0000${e.buddy.id}', entry: e),
    ],
  ];
}

/// The rows of the Buddies list when it is not grouped (issue #6081): the
/// [favorites] under a heading, then the [others] under theirs. With no
/// favourites there is nothing to tell apart, so the list has no headings.
/// An entry's row key is its buddy id.
List<BuddyListRow> buildFlatBuddyRows({
  required List<BuddyWithDiveCount> favorites,
  required List<BuddyWithDiveCount> others,
  required String favoritesLabel,
  required String allLabel,
}) => [
  if (favorites.isNotEmpty)
    BuddyListHeader(
      key: 'favorites',
      label: favoritesLabel,
      count: favorites.length,
    ),
  for (final e in favorites) BuddyListEntry(rowKey: e.buddy.id, entry: e),
  if (favorites.isNotEmpty && others.isNotEmpty)
    BuddyListHeader(key: 'all', label: allLabel, count: others.length),
  for (final e in others) BuddyListEntry(rowKey: e.buddy.id, entry: e),
];

/// The index in [rows] of [buddyId]'s first showing row, headers counted,
/// or -1 when it shows nowhere (absent, or only under folded headers). For
/// scrolling the grouped list to a buddy.
int groupedRowIndexOf(List<BuddyListRow> rows, String buddyId) =>
    rows.indexWhere((r) => r is BuddyListEntry && r.entry.buddy.id == buddyId);
