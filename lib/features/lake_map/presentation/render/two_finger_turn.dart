import 'dart:math' as math;

/// Turn of two fingers around each other, with a snap threshold: small
/// turns (fingers wobble while zooming or dragging) are ignored; once the
/// fingers turned past [snapAngle] since they went down, every further turn
/// is passed on, without a jump at the threshold.
class TwoFingerTurn {
  TwoFingerTurn({this.snapAngle = 15 * math.pi / 180});

  final double snapAngle;
  double? _lastAngle;
  double _sinceDown = 0;
  bool _snapped = false;

  /// Whether the turn has snapped in during the current gesture.
  bool get snapped => _snapped;

  /// Starts a new gesture (finger count changed).
  void reset() {
    _lastAngle = null;
    _sinceDown = 0;
    _snapped = false;
  }

  /// Feeds the angle of the line between the fingers (radians); returns the
  /// turn to apply now (0 below the threshold or on the first sample).
  double update(double angle) {
    final last = _lastAngle;
    _lastAngle = angle;
    if (last == null) return 0;
    var delta = angle - last;
    if (delta > math.pi) delta -= 2 * math.pi;
    if (delta < -math.pi) delta += 2 * math.pi;
    if (_snapped) return delta;
    _sinceDown += delta;
    if (_sinceDown.abs() >= snapAngle) _snapped = true;
    return 0;
  }
}
