import 'package:submersion/core/constants/list_view_mode.dart';

/// The values every [EntityListItem] shares, so that one row in any list
/// lines up with a row in any other (issue #5542).
abstract final class EntityListItemStyle {
  /// The leading picture's box on a detailed row.
  static const double detailedLeadingSize = 40;

  /// The leading picture's box on a compact row.
  static const double compactLeadingSize = 32;

  /// The hairline under each row. Half a logical pixel, as the dense rows
  /// drew it, so a long list reads as one surface rather than a stack of
  /// bars.
  static const double dividerThickness = 0.5;

  /// A compact row has one line for its subtitle and stats, so it shows the
  /// first two stats and leaves the rest to the detailed row.
  static const int compactMaxStats = 2;

  /// The most of the first line the trailing block may take, so a long date
  /// or status still leaves the title the larger share.
  static const double trailingMaxWidthFraction = 0.45;

  /// The most of the first line the title's badges may take before the
  /// ones that do not fit fold into "+N".
  static const double titleBadgesMaxWidthFraction = 0.4;

  /// The icon before a stat's text.
  static const double statIconSize = 14;

  /// The icon size inside a leading picture, by mode.
  static const double detailedLeadingIconSize = 20;
  static const double compactLeadingIconSize = 16;

  /// How strongly a leading picture's default fill shows the feature accent.
  static const double leadingAccentAlpha = 0.15;

  /// Whether [mode] draws the two-line compact row. Only detailed draws the
  /// full row; a stored dense value, and table (which lists never reach
  /// here), read as compact.
  static bool isCompact(ListViewMode mode) => mode != ListViewMode.detailed;

  static double leadingSize(ListViewMode mode) =>
      isCompact(mode) ? compactLeadingSize : detailedLeadingSize;

  static double leadingIconSize(ListViewMode mode) =>
      isCompact(mode) ? compactLeadingIconSize : detailedLeadingIconSize;
}
