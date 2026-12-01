import 'package:flutter/material.dart';
import 'package:submersion/core/theme/feature_accent_colors.dart';

/// The areas a Home panel can take its accent from: each is a
/// [FeatureAccentColors] key, so a panel wears the colour of the area it
/// opens, as the nav rail and Settings do.
abstract final class HomeAccentKeys {
  static const String dives = 'dives';
  static const String insights = 'insights';
  static const String equipment = 'equipment';
  static const String trips = 'trips';
  static const String sites = 'sites';
  static const String buddies = 'buddies';
  static const String species = 'species';
  static const String media = 'media';
  static const String courses = 'courses';
  static const String planning = 'planning';
  static const String transfer = 'transfer';
  static const String dashboard = 'dashboard';

  static const List<String> all = [
    dives,
    insights,
    equipment,
    trips,
    sites,
    buddies,
    species,
    media,
    courses,
    planning,
    transfer,
    dashboard,
  ];
}

/// The accent for [key] in [theme]: the feature palette's colour, or the
/// theme's primary colour for a key the palette does not carry.
///
/// Several accents sit between 3:1 and 4.5:1 on a light panel, so they go
/// only on icons, large numbers and chart marks, never on small text.
Color homeAccent(ThemeData theme, String key) =>
    FeatureAccentColors.resolve(theme).of(key) ?? theme.colorScheme.primary;

/// The colour a Home panel shows: the theme's card colour, as [Card]
/// resolves it, composited over the page for a translucent one (Deep dark).
/// Panels are cards (issue #5258), so this is what sits behind their content.
Color homePanelFill(ThemeData theme) => Color.alphaBlend(
  theme.cardTheme.color ?? theme.colorScheme.surfaceContainerLow,
  theme.colorScheme.surface,
);
