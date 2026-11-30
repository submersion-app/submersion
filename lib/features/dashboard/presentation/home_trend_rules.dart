import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

/// The rules every Home panel follows before it shows a comparison, a
/// change or a best, so a diver with 5 dives and one with 15,000 are
/// treated the same way. Where a rule says no, the panel leaves the line
/// out rather than showing "+0" or "n/a".

/// The fewest dives each side of a comparison needs.
const int homeMinDivesPerPeriod = 5;

/// Whether two periods with [recent] and [prior] dives can be compared.
bool homeCanCompare(int recent, int prior) =>
    recent >= homeMinDivesPerPeriod && prior >= homeMinDivesPerPeriod;

/// The rolling twelve months that end at the start of tomorrow after
/// [now], moved back [yearsBack] whole years. Never a calendar year, so
/// January does not empty every comparison.
({DateTime start, DateTime end}) homeRollingYear(
  DateTime now, {
  int yearsBack = 0,
}) {
  final end = DateTime(now.year - yearsBack, now.month, now.day + 1);
  return (start: DateTime(end.year - 1, end.month, end.day), end: end);
}

/// The fewest months with dives a monthly sparkline needs: fewer draws a
/// line that is mostly flat zeros and says nothing.
const int homeMinSparklineMonths = 3;

/// Whether a monthly series has enough months with dives to draw.
bool homeSparklineMonths(List<double> monthly) =>
    monthly.where((v) => v > 0).length >= homeMinSparklineMonths;

/// The month with the most dives (the later one on a tie), or null when
/// fewer than two months have any: one active month is not a "busiest".
MonthCount? homeBusiestMonth(List<MonthCount> months) {
  final active = months.where((m) => m.count > 0).toList();
  if (active.length < 2) return null;
  var best = active.first;
  for (final m in active.skip(1)) {
    if (m.count >= best.count) best = m;
  }
  return best;
}

/// How the top segment's share moved between two periods.
class HomeShareShift {
  final String label;

  /// Signed, in whole percentage points.
  final int points;

  const HomeShareShift({required this.label, required this.points});
}

/// The change in share of [recent]'s largest segment against [prior], or
/// null when either period has too few dives or the rounded change is 0.
/// A label missing from [prior] counts as 0 there.
///
/// [recentDives] and [priorDives] are the periods' dive counts. Pass them
/// where a dive can fall in several segments (a dive on two gases counts
/// under both), or the segment counts would overstate the dives; without
/// them the segment counts are summed.
HomeShareShift? homeTopShareShift(
  List<DistributionSegment> recent,
  List<DistributionSegment> prior, {
  int? recentDives,
  int? priorDives,
}) {
  int total(List<DistributionSegment> s) => s.fold(0, (a, b) => a + b.count);
  if (recent.isEmpty ||
      !homeCanCompare(
        recentDives ?? total(recent),
        priorDives ?? total(prior),
      )) {
    return null;
  }
  final top = recent.reduce((a, b) => b.percentage > a.percentage ? b : a);
  final before = prior
      .where((s) => s.label == top.label)
      .fold<double>(0, (a, s) => a + s.percentage);
  final points = (top.percentage - before).round();
  if (points == 0) return null;
  return HomeShareShift(label: top.label, points: points);
}

/// The mean of [series]'s second half less the mean of its first half
/// (the first half is the first `length ~/ 2` points), or null unless
/// each half has at least [homeMinDivesPerPeriod] points.
double? homeHalvesChange(List<double> series) {
  final mid = series.length ~/ 2;
  if (mid < homeMinDivesPerPeriod ||
      series.length - mid < homeMinDivesPerPeriod) {
    return null;
  }
  double mean(Iterable<double> v) => v.reduce((a, b) => a + b) / v.length;
  return mean(series.skip(mid)) - mean(series.take(mid));
}
