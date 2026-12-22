import 'package:submersion/features/media/presentation/widgets/justified_media_grid.dart';
import 'package:submersion/shared/widgets/list_scrubber/list_scrubber_mapping.dart';

/// Where each loaded photo of a justified gallery shows, for the Library's
/// scrubber (issue #5449).
///
/// Slot `i` is the `i`th photo across the groups of [sectionSizes], in
/// order. A row's photos share its top, so a point goes at each photo that
/// starts a row; a group's first photo maps to the group's first header, so
/// landing on it shows the header. [topPadding] is the scroll view's padding
/// above the gallery. A group the table has not laid out in full yet (rows
/// that loaded since it was built) maps only the photos it has.
KnotSlotMapping mediaScrubberMapping(
  JustifiedMediaTable table,
  List<int> sectionSizes, {
  required double topPadding,
}) {
  final slots = <int>[];
  final offsets = <double>[];
  var start = 0;
  for (var s = 0; s < sectionSizes.length; s++) {
    final laidOut = s < table.sectionCount ? table.tileCountOf(s) : 0;
    final count = sectionSizes[s] < laidOut ? sectionSizes[s] : laidOut;
    for (var t = 0; t < count; t++) {
      final top =
          table.rectOf(t == 0 ? table.firstCellOf(s) : table.cellOf(s, t)).top +
          topPadding;
      if (offsets.isEmpty || top > offsets.last) {
        slots.add(start + t);
        offsets.add(top);
      }
    }
    start += sectionSizes[s];
  }
  if (slots.isEmpty || slots.first != 0) {
    slots.insert(0, 0);
    offsets.insert(0, offsets.isEmpty ? topPadding : offsets.first);
  }
  final lastSlot = start > 0 ? start - 1 : 0;
  return KnotSlotMapping(
    slots: slots,
    offsets: offsets,
    lastSlot: lastSlot < slots.last ? slots.last : lastSlot,
  );
}
