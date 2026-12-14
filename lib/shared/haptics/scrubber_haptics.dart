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
/// How a boundary stands out depends on the pace. Crossing boundaries slowly,
/// the pulse pauses for [detentHold] after each detent, so the detent stands
/// clear. Crossing them faster than one per [fastCadence], the pulse runs on
/// through the detents, which feel like bumps in a hum rather than the only
/// thing left. Boundaries closer together than [boundaryGap] drop their
/// detent and pulse like an entry, so a sweep over many years never turns
/// into an even thumping.
class ScrubberHaptics {
  ScrubberHaptics(
    this._haptics, {
    required Iterable<int> boundaries,
    required this.lastSlot,
    Duration Function()? elapsed,
  }) : _boundaries = boundaries.toList()..sort(),
       _elapsed = elapsed ?? _sinceNow();

  /// The shortest time between two detents at boundaries.
  static const Duration boundaryGap = Duration(milliseconds: 120);

  /// Boundaries crossed closer together than this mark a fast drag, which
  /// keeps the pulse running through its detents.
  static const Duration fastCadence = Duration(milliseconds: 400);

  /// The shortest time between an entry tick and the feedback before it,
  /// which sets the pulse of a fast drag.
  static const Duration entryGap = Duration(milliseconds: 40);

  /// How long the pulse stays quiet after a detent on a slow drag.
  static const Duration detentHold = Duration(milliseconds: 120);

  /// The last slot of the track, the bottom end.
  final int lastSlot;

  final AppHaptics _haptics;
  final List<int> _boundaries;
  final Duration Function() _elapsed;
  Duration? _lastFeedback;
  Duration? _lastDetent;
  Duration? _lastBoundary;
  bool _fast = false;

  /// Time since the call, read from [clock] so tests can drive it.
  static Duration Function() _sinceNow() {
    final start = clock.now();
    return () => clock.now().difference(start);
  }

  /// The thumb was grabbed.
  void grab() => _haptics.confirm();

  /// The thumb moved from slot [from] to slot [to].
  void moved(int from, int to) {
    if (from == to) return;
    final now = _elapsed();
    if (to <= 0 || to >= lastSlot) {
      _detent(now);
      return;
    }
    if (_bucketOf(from) != _bucketOf(to)) {
      final previous = _lastBoundary;
      _lastBoundary = now;
      _fast = previous != null && now - previous < fastCadence;
      if (_sinceDetent(now) >= boundaryGap) {
        _detent(now);
        return;
      }
    }
    if (_since(now) >= entryGap && !_holding(now)) {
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
