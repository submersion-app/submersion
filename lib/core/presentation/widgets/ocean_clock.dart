import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Hands the time of the surrounding ocean background to drawings in its
/// child, so that they move, pause and stop together with it.
class OceanClock extends InheritedWidget {
  const OceanClock({super.key, required this.time, required super.child});

  /// The animation position in cycles of ten seconds, or null when nothing
  /// may move: reduce motion is on, or the device cannot keep up.
  final ValueListenable<double?> time;

  static ValueListenable<double?>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OceanClock>()?.time;

  @override
  bool updateShouldNotify(OceanClock oldWidget) => time != oldWidget.time;
}
