import 'package:clock/clock.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// Haptics for a thumb dragged through a list's slots, such as the list
/// scrubber (issue #5715).
///
/// Grabbing the thumb confirms. While it moves, every entry it passes gives
/// the finest tick ([AppHaptics.selection]), at most one per [entryGap], so
/// a fast drag pulses evenly instead of buzzing. Crossing a boundary between
/// the buckets the track is labelled with (a month, a year, a letter) gives a
/// firmer detent ([AppHaptics.detent]) instead, at most one per [boundaryGap];
/// reaching either end always does.
class ScrubberHaptics {
  ScrubberHaptics(
    this._haptics, {
    required Iterable<int> boundaries,
    required this.lastSlot,
    Duration Function()? elapsed,
  }) : _boundaries = boundaries.toList()..sort(),
       _elapsed = elapsed ?? _sinceNow();

  /// The shortest time between two detents at boundaries.
  static const Duration boundaryGap = Duration(milliseconds: 50);

  /// The shortest time between an entry tick and the feedback before it,
  /// which sets the pulse of a fast drag.
  static const Duration entryGap = Duration(milliseconds: 70);

  /// The last slot of the track, the bottom end.
  final int lastSlot;

  final AppHaptics _haptics;
  final List<int> _boundaries;
  final Duration Function() _elapsed;
  Duration? _lastFeedback;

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
      _feedback(now, _haptics.detent);
    } else if (_bucketOf(from) != _bucketOf(to)) {
      if (_since(now) >= boundaryGap) _feedback(now, _haptics.detent);
    } else if (_since(now) >= entryGap) {
      _feedback(now, _haptics.selection);
    }
  }

  Duration _since(Duration now) {
    final last = _lastFeedback;
    return last == null ? now + entryGap : now - last;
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
