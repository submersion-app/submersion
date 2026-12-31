import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show RangeValues;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The app's haptic feedback, by intent rather than strength (issue #5715).
///
/// Read it with [AppHaptics.of] before any `await`, then call the intent: the
/// value holds whether feedback fires, so a caller finishing later never
/// touches a context that has gone. Feedback fires only on iOS and Android
/// outside the web, and only while the diver's setting allows it.
@immutable
class AppHaptics {
  const AppHaptics._(this.enabled);

  /// Haptics for [context]: on when the nearest [HapticsScope] allows it and
  /// the platform has haptics. Without a scope it stays off: the app puts one
  /// above every route, dialog and overlay, so only a widget pumped on its own
  /// in a test has none, and that test should not get haptics, nor the
  /// pending timer of [success], unless it asks for them with a scope.
  ///
  /// Registers [context] as a dependent of the scope.
  static AppHaptics of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<HapticsScope>();
    return AppHaptics._((scope?.enabled ?? false) && platformSupported);
  }

  /// Whether this platform gives haptic feedback at all: the native iOS and
  /// Android apps. A phone browser would map it to `navigator.vibrate`, which
  /// the issue leaves out.
  static bool get platformSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  /// The pause between the two taps of [success].
  static const Duration successGap = Duration(milliseconds: 100);

  /// Whether the intents below give feedback.
  final bool enabled;

  /// A selection changed, a stepped value moved one step, a list reached its
  /// edge.
  void selection() => _fire(HapticFeedback.selectionClick);

  /// A dragged thumb passed one entry: a clear but short click, firm enough
  /// to be felt as a pulse when repeated.
  void pulse() => _fire(HapticFeedback.lightImpact);

  /// A dragged thumb crossed a marked boundary or reached an end: the
  /// firmest single feedback, so it stands out from [pulse]. Android ranks
  /// its feedback constants differently from iOS: its strongest is the long
  /// press one behind `HapticFeedback.vibrate`, while on iOS that is a
  /// long system buzz and `heavyImpact` is the firm one.
  void detent() => _fire(
    defaultTargetPlatform == TargetPlatform.android
        ? HapticFeedback.vibrate
        : HapticFeedback.heavyImpact,
  );

  /// An action was carried out: copied, lifted, refreshed, deleted.
  void confirm() => _fire(HapticFeedback.mediumImpact);

  /// A longer operation finished: two light taps.
  void success() {
    if (!enabled) return;
    unawaited(HapticFeedback.lightImpact());
    unawaited(Future<void>.delayed(successGap, HapticFeedback.lightImpact));
  }

  /// [onRefresh] for a `RefreshIndicator`, confirming the pull that starts it.
  Future<void> Function() refreshing(Future<void> Function() onRefresh) => () {
    confirm();
    return onRefresh();
  };

  /// [onChanged] for a `Slider` between [min] and [max], ticking with
  /// [selection]: on every step when [stepped] (the slider has divisions), at
  /// the ends only when it slides freely. A slider reports a change only when
  /// its value moves, so a thumb held at an end ticks once. Null stays null,
  /// so a disabled slider stays disabled.
  ValueChanged<double>? slider(
    ValueChanged<double>? onChanged, {
    double min = 0,
    double max = 1,
    bool stepped = false,
  }) {
    if (onChanged == null) return null;
    return (value) {
      if (stepped || value <= min || value >= max) selection();
      onChanged(value);
    };
  }

  /// [onChanged] for a `RangeSlider` showing [values] between [min] and
  /// [max], ticking as [slider] does for each thumb: on every step when
  /// [stepped], otherwise when a thumb arrives at its end of the track. The
  /// thumb held at an end while the other one moves stays quiet. Null stays
  /// null.
  ValueChanged<RangeValues>? rangeSlider(
    ValueChanged<RangeValues>? onChanged, {
    required RangeValues values,
    double min = 0,
    double max = 1,
    bool stepped = false,
  }) {
    if (onChanged == null) return null;
    return (next) {
      final arrived =
          (next.start <= min && values.start > min) ||
          (next.end >= max && values.end < max);
      if ((stepped && next != values) || arrived) selection();
      onChanged(next);
    };
  }

  /// `onReorderStart` of a reorderable list: the item lifts.
  void reorderLifted(int index) => confirm();

  /// `onReorderEnd` of a reorderable list: the item drops.
  void reorderDropped(int index) => selection();

  /// An operation failed, or a limit was newly crossed.
  void warning() => _fire(HapticFeedback.heavyImpact);

  void _fire(Future<void> Function() feedback) {
    if (enabled) unawaited(feedback());
  }
}

/// Carries the diver's haptic feedback setting to [AppHaptics.of].
class HapticsScope extends InheritedWidget {
  const HapticsScope({super.key, required this.enabled, required super.child});

  /// Whether the setting allows haptic feedback.
  final bool enabled;

  @override
  bool updateShouldNotify(HapticsScope oldWidget) =>
      enabled != oldWidget.enabled;
}
