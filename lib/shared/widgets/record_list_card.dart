import 'package:flutter/material.dart';

/// The fill a list card takes while its record is open in the detail pane,
/// was opened last, or is checked in a bulk selection.
Color recordCardSelectionFill(ColorScheme scheme) =>
    scheme.primaryContainer.withValues(alpha: 0.5);

/// Text and accent colours for the content of an [EntityListItem] card, picked by
/// how dark the card's fill is.
class RecordCardColors {
  const RecordCardColors._({
    required this.primaryText,
    required this.secondaryText,
    required this.accent,
  });

  /// Colours for content on [fill]. A null fill is the theme's own card
  /// colour, read as `surfaceContainerHighest`.
  factory RecordCardColors.forFill(ColorScheme scheme, Color? fill) {
    final background = fill ?? scheme.surfaceContainerHighest;
    final useLightText = background.computeLuminance() < 0.5;
    return RecordCardColors._(
      primaryText: useLightText ? Colors.white : Colors.black87,
      secondaryText: useLightText ? Colors.white70 : Colors.black54,
      accent: useLightText ? Colors.cyan.shade200 : Colors.teal.shade800,
    );
  }

  final Color primaryText;
  final Color secondaryText;
  final Color accent;
}
