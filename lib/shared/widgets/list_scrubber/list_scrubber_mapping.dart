import 'dart:math' as math;

/// Where a [ListScrubber]'s loaded slots sit in its list's scroll extent,
/// for a list whose rows are not spread evenly over it (issue #5449).
///
/// Without one, the scrubber assumes they are: slot `i` of `n` loaded at
/// `i / (n - 1)` of the extent.
abstract class ListScrubberMapping {
  /// The scroll offset that shows [slot], which may fall between two slots.
  double scrollForSlot(num slot, {required double maxScrollExtent});

  /// Where [pixels] falls among the loaded slots, between slots as a
  /// fraction.
  double slotForScroll(double pixels, {required double maxScrollExtent});
}

/// A mapping through known points: slot [slots] `[i]` is shown at offset
/// [offsets] `[i]`, and slots between two points share the distance between
/// them evenly.
///
/// Rows of a gallery hold several slots at one offset, so a point is the
/// first slot of each row. Points the extent cannot reach, the rows of the
/// last screen, all show at the end of the extent; there the end stands for
/// [lastSlot], so a list scrolled to its end puts the thumb on the last
/// slot.
class KnotSlotMapping implements ListScrubberMapping {
  KnotSlotMapping({
    required List<int> slots,
    required List<double> offsets,
    required this.lastSlot,
  }) : assert(slots.isNotEmpty && slots.length == offsets.length),
       assert(slots.first == 0),
       _slots = List.unmodifiable(slots),
       _offsets = List.unmodifiable(offsets);

  final List<int> _slots;
  final List<double> _offsets;

  /// The last loaded slot.
  final int lastSlot;

  @override
  double scrollForSlot(num slot, {required double maxScrollExtent}) {
    final max = math.max(0.0, maxScrollExtent);
    double at(int i) => _offsets[i].clamp(0.0, max);
    if (slot <= _slots.first) return at(0);
    // The last point at or before [slot].
    final i = _lastAtOrBefore(_slots, slot);
    if (i == _slots.length - 1) return at(i);
    final share = (slot - _slots[i]) / (_slots[i + 1] - _slots[i]);
    return at(i) + share * (at(i + 1) - at(i));
  }

  @override
  double slotForScroll(double pixels, {required double maxScrollExtent}) {
    final max = math.max(0.0, maxScrollExtent);
    final p = pixels.clamp(0.0, max);
    final (:slots, :offsets) = _reachable(max);
    if (p <= offsets.first) {
      return offsets.first >= max ? slots.last.toDouble() : slots.first * 1.0;
    }
    final i = _lastAtOrBefore(offsets, p);
    if (i == offsets.length - 1) return slots.last.toDouble();
    final share = (p - offsets[i]) / (offsets[i + 1] - offsets[i]);
    return slots[i] + share * (slots[i + 1] - slots[i]);
  }

  double? _reachableFor;
  ({List<int> slots, List<double> offsets})? _reachableCache;

  /// The points an extent of [max] reaches, then the end standing for the
  /// last slot. Points clamped to the end drop out: the end is theirs. Kept
  /// for the last extent asked about, since every scrolled frame asks.
  ({List<int> slots, List<double> offsets}) _reachable(double max) {
    final cached = _reachableCache;
    if (cached != null && _reachableFor == max) return cached;
    final slots = <int>[];
    final offsets = <double>[];
    for (var i = 0; i < _slots.length; i++) {
      if (_offsets[i] >= max) break;
      slots.add(_slots[i]);
      offsets.add(math.max(0.0, _offsets[i]));
    }
    slots.add(math.max(lastSlot, slots.isEmpty ? 0 : slots.last));
    offsets.add(max);
    _reachableFor = max;
    return _reachableCache = (slots: slots, offsets: offsets);
  }

  /// The index of the last of [values], which do not decrease, at or before
  /// [x]; 0 when none is.
  static int _lastAtOrBefore(List<num> values, num x) {
    var low = 0;
    var high = values.length - 1;
    while (low < high) {
      final mid = (low + high + 1) ~/ 2;
      if (values[mid] <= x) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low;
  }
}
