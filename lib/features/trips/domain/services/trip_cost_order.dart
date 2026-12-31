import 'package:collection/collection.dart';

import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';

/// The order a trip's Costs list shows its lines in (issue #5986): planned
/// lines first, alphabetically, as what is still to pay; then paid lines,
/// newest paid date first and alphabetically on the same date; then paid
/// lines with no date. A remaining tie goes to the line entered first, then
/// to its id, so the order never shifts between rebuilds.
///
/// [titleOf] is the text the row shows, which the alphabetical part follows;
/// it defaults to the trimmed description. Returns a new list.
List<TripCost> sortedTripCosts(
  Iterable<TripCost> lines, {
  String Function(TripCost cost)? titleOf,
}) {
  final title = titleOf ?? (TripCost c) => c.description.trim();
  final collator = TextCollator();
  int block(TripCost c) => !c.isPaid ? 0 : (c.paidOn == null ? 2 : 1);

  final list = lines.toList();
  mergeSort<TripCost>(
    list,
    compare: (a, b) {
      final byBlock = block(a).compareTo(block(b));
      if (byBlock != 0) return byBlock;
      if (block(a) == 1) {
        final byDate = b.paidOn!.compareTo(a.paidOn!);
        if (byDate != 0) return byDate;
      }
      final byTitle = collator.compare(title(a), title(b));
      if (byTitle != 0) return byTitle;
      final byEntry = a.createdAt.compareTo(b.createdAt);
      return byEntry != 0 ? byEntry : a.id.compareTo(b.id);
    },
  );
  return list;
}
