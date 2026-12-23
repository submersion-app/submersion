import 'package:flutter/painting.dart';

/// Colours for the readout bubble a chart shows under the pointer: the dive
/// profile, tissue, SAC, trend and tide charts.
///
/// Fixed and dark in both themes, not the theme's `inverseSurface`: that
/// role is designed to invert with the theme (it is meant for snackbars), so
/// in a dark theme it turned these bubbles near-white (issue #6068). A dark
/// bubble reads as a transient overlay on a light page and blends in on a
/// dark one. The series bullets drawn inside it are chosen to show on this
/// background.
abstract final class ChartTooltipColors {
  /// The bubble's fill.
  static const Color background = Color(0xFF1C1C1E);

  /// Text inside the bubble.
  static const Color text = Color(0xFFF2F2F2);
}
