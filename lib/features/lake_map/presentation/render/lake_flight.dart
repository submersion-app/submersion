import 'dart:math' as math;

import 'package:vector_math/vector_math.dart' as vm;

/// A camera pose: eye position, yaw and pitch in radians, as the fly camera
/// takes them (yaw 0 looks along -Z, pitch below 0 looks down).
typedef LakePose = ({vm.Vector3 position, double yaw, double pitch});

/// A short animated flight of the lake map's camera from one pose to
/// another (issue #5327), so jumping to a dive site keeps the diver
/// oriented instead of cutting to it.
///
/// Eases in and out, turns the short way round, and over a long distance
/// rises on the way, so the camera passes over the shore instead of
/// through it.
class LakeFlight {
  LakeFlight({
    required this.from,
    required this.to,
    this.seconds = usualSeconds,
    this.pivot,
  }) : _yawDelta = _shortest(to.yaw - from.yaw),
       _lift = math.min(
         1500.0,
         0.25 *
             vm.Vector2(
               to.position.x - from.position.x,
               to.position.z - from.position.z,
             ).length,
       );

  /// How long a flight to another place takes.
  static const double usualSeconds = 1.6;

  final LakePose from;
  final LakePose to;
  final double seconds;

  /// The spot to circle on the way, which stays where it is in the view; null
  /// flies straight.
  final vm.Vector3? pivot;
  final double _yawDelta;
  final double _lift;
  double _t = 0;

  /// Whether the flight has reached [to].
  bool get done => _t >= 1;

  /// Advances the flight by [dt] seconds and returns the pose there.
  LakePose step(double dt) {
    _t = math.min(1, _t + (seconds <= 0 ? 1 : dt / seconds));
    final s = _t * _t * (3 - 2 * _t); // smoothstep
    final pivot = this.pivot;
    final position = pivot == null
        ? (from.position + (to.position - from.position) * s
            ..y += _lift * math.sin(math.pi * s))
        : circled(from.position, pivot, _yawDelta * s);
    return (
      position: position,
      yaw: done ? from.yaw + _yawDelta : from.yaw + _yawDelta * s,
      pitch: from.pitch + (to.pitch - from.pitch) * s,
    );
  }

  /// [eye] carried around [pivot] as the view turns by [yaw] with it.
  static vm.Vector3 circled(vm.Vector3 eye, vm.Vector3 pivot, double yaw) {
    final off = eye - pivot;
    final c = math.cos(yaw), s = math.sin(yaw);
    return pivot +
        vm.Vector3(off.x * c + off.z * s, off.y, -off.x * s + off.z * c);
  }

  /// [a] wrapped into (-pi, pi].
  static double _shortest(double a) {
    final wrapped = (a + math.pi) % (2 * math.pi) - math.pi;
    return wrapped == -math.pi ? math.pi : wrapped;
  }
}
