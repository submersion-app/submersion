import 'package:flutter/widgets.dart';

/// Marks a subtree that is being captured for an export, such as the dive
/// page saved or shared as an image.
///
/// Content that never leaves the device (near-miss reports) draws nothing
/// inside it while [hidden] is true, so the picture cannot carry it.
class PrivateContentScope extends InheritedWidget {
  const PrivateContentScope({
    super.key,
    required this.hidden,
    required super.child,
  });

  /// Whether private content inside the scope draws nothing.
  final bool hidden;

  /// Whether private content at [context] must draw nothing: true while an
  /// enclosing scope hides it, false with no scope above.
  static bool hides(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<PrivateContentScope>()
          ?.hidden ??
      false;

  @override
  bool updateShouldNotify(PrivateContentScope oldWidget) =>
      hidden != oldWidget.hidden;
}
