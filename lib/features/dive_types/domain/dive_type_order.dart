/// Each diver's own order of dive types (issue #5418).
///
/// The order is a list of dive type ids stored in the diver's settings. Null
/// (never reordered, or reset) means alphabetical by the name shown on
/// screen, built-in and custom types mixed. No Flutter imports.
library;

import 'package:submersion/core/text/text_sort.dart';

/// [types] in the diver's [order].
///
/// With a null or empty [order] the types are alphabetical by [nameOf]
/// (case- and accent-folded, ties broken by [idOf]). Otherwise the types
/// whose id is in [order] come first, in that order, and every other type
/// (one created or synced in after the diver last reordered) follows,
/// alphabetically among themselves. An id in [order] that matches no type
/// is skipped, and a repeated id counts at its first position. Always
/// returns a new list.
List<T> orderDiveTypes<T>(
  List<T> types,
  List<String>? order, {
  required String Function(T) idOf,
  required String Function(T) nameOf,
}) {
  final alphabetical = [...types]
    ..sort(foldedTextComparator(nameOf, tieBreak: idOf));
  if (order == null || order.isEmpty) return alphabetical;

  final byId = {for (final type in types) idOf(type): type};
  final placed = <String>{};
  final ordered = <T>[];
  for (final id in order) {
    final type = byId[id];
    if (type != null && placed.add(id)) ordered.add(type);
  }
  return [
    ...ordered,
    for (final type in alphabetical)
      if (!placed.contains(idOf(type))) type,
  ];
}

/// [displayedIds] with the id at [oldIndex] moved to [newIndex], using the
/// indices a reorderable list's `onReorderItem` reports.
List<String> movedDiveTypeOrder(
  List<String> displayedIds,
  int oldIndex,
  int newIndex,
) {
  final updated = [...displayedIds];
  final id = updated.removeAt(oldIndex);
  updated.insert(newIndex, id);
  return List.unmodifiable(updated);
}

/// Each id's position in [orderedIds], for sorting a dive's type ids without
/// re-deriving the order per row.
Map<String, int> diveTypeRanks(List<String> orderedIds) => {
  for (var i = 0; i < orderedIds.length; i++) orderedIds[i]: i,
};

/// [ids] sorted by their rank in [ranks]. Ids missing from [ranks] (a type
/// not loaded yet, or deleted under a dive that still names it) keep their
/// relative order after the ranked ones. Stable.
List<String> sortedByDiveTypeRank(
  Iterable<String> ids,
  Map<String, int> ranks,
) {
  final list = ids.toList();
  if (ranks.isEmpty) return list;
  final unranked = ranks.length;
  final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
  indexed.sort((a, b) {
    final byRank = (ranks[a.$2] ?? unranked).compareTo(ranks[b.$2] ?? unranked);
    return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
  });
  return [for (final entry in indexed) entry.$2];
}
