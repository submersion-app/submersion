/// A diver's own order of a catalogue, stored as a list of ids: dive types
/// (issue #5418) and dive roles (issue #5581). No Flutter imports.
library;

/// [items] in the stored [order].
///
/// With a null or empty [order], [items] keep the order given. Otherwise the
/// items whose id is in [order] come first, in that order, and every other
/// item (one created or synced in after the diver last reordered) follows in
/// the order given. An id in [order] that matches no item is skipped, and a
/// repeated id counts at its first position. Always returns a new list.
List<T> orderedByIds<T>(
  List<T> items,
  List<String>? order, {
  required String Function(T) idOf,
}) {
  if (order == null || order.isEmpty) return [...items];

  final byId = {for (final item in items) idOf(item): item};
  final placed = <String>{};
  final ordered = <T>[];
  for (final id in order) {
    final item = byId[id];
    if (item != null && placed.add(id)) ordered.add(item);
  }
  return [
    ...ordered,
    for (final item in items)
      if (!placed.contains(idOf(item))) item,
  ];
}

/// [displayedIds] with the id at [oldIndex] moved to [newIndex], using the
/// indices a reorderable list's `onReorderItem` reports.
List<String> movedIdOrder(
  List<String> displayedIds,
  int oldIndex,
  int newIndex,
) {
  final updated = [...displayedIds];
  final id = updated.removeAt(oldIndex);
  updated.insert(newIndex, id);
  return List.unmodifiable(updated);
}

/// Each id's position in [orderedIds], for sorting ids without re-deriving
/// the order per row.
Map<String, int> idRanks(List<String> orderedIds) => {
  for (var i = 0; i < orderedIds.length; i++) orderedIds[i]: i,
};

/// [ids] sorted by their rank in [ranks]. Ids missing from [ranks] (one not
/// loaded yet, or deleted while still referenced) keep their relative order
/// after the ranked ones. Stable.
List<String> sortedByIdRank(Iterable<String> ids, Map<String, int> ranks) {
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
