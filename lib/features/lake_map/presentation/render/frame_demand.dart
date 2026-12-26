import 'dart:math' as math;

/// Tells a 3D view when it may stop drawing: once nothing it shows has
/// changed for [settle].
///
/// Drawn on every display frame, an unchanged lake would keep the GPU at
/// work, and drain a phone's battery, for as long as its page is open.
class FrameDemand {
  FrameDemand({this.settle = const Duration(seconds: 2)});

  /// How long the view goes on after the last change. More than a second:
  /// the tile budget grows on what it saw in one, and each growth is a
  /// change that brings more detail to a camera standing still. Its first
  /// judgement takes longer, so the view also counts as changing until then.
  final Duration settle;

  /// A frame counts as no longer than this, in seconds: after a pause the
  /// view still draws a few frames before it rests.
  static const double _longestFrame = 0.1;

  double _still = 0;

  /// Something changed, or is about to.
  void wake() => _still = 0;

  /// Records a frame drawn [dt] seconds after the one before, [changed]
  /// from it or not. False when the view may stop.
  bool frame(double dt, {required bool changed}) {
    if (changed) {
      wake();
      return true;
    }
    _still += math.min(dt, _longestFrame);
    return _still * Duration.microsecondsPerSecond < settle.inMicroseconds;
  }
}

/// The first of [times] after [now]; null when there is none. One already
/// past is no reason to wake a view: it was free to act on it.
DateTime? firstAfter(DateTime now, Iterable<DateTime?> times) {
  DateTime? first;
  for (final time in times) {
    if (time == null || !time.isAfter(now)) continue;
    if (first == null || time.isBefore(first)) first = time;
  }
  return first;
}
