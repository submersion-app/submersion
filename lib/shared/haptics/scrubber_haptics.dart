import 'package:clock/clock.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// Haptics for a thumb dragged through a list's slots, such as the list
/// scrubber (issue #5715).
///
/// Grabbing the thumb confirms. While it moves, every entry it passes gives a
/// short click ([AppHaptics.pulse]), at most one per [entryGap], so a fast
/// drag hums as an even pulse. Crossing a boundary between the buckets the
/// track is labelled with (a month, a year, a letter) gives the firmest
/// feedback ([AppHaptics.detent]) instead, and reaching either end always
/// does.
///
/// How a boundary stands out depends on how fast the finger moves, as it
/// would over a ribbed surface. Below [fastSpeed] the pulse pauses for
/// [detentHold] after each detent, so the detent stands clear; above it the
/// pulse runs on through the detents, which feel like bumps in a hum rather
/// than the only thing left. Boundaries closer together than [boundaryGap]
/// drop their detent and pulse like an entry, so a sweep over many years
/// never turns into an even thumping.
class ScrubberHaptics {
  ScrubberHaptics(
    this._haptics, {
    required Iterable<int> boundaries,
    required int lastSlot,
    Duration Function()? elapsed,
  }) : _boundaries = boundaries.toList()..sort(),
       _lastSlot = lastSlot,
       _elapsed = elapsed ?? _sinceNow();

  /// The shortest time between two detents at boundaries.
  static const Duration boundaryGap = Duration(milliseconds: 120);

  /// The finger speed, in logical pixels a second, above which a drag is
  /// fast and keeps the pulse running through its detents: about 2.5 cm a
  /// second on a phone.
  static const double fastSpeed = 150;

  /// The shortest stretch of time a speed sample covers; finer updates are
  /// added up, so two events in one frame do not read as an infinite speed.
  static const Duration speedSample = Duration(milliseconds: 16);

  /// A sample after a pause this long replaces the smoothed speed rather
  /// than blending into it, so a finger that rests and then creeps is slow at
  /// once.
  static const Duration speedReset = Duration(milliseconds: 100);

  /// The shortest time between an entry tick and the feedback before it,
  /// which sets the pulse of a fast drag.
  static const Duration entryGap = Duration(milliseconds: 40);

  /// How long the pulse stays quiet after a detent on a slow drag.
  static const Duration detentHold = Duration(milliseconds: 120);

  final AppHaptics _haptics;
  List<int> _boundaries;
  int _lastSlot;

  /// The end the thumb last arrived at, 0 or the last slot, or null once it
  /// has left it; an end gives its detent on arrival, not again while the
  /// thumb jitters there.
  int? _atEnd;
  final Duration Function() _elapsed;
  Duration? _lastFeedback;
  Duration? _lastDetent;
  Duration? _sampleStart;
  double _sampleDistance = 0;
  double? _speed;

  /// Time since the call, read from [clock] so tests can drive it.
  static Duration Function() _sinceNow() {
    final start = clock.now();
    return () => clock.now().difference(start);
  }

  /// The thumb was grabbed.
  void grab() => _haptics.confirm();

  /// The list changed under the thumb: new [boundaries] or a new
  /// [lastSlot], as rows load or a sync adds some.
  void track({required Iterable<int> boundaries, required int lastSlot}) {
    _boundaries = boundaries.toList()..sort();
    _lastSlot = lastSlot;
  }

  /// The finger moved [dy] logical pixels along the track.
  void dragged(double dy) {
    final now = _elapsed();
    final start = _sampleStart;
    _sampleDistance += dy.abs();
    if (start == null) {
      _sampleStart = now;
      return;
    }
    final span = now - start;
    if (span < speedSample) return;
    final sample = _sampleDistance / (span.inMicroseconds / 1e6);
    final speed = _speed;
    // Smoothed, so one jerky update does not flip the feel; a sample after a
    // pause starts afresh.
    _speed = speed == null || span >= speedReset
        ? sample
        : speed * 0.6 + sample * 0.4;
    _sampleStart = now;
    _sampleDistance = 0;
  }

  bool get _fast => (_speed ?? 0) > fastSpeed;

  /// The thumb moved from slot [from] to slot [to].
  void moved(int from, int to) {
    if (from == to) return;
    final now = _elapsed();
    if (to <= 0 || to >= _lastSlot) {
      final end = to <= 0 ? 0 : _lastSlot;
      if (_atEnd != end) _detent(now);
      _atEnd = end;
      return;
    }
    // The end is left only two slots away, so a finger trembling between
    // the end and its neighbour does not detent again and again.
    final atEnd = _atEnd;
    if (atEnd != null && (to - atEnd).abs() >= 2) _atEnd = null;
    var droppedBoundary = false;
    if (_bucketOf(from) != _bucketOf(to)) {
      if (_sinceDetent(now) >= boundaryGap) {
        _detent(now);
        return;
      }
      droppedBoundary = true;
    }
    // A boundary too close to the last detent still pulses, even within the
    // pause, so no boundary passes unfelt.
    if (_since(now) >= entryGap && (droppedBoundary || !_holding(now))) {
      _feedback(now, _haptics.pulse);
    }
  }

  void _detent(Duration now) {
    _lastDetent = now;
    _feedback(now, _haptics.detent);
  }

  bool _holding(Duration now) {
    final last = _lastDetent;
    return !_fast && last != null && now - last < detentHold;
  }

  Duration _sinceDetent(Duration now) {
    final last = _lastDetent;
    return last == null ? now + boundaryGap : now - last;
  }

  Duration _since(Duration now) {
    final last = _lastFeedback;
    return last == null ? now + boundaryGap + entryGap : now - last;
  }

  void _feedback(Duration now, void Function() feedback) {
    _lastFeedback = now;
    feedback();
  }

  /// How many boundaries lie at or before [slot].
  int _bucketOf(int slot) {
    var low = 0;
    var high = _boundaries.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (_boundaries[mid] <= slot) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }
}
