import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Hands the time of the surrounding ocean background to drawings in its
/// child, so that they move, pause and stop together with it.
class OceanClock extends InheritedWidget {
  const OceanClock({super.key, required this.time, required super.child});

  /// How long the background has been moving, in cycles of ten seconds, or
  /// null while it holds still: the app is in the background, reduce motion is
  /// on, or the device cannot keep up.
  final ValueListenable<double?> time;

  static ValueListenable<double?>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OceanClock>()?.time;

  @override
  bool updateShouldNotify(OceanClock oldWidget) => time != oldWidget.time;
}
