/// Each diver's own order of dive types (issue #5418).
///
/// The order is a list of dive type ids stored in the diver's settings. Null
/// (never reordered, or reset) means alphabetical by the name shown on
/// screen, built-in and custom types mixed. No Flutter imports.
library;

import 'package:submersion/core/ordering/id_order.dart';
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
}) => orderedByIds(
  [...types]..sort(foldedTextComparator(nameOf, tieBreak: idOf)),
  order,
  idOf: idOf,
);

/// [displayedIds] with the id at [oldIndex] moved to [newIndex], using the
/// indices a reorderable list's `onReorderItem` reports.
List<String> movedDiveTypeOrder(
  List<String> displayedIds,
  int oldIndex,
  int newIndex,
) => movedIdOrder(displayedIds, oldIndex, newIndex);

/// Each id's position in [orderedIds], for sorting a dive's type ids without
/// re-deriving the order per row.
Map<String, int> diveTypeRanks(List<String> orderedIds) => idRanks(orderedIds);

/// [ids] sorted by their rank in [ranks]. Ids missing from [ranks] (a type
/// not loaded yet, or deleted under a dive that still names it) keep their
/// relative order after the ranked ones. Stable.
List<String> sortedByDiveTypeRank(
  Iterable<String> ids,
  Map<String, int> ranks,
) => sortedByIdRank(ids, ranks);
