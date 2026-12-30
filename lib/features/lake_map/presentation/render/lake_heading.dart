import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:equatable/equatable.dart';
import 'package:vector_math/vector_math.dart' as vm;

/// Which way a lake view looks, for its compass (issue #6220).
class LakeHeading extends Equatable {
  const LakeHeading({required this.bearing, required this.tilt});

  /// The heading of a camera looking along [forward].
  factory LakeHeading.of(vm.Vector3 forward) => LakeHeading(
    // Straight down has no bearing; the chart, which looks there, is north up.
    bearing: forward.x.abs() < 1e-9 && forward.z.abs() < 1e-9
        ? 0
        : math.atan2(forward.x, forward.z),
    tilt: math.asin((-forward.y).clamp(-1.0, 1.0)),
  );

  /// Radians clockwise from north.
  final double bearing;

  /// Radians the view looks down: 0 is level, pi / 2 straight down.
  final double tilt;

  /// The least the rose is tilted: seen level it would be a line, and from
  /// below it would read mirrored.
  static const double minRoseTilt = 30 * math.pi / 180;

  double get roseTilt => math.max(tilt, minRoseTilt);

  /// Where the point at [direction] (radians clockwise from north) of a rose
  /// lying level, with a radius of 1, shows on the screen (y down).
  Offset roseOffset(double direction) {
    final a = direction - bearing;
    return Offset(math.sin(a), -math.cos(a) * math.sin(roseTilt));
  }

  @override
  List<Object?> get props => [bearing, tilt];
}
