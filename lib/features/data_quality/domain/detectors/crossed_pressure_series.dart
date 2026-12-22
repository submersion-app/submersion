import 'package:submersion/features/data_quality/domain/quality_thresholds.dart';

/// What a cylinder's record and its pressure series say about either end of
/// the dive, in bar: null where one says nothing (no recorded value, or a
/// series that began late or stopped before surfacing).
typedef CylinderEnds = ({
  String tankId,
  double? recordStart,
  double? recordEnd,
  double? seriesStart,
  double? seriesEnd,
});

/// Pairs of cylinders whose pressure series sit on each other (issue #5500):
/// each series starts within [QualityThresholds.pressureCrossedMatchBar] of
/// the other cylinder's recorded start and ends within
/// [QualityThresholds.pressureEndpointMismatchBar] of its recorded end, and
/// the pair fits that way better than it fits its own records by more than
/// the match. The fix is to move each series to the other cylinder and leave
/// the records where they are.
///
/// The start is held tight because a record's begin is the series' first
/// reading. The end is looser: the series end is its last reading at or
/// before surfacing, which can sit a few bar above a record taken after.
///
/// A Shearwater Cloud import routed a transmitter's samples by order when
/// its first one was the "no reading" value, so a sidemount pair's series
/// landed on each other's cylinder while `<tankdata>` set each record right.
/// Twins that fit either way are no evidence and are left out, and a
/// cylinder joins one pair at most, the first it fits in [cylinders] order.
List<(String, String)> crossedPressureSeriesPairs(
  List<CylinderEnds> cylinders,
) {
  final paired = <String>{};
  final pairs = <(String, String)>[];
  for (var i = 0; i < cylinders.length; i++) {
    final a = cylinders[i];
    if (paired.contains(a.tankId)) continue;
    for (var j = i + 1; j < cylinders.length; j++) {
      final b = cylinders[j];
      if (paired.contains(b.tankId)) continue;
      if (!_crossed(a, b)) continue;
      paired.addAll([a.tankId, b.tankId]);
      pairs.add((a.tankId, b.tankId));
      break;
    }
  }
  return pairs;
}

bool _crossed(CylinderEnds a, CylinderEnds b) {
  const match = QualityThresholds.pressureCrossedMatchBar;
  const endMatch = QualityThresholds.pressureEndpointMismatchBar;
  final crossedStarts = [
    _gap(a.recordStart, b.seriesStart),
    _gap(b.recordStart, a.seriesStart),
  ];
  final crossedEnds = [
    _gap(a.recordEnd, b.seriesEnd),
    _gap(b.recordEnd, a.seriesEnd),
  ];
  if (crossedStarts.any((gap) => gap == null || gap > match)) return false;
  if (crossedEnds.any((gap) => gap == null || gap > endMatch)) return false;
  final crossedTotal = [
    ...crossedStarts,
    ...crossedEnds,
  ].fold(0.0, (sum, gap) => sum + gap!);
  final ownTotal =
      _gap(a.recordStart, a.seriesStart)! +
      _gap(a.recordEnd, a.seriesEnd)! +
      _gap(b.recordStart, b.seriesStart)! +
      _gap(b.recordEnd, b.seriesEnd)!;
  return crossedTotal + match < ownTotal;
}

double? _gap(double? x, double? y) =>
    x == null || y == null ? null : (x - y).abs();
