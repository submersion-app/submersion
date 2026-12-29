import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // Primary brand colors - Ocean theme
  static const Color primary = Color(0xFF0077B6);

  // Secondary accent colors
  static const Color secondary = Color(0xFF00C896);

  // Semantic colors
  static const Color success = Color(0xFF22C55E);
  static const Color warning = Color(0xFFF59E0B);
  static const Color error = Color(0xFFEF4444);
  static const Color info = Color(0xFF3B82F6);

  /// The plate a certification agency logo sits on (issue #5349). White in
  /// every theme on purpose: the bundled logos are full-colour marks made
  /// for white, so a theme surface or the agency gradient would hide them.
  static const Color logoPlate = Color(0xFFFFFFFF);

  /// The plate flag and shape artwork sits on in Training's Reference tab.
  /// White in every theme on purpose: a white flag (Victor, half of Alpha)
  /// drawn on a dark card would lose its edge, and a flag's colours are
  /// fixed by its standard, not by the theme.
  static const Color artworkPlate = Color(0xFFFFFFFF);

  /// The plate for artwork seen at night, such as a dive boat's red, white,
  /// red lights. Dark in every theme, as the lights are against a night sky.
  static const Color nightArtworkPlate = Color(0xFF101418);

  /// The paper a dive center's stamp is drawn on (issue #6013). Light in
  /// every theme on purpose: a stamp is ink pressed onto a logbook page, and
  /// blue, red or purple ink on a dark card would lose its contrast.
  static const Color stampPaper = Color(0xFFFAF8F2);

  /// Stamp pad inks the diver can pick instead of the photographed one.
  /// Fixed, like the paper they are drawn on.
  static const Color stampInkBlack = Color(0xFF1C1C1E);
  static const Color stampInkBlue = Color(0xFF1F3A93);
  static const Color stampInkRed = Color(0xFFB3261E);
  static const Color stampInkPurple = Color(0xFF5B2A86);

  // Dive-specific colors
  static const Color nitrox = Color(0xFF22C55E);
  static const Color trimix = Color(0xFFA855F7);
  static const Color air = Color(0xFF6B7280);

  /// The favourite heart on dive cards and the scrubber's favourite ticks
  /// (Colors.red.shade400).
  static const Color favorite = Color(0xFFEF5350);

  // Chart colors
  static const Color chartDepth = Color(0xFF0077B6);

  /// The Insights weather conditions card: fog, haze, storm (#5578).
  static const Color chartWeatherConditions = Color(0xFF78909C);

  /// A measured line along a lake's bed, over the terrain and in its
  /// cross-section. Apart from the straight ways beside it, which take the
  /// scheme's accent, and always drawn with a dark edge.
  static const Color measuredBed = Color(0xFFFFB300);
  static const Color measuredBedEdge = Color(0xFF3E2723);

  // Debug log viewer category tags
  static const Color logCategoryApp = Color(0xFF607D8B);
  static const Color logCategoryBluetooth = Color(0xFF3F51B5);
  static const Color logCategorySerial = Color(0xFF009688);
  static const Color logCategoryLibdc = Color(0xFF673AB7);
  static const Color logCategoryDatabase = Color(0xFF4CAF50);
  static const Color logCategoryMedia = Color(0xFF00BCD4);
  static const Color logCategoryBackup = Color(0xFF795548);

  // Surface/background
}
