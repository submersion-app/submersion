import 'package:flutter/material.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';

/// Color scheme for different gas types on dive profile charts.
///
/// Colors are chosen to be easily distinguishable from the blue depth
/// line ([AppColors.chartDepth]) and match common diving conventions:
/// - Air: Orange (contrasts with depth line, standard pressure color)
/// - Nitrox: Green (enriched air = "greener" for your body)
/// - Oxygen: Blue (pure O2 deco gas)
/// - Trimix: Purple (technical diving = more exotic)
class GasColors {
  GasColors._(); // Prevent instantiation

  /// Color for Air (21% O2, no He) - orange to contrast with blue depth line
  static const Color air = Color(0xFFEF6C00); // Dark orange (orange.shade800)

  /// Color for Nitrox (>21% O2, no He)
  static const Color nitrox = Color(0xFF4CAF50); // Green

  /// The gas switch colour: the ring of every switch marker on the profile
  /// and the legend's gas switch entry. The marker's centre keeps its gas
  /// colour (issue #5500).
  static const Color switchMarker = nitrox;

  /// Color for pure Oxygen (>=99% O2, no He) - deco gas
  static const Color oxygen = Color(0xFF1976D2); // Blue (blue.shade700)

  /// Color for Trimix (contains He)
  static const Color trimix = Color(0xFF9C27B0); // Purple

  /// Get color for a gas type enum
  static Color forGasType(GasType type) {
    switch (type) {
      case GasType.air:
        return air;
      case GasType.nitrox:
        return nitrox;
      case GasType.oxygen:
        return oxygen;
      case GasType.trimix:
        return trimix;
    }
  }

  /// Get color for a GasMix object
  static Color forGasMix(GasMix gasMix) {
    if (gasMix.isTrimix) return trimix;
    if (gasMix.isOxygen) return oxygen;
    if (gasMix.isNitrox) return nitrox;
    return air;
  }

  /// Get color for O2 and He percentages (0-100 scale)
  static Color forMixPercent(double o2Percent, double hePercent) =>
      forGasMix(GasMix(o2: o2Percent, he: hePercent));

  /// Get color for O2 and He fractions (0-1 scale)
  static Color forMixFraction(double o2Fraction, double heFraction) {
    if (heFraction > 0) return trimix;
    if (o2Fraction >= 0.99) return oxygen;
    if (o2Fraction > 0.22) return nitrox;
    return air;
  }

  /// Get a lighter fill color for use in chart area fills
  static Color fillColor(Color gasColor, {double opacity = 0.2}) {
    return gasColor.withValues(alpha: opacity);
  }

  /// Get gradient colors for a gas type (for chart fills)
  static List<Color> gradientColors(Color gasColor) {
    return [gasColor.withValues(alpha: 0.05), gasColor.withValues(alpha: 0.3)];
  }
}
