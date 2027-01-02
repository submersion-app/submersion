import 'package:equatable/equatable.dart';

/// How many dives each of two groups has at a site, or at several sites
/// merged into one bubble (issue #6431).
class SiteCompareCounts extends Equatable {
  const SiteCompareCounts(this.first, this.second, this.both);

  final int first;
  final int second;

  /// Dives in both groups, which count in [first] and in [second].
  final int both;

  /// Dives in either group, each once.
  int get either => first + second - both;

  /// Which group leads: -1 when only the first has dived here, 1 when only
  /// the second has, 0 when neither leads; null with no dive of either.
  double? get balance {
    final total = first + second;
    return total == 0 ? null : (second - first) / total;
  }

  SiteCompareCounts operator +(SiteCompareCounts other) => SiteCompareCounts(
    first + other.first,
    second + other.second,
    both + other.both,
  );

  @override
  List<Object?> get props => [first, second, both];
}

/// Where a lead starts, and where it becomes a wide one. Fixed, not
/// quantiles of the data: "even" has to mean even whatever the log holds.
const double _leadFrom = 0.2;
const double _wideLeadFrom = 0.6;

/// Room for a balance that is exactly on a break to round either way.
const double _rounding = 1e-9;

/// The class of a [balance]: 0 mostly the first group, 1 more of it, 2
/// even, 3 more of the second, 4 mostly the second. A balance on a break is
/// in the milder class.
int compareClass(double balance) {
  final lead = balance.abs();
  final step = lead > _wideLeadFrom + _rounding
      ? 2
      : lead > _leadFrom + _rounding
      ? 1
      : 0;
  return balance < 0 ? 2 - step : 2 + step;
}

/// One site that either group has dived.
class SiteCompareRow extends Equatable {
  const SiteCompareRow({
    required this.siteId,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.counts,
  });

  final String siteId;
  final String name;
  final double latitude;
  final double longitude;
  final SiteCompareCounts counts;

  @override
  List<Object?> get props => [siteId, name, latitude, longitude, counts];
}
