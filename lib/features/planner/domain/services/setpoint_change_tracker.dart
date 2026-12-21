/// Marks the schedule lines on which a CCR loop changes setpoint (#5923):
/// a line whose setpoint differs from the last loop line's. A line off the
/// loop has no setpoint and leaves the one in force as it was.
class SetpointChangeTracker {
  /// Two setpoints closer than this, in bar, are the same setpoint.
  static const double epsilon = 0.0005;

  double? _previous;

  /// Whether a line breathing [setpoint] (null off the loop) changes it.
  bool changesTo(double? setpoint) {
    if (setpoint == null) return false;
    final previous = _previous;
    _previous = setpoint;
    return previous != null && (setpoint - previous).abs() > epsilon;
  }
}
