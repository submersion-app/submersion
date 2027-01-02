import 'dart:math' as math;

import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/services/dive_profile_matcher.dart';

/// Depth in metres at minutes into the dive, straight lines between.
typedef DepthKnots = List<(double, double)>;

/// A reef dive with enough shape to be recognised by.
const DepthKnots reefDive = [
  (0, 0),
  (3, 18),
  (10, 22),
  (16, 14),
  (22, 19),
  (30, 11),
  (36, 5),
  (40, 5),
  (42, 0),
];

/// As deep and as long as [reefDive], but another dive.
const DepthKnots wallDive = [
  (0, 0),
  (2, 10),
  (12, 12),
  (20, 22),
  (28, 16),
  (34, 9),
  (39, 5),
  (42, 0),
];

/// What a computer recorded of [knots]: a sample every [interval] seconds,
/// [ripple] metres of its own noise, depths times [scale], and [lead]
/// seconds at the surface before the descent.
List<DepthReading> recordDive(
  DepthKnots knots, {
  int interval = 10,
  double ripple = 0,
  double scale = 1,
  int lead = 0,
}) {
  double depthAt(double minute) {
    for (var i = 1; i < knots.length; i++) {
      final (t0, d0) = knots[i - 1];
      final (t1, d1) = knots[i];
      if (minute <= t1) return d0 + (d1 - d0) * (minute - t0) / (t1 - t0);
    }
    return 0;
  }

  final end = (knots.last.$1 * 60).round();
  return [
    for (var t = -lead; t <= end; t += interval)
      (
        seconds: t + lead,
        depth: t <= 0
            ? 0.0
            : math.max(0, depthAt(t / 60) * scale + ripple * math.sin(t / 47)),
      ),
  ];
}

/// A logged dive holding [readings].
domain.Dive recordedDive(
  String id,
  DateTime start,
  List<DepthReading> readings, {
  String? model,
  String? serial,
  String? diverId,
}) => domain.Dive(
  id: id,
  diverId: diverId,
  dateTime: start,
  entryTime: start,
  runtime: Duration(seconds: readings.last.seconds),
  maxDepth: readings.map((r) => r.depth).reduce(math.max),
  diveComputerModel: model,
  diveComputerSerial: serial,
  profile: [
    for (final r in readings)
      domain.DiveProfilePoint(timestamp: r.seconds, depth: r.depth),
  ],
);
