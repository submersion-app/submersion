import 'package:submersion/shared/haptics/app_haptics.dart';

/// Haptics for a thumb dragged through a list's slots, such as the list
/// scrubber (issue #5715).
///
/// Grabbing the thumb confirms. While it moves it ticks when it crosses a
/// boundary between the buckets the track is labelled with (a month, a year,
/// a letter), never on every slot, so a long log feels like detents rather
/// than a buzz. Ticks closer than [minGap] are dropped, which keeps a fast
/// sweep over many boundaries a fine rattle. Reaching either end always
/// ticks.
class ScrubberHaptics {
  ScrubberHaptics(
    this._haptics, {
    required Iterable<int> boundaries,
    required this.lastSlot,
    Duration Function()? elapsed,
  }) : _boundaries = boundaries.toList()..sort(),
       _elapsed = elapsed ?? _stopwatch();

  /// The shortest time between two boundary ticks.
  static const Duration minGap = Duration(milliseconds: 50);

  /// The last slot of the track, the bottom end.
  final int lastSlot;

  final AppHaptics _haptics;
  final List<int> _boundaries;
  final Duration Function() _elapsed;
  Duration? _lastTick;

  static Duration Function() _stopwatch() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  /// The thumb was grabbed.
  void grab() => _haptics.confirm();

  /// The thumb moved from slot [from] to slot [to].
  void moved(int from, int to) {
    if (from == to) return;
    final now = _elapsed();
    if (to <= 0 || to >= lastSlot) {
      _tick(now);
      return;
    }
    if (_bucketOf(from) == _bucketOf(to)) return;
    final last = _lastTick;
    if (last != null && now - last < minGap) return;
    _tick(now);
  }

  void _tick(Duration now) {
    _lastTick = now;
    _haptics.selection();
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
