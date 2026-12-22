import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/visibility/effective_visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';

/// A dive a trip's scale change may re-rate (issue #5543): its stored range
/// and the water type it reads on when no trip lends a scale.
typedef ReRateDive = ({
  String diveId,
  WaterType? waterType,
  VisibilityRange range,
});

/// One dive's re-rating: the chip its range was on, and the range that chip
/// covers on the new scale.
typedef ReRateMove = ({
  String diveId,
  VisibilityBand band,
  VisibilityRange from,
  VisibilityRange to,
});

/// Dives sharing a re-rating, as the dialog lists them.
typedef ReRateGroup = ({
  VisibilityBand band,
  VisibilityRange from,
  VisibilityRange to,
  int count,
});

/// The re-ratings a trip's change from [oldTripScale] to [newTripScale]
/// offers (null meaning the diver's own scale for each dive's water type).
///
/// Only a range that is exactly a chip on the scale the dive read on before
/// moves, since only a chip says which band the diver meant; a typed range,
/// or one spanning bands, is left as logged. A band that covers the same
/// range on both scales offers nothing.
List<ReRateMove> reRateMoves({
  required Iterable<ReRateDive> dives,
  required VisibilityScales diverScales,
  required VisibilityScale? oldTripScale,
  required VisibilityScale? newTripScale,
}) => [
  for (final dive in dives)
    ?_move(dive, diverScales, oldTripScale, newTripScale),
];

ReRateMove? _move(
  ReRateDive dive,
  VisibilityScales diverScales,
  VisibilityScale? oldTripScale,
  VisibilityScale? newTripScale,
) {
  final before = effectiveVisibilityScale(
    diverScales: diverScales,
    waterType: dive.waterType,
    tripScale: oldTripScale,
  );
  final after = effectiveVisibilityScale(
    diverScales: diverScales,
    waterType: dive.waterType,
    tripScale: newTripScale,
  );
  final band = before.bandMatching(dive.range);
  if (band == null) return null;
  final to = after.rangeFor(band);
  if (to == dive.range) return null;
  return (diveId: dive.diveId, band: band, from: dive.range, to: to);
}

/// [moves] grouped by band, then old and new range, best band first.
List<ReRateGroup> groupReRateMoves(List<ReRateMove> moves) {
  final counts = <(VisibilityBand, VisibilityRange, VisibilityRange), int>{};
  for (final m in moves) {
    final key = (m.band, m.from, m.to);
    counts[key] = (counts[key] ?? 0) + 1;
  }
  final groups = [
    for (final MapEntry(key: (band, from, to), value: count) in counts.entries)
      (band: band, from: from, to: to, count: count),
  ];
  // Excellent, Good, Moderate, Poor: the enum runs the other way.
  groups.sort((a, b) => b.band.index.compareTo(a.band.index));
  return groups;
}
