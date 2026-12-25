import 'package:flutter/painting.dart';

/// Colours for the readout bubble a chart shows under the pointer: the dive
/// profile, tissue, SAC, trend and tide charts.
///
/// Fixed and dark in both themes, not the theme's `inverseSurface`: that
/// role is designed to invert with the theme (it is meant for snackbars), so
/// in a dark theme it turned these bubbles near-white (issue #6068). A dark
/// bubble reads as a transient overlay on a light page and blends in on a
/// dark one, where [outline] is what marks its edge.
///
/// A row's bullet is painted in its line's own colour, so that the two match,
/// and not adjusted to this background: the darkest metric hues (max depth,
/// ceiling) read faintly on it, as their lines do on a dark card.
abstract final class ChartTooltipColors {
  /// The bubble's fill.
  static const Color background = Color(0xFF1C1C1E);

  /// The hairline round the bubble. Every dark preset's cards are within a
  /// shade of [background], so without it the bubble has no visible edge.
  static const Color outline = Color(0xFF2C2F33);

  /// Text inside the bubble.
  static const Color text = Color(0xFFF2F2F2);
}
