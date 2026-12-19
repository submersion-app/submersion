import 'dart:math' as math;

/// The key a category query emits for a dive with no value. It never wins a
/// site's color while any dive there has a value.
const String kSiteMapNoValueKey = '';

/// The smallest a single site's bubble gets, in logical pixels.
const double kSiteBubbleMinRadius = 6;

/// The largest a single site's bubble gets.
const double kSiteBubbleMaxRadius = 28;

/// The largest a merged bubble gets: sites merged together may pass the
/// single-site maximum, up to this cap.
const double kMergedBubbleMaxRadius = 36;

/// The smallest a merged bubble gets, so it shows past its count badge even
/// when its sites' value is nothing (no money in the currency, no runtime).
const double kMergedBubbleMinRadius = 10;

/// Ascending boundaries between up to [classes] quantile classes.
///
/// Classes hold roughly equal numbers of sites, so colors stay spread
/// whether a log has a handful of sites or thousands. Fewer distinct values
/// give fewer classes; one distinct value, or none, gives no boundary.
/// Non-finite values are ignored.
List<double> quantileBreaks(Iterable<double> values, {int classes = 5}) {
  final sorted = [
    for (final v in values)
      if (v.isFinite) v,
  ]..sort();
  if (sorted.isEmpty || classes < 2) return const [];
  final smallest = sorted.first;
  final breaks = <double>[];
  for (var i = 1; i < classes; i++) {
    final index = math.min(
      (i * sorted.length / classes).ceil(),
      sorted.length - 1,
    );
    final value = sorted[index];
    if (value == smallest) continue;
    if (breaks.isNotEmpty && breaks.last == value) continue;
    breaks.add(value);
  }
  return breaks;
}

/// The class [value] falls in: the number of [breaks] it is at or above.
int quantileClass(double value, List<double> breaks) {
  var c = 0;
  for (final b in breaks) {
    if (value >= b) c++;
  }
  return c;
}

/// A bubble radius whose area is proportional to [value] out of [maxValue]:
/// [max] times the square root of the share, so a quarter of the value is a
/// quarter of the area. [min] and [cap] only bound it, holding up a value
/// too small to see and stopping a merged bubble from growing without end.
///
/// A missing or non-positive maximum, or a non-finite value, gives [min], so
/// a log where nothing was recorded draws every bubble small rather than
/// failing.
double bubbleRadius(
  double value,
  double maxValue, {
  double min = kSiteBubbleMinRadius,
  double max = kSiteBubbleMaxRadius,
  double cap = kMergedBubbleMaxRadius,
}) {
  if (!value.isFinite || !maxValue.isFinite || maxValue <= 0 || value <= 0) {
    return min;
  }
  final r = max * math.sqrt(value / maxValue);
  return r.clamp(min, cap);
}

/// The size at which a two-sided value takes the strongest class: the
/// median of the non-zero values' sizes, rounded up, and never below 2, so
/// the classes either side of no change both hold something.
int divergingSplit(Iterable<double> values) {
  final sizes = [
    for (final v in values)
      if (v.isFinite && v != 0) v.abs(),
  ]..sort();
  if (sizes.isEmpty) return 2;
  final mid = sizes.length ~/ 2;
  final median = sizes.length.isOdd
      ? sizes[mid]
      : (sizes[mid - 1] + sizes[mid]) / 2;
  return math.max(2, median.ceil());
}

/// The class of a two-sided [value] given [split]: 0 for [split] or more
/// fewer, 1 for fewer, 2 for no change, 3 for more, 4 for [split] or more
/// more.
int divergingClass(double value, int split) {
  if (value <= -split) return 0;
  if (value < 0) return 1;
  if (value == 0) return 2;
  if (value < split) return 3;
  return 4;
}

/// The recorded key with the most dives; a tie goes to the smaller key.
/// Null when no dive has a value.
String? dominantKey(Map<String, int> counts) {
  String? best;
  var bestCount = 0;
  for (final MapEntry(:key, :value) in counts.entries) {
    if (key == kSiteMapNoValueKey || value <= 0) continue;
    if (value > bestCount ||
        (value == bestCount && best != null && key.compareTo(best) < 0)) {
      best = key;
      bestCount = value;
    }
  }
  return best;
}

/// Adds per-key dive counts, for a bubble that merges several sites.
Map<String, int> combineKeyCounts(Iterable<Map<String, int>> parts) {
  final total = <String, int>{};
  for (final part in parts) {
    for (final MapEntry(:key, :value) in part.entries) {
      total[key] = (total[key] ?? 0) + value;
    }
  }
  return total;
}

/// The recorded keys ordered by total dives across [perSite], most first,
/// ties by key, at most [limit] of them. These are the keys that get a color
/// of their own; the rest share "Other".
List<String> rankedKeys(Iterable<Map<String, int>> perSite, {int limit = 7}) {
  final total = combineKeyCounts(perSite)..remove(kSiteMapNoValueKey);
  final keys = total.keys.toList()
    ..sort((a, b) {
      final byCount = total[b]!.compareTo(total[a]!);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  return keys.take(limit).toList();
}
