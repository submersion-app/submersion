import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // Primary brand colors - Ocean theme
  static const Color primary = Color(0xFF0077B6);
  static const Color primaryLight = Color(0xFF00B4D8);
  static const Color primaryDark = Color(0xFF03045E);

  // Secondary accent colors
  static const Color secondary = Color(0xFF00C896);
  static const Color secondaryLight = Color(0xFF48CAE4);

  // Semantic colors
  static const Color success = Color(0xFF22C55E);
  static const Color warning = Color(0xFFF59E0B);
  static const Color error = Color(0xFFEF4444);
  static const Color info = Color(0xFF3B82F6);

  /// The plate a certification agency logo sits on (issue #5349). White in
  /// every theme on purpose: the bundled logos are full-colour marks made
  /// for white, so a theme surface or the agency gradient would hide them.
  static const Color logoPlate = Color(0xFFFFFFFF);

  // Dive-specific colors
  static const Color depthBlue = Color(0xFF0077B6);
  static const Color temperatureCold = Color(0xFF60A5FA);
  static const Color temperatureWarm = Color(0xFFFBBF24);
  static const Color nitrox = Color(0xFF22C55E);
  static const Color trimix = Color(0xFFA855F7);
  static const Color air = Color(0xFF6B7280);

  /// The favourite heart on dive cards and the scrubber's favourite ticks
  /// (Colors.red.shade400).
  static const Color favorite = Color(0xFFEF5350);

  /// The star beside a rating on list rows (Colors.amber.shade700), the hue
  /// the dive center rows already used.
  static const Color rating = Color(0xFFFFA000);

  /// The scrim over a row's map background, darkened towards the bottom so
  /// the row's light text reads over any tiles.
  static const Color mapScrim = Color(0xFF000000);

  /// The near-black navy a dive row's text colours are chosen against over
  /// its map, and the colour shown while the map tile loads.
  static const Color diveMapBase = Color(0xFF1A1A2E);

  /// The colour-by-attribute gradient's ends when the diver has not picked
  /// their own: light cyan for low values, deep navy for high.
  static const Color attributeGradientLow = Color(0xFF4DD0E1);
  static const Color attributeGradientHigh = Color(0xFF0D1B2A);

  // Chart colors
  static const Color chartDepth = Color(0xFF0077B6);
  static const Color chartTemperature = Color(0xFFF59E0B);
  static const Color chartPressure = Color(0xFF22C55E);
  static const Color chartHeartRate = Color(0xFFEF4444);

  // Debug log viewer category tags
  static const Color logCategoryApp = Color(0xFF607D8B);
  static const Color logCategoryBluetooth = Color(0xFF3F51B5);
  static const Color logCategorySerial = Color(0xFF009688);
  static const Color logCategoryLibdc = Color(0xFF673AB7);
  static const Color logCategoryDatabase = Color(0xFF4CAF50);
  static const Color logCategoryMedia = Color(0xFF00BCD4);
  static const Color logCategoryBackup = Color(0xFF795548);

  // Surface/background
  static const Color surfaceLight = Color(0xFFF8FAFC);
  static const Color surfaceDark = Color(0xFF1E293B);
}
