import 'package:submersion/shared/haptics/app_haptics.dart';

/// Haptics for a hold that charges up, such as the ring of the hold-to-edit
/// gesture (issue #5732).
///
/// Fed the charge's progress every frame, it ticks finely
/// ([AppHaptics.selection]) through the first stretch, then pulses
/// ([AppHaptics.pulse]) ever closer together, and gives one firm detent
/// ([AppHaptics.detent]) when the charge is full: it feels like charging.
/// A charge that runs back gives nothing.
class ChargeHaptics {
  ChargeHaptics(this._haptics, {required this.fillTime});

  /// How long a full charge takes, which turns progress into time.
  final Duration fillTime;

  final AppHaptics _haptics;
  Duration? _lastTick;
  double _progress = -1;
  bool _full = false;

  /// The stretches of the charge, as the progress each one ends at and the
  /// shortest time between two of its ticks.
  static const List<(double, Duration)> _stretches = [
    (0.3, Duration(milliseconds: 120)),
    (0.6, Duration(milliseconds: 80)),
    (1.0, Duration(milliseconds: 50)),
  ];

  /// The charge is at [progress], from 0 to 1.
  void update(double progress) {
    if (_full || progress <= _progress) return;
    _progress = progress;
    if (progress >= 1) {
      _full = true;
      _haptics.detent();
      return;
    }
    final at = fillTime * progress;
    final stretch = _stretches.indexWhere((s) => progress < s.$1);
    final gap = _stretches[stretch].$2;
    final last = _lastTick;
    if (last != null && at - last < gap) return;
    _lastTick = at;
    if (stretch == 0) {
      _haptics.selection();
    } else {
      _haptics.pulse();
    }
  }

  /// Starts the ramp over, for a new hold.
  void reset() {
    _lastTick = null;
    _progress = -1;
    _full = false;
  }
}
