import 'package:flutter/material.dart';

import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_metric_colors.dart';

/// Theme-derived colors for the plan profile chart. Every color comes from
/// the active [ColorScheme] so all theme presets, light and dark, render
/// coherently (no hard-coded values), except [decoZoneLine], which is the
/// diver's own colour for that line.
class PlanChartPalette {
  final Color backdrop;
  final Color gridLine;
  final Color axisLabel;
  final Color profileLine;
  final Color profileFillTop;
  final Color profileFillBottom;
  final Color ceilingLine;
  final Color ceilingFill;

  /// The diver's own colour for the deco zone line.
  final Color decoZoneLine;
  final Color meanDepthLine;
  final Color gasFlag;
  final Color gasFlagBackground;
  final Color stopTagBackground;
  final Color stopTagBorder;
  final Color stopTagText;

  /// A previewed stop's change against the base plan, and a new stop.
  final Color stopTagChangeBackground;
  final Color stopTagChangeBorder;
  final Color stopTagChangeText;
  final Color ghostLine;

  /// Dashed logged profile of the dive a What-if plan came from.
  final Color sourceDiveLine;
  final Color scrubCursor;
  final Color readoutBackground;
  final Color readoutBorder;
  final Color readoutText;

  /// The bailout's breathing-rate phases along the time axis (issue #5646):
  /// the problem-solving hold, hypercapnia, stressed and deco.
  final Color rmvProblemSolving;
  final Color rmvHypercapnia;
  final Color rmvStressed;
  final Color rmvDeco;

  const PlanChartPalette({
    required this.backdrop,
    required this.gridLine,
    required this.axisLabel,
    required this.profileLine,
    required this.profileFillTop,
    required this.profileFillBottom,
    required this.ceilingLine,
    required this.ceilingFill,
    required this.decoZoneLine,
    required this.meanDepthLine,
    required this.gasFlag,
    required this.gasFlagBackground,
    required this.stopTagBackground,
    required this.stopTagBorder,
    required this.stopTagText,
    required this.stopTagChangeBackground,
    required this.stopTagChangeBorder,
    required this.stopTagChangeText,
    required this.ghostLine,
    required this.sourceDiveLine,
    required this.scrubCursor,
    required this.readoutBackground,
    required this.readoutBorder,
    required this.readoutText,
    required this.rmvProblemSolving,
    required this.rmvHypercapnia,
    required this.rmvStressed,
    required this.rmvDeco,
  });

  factory PlanChartPalette.of(
    ThemeData theme, {
    Color decoZone = ProfileMetricColors.decoZone,
  }) {
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final status =
        theme.extension<StatusColors>() ??
        (dark ? StatusColors.dark : StatusColors.light);
    Color tint(Color base, Color over, double amount) =>
        Color.alphaBlend(over.withValues(alpha: amount), base);
    return PlanChartPalette(
      backdrop: dark
          ? tint(scheme.surfaceContainerLowest, scheme.primary, 0.04)
          : tint(scheme.surfaceContainerLow, scheme.primary, 0.03),
      gridLine: scheme.outline.withValues(alpha: dark ? 0.14 : 0.18),
      axisLabel: scheme.onSurfaceVariant.withValues(alpha: 0.8),
      // Lerp toward onSurface brightens in dark themes and is a no-op in
      // light themes - stays in the primary family either way.
      profileLine: dark
          ? Color.lerp(scheme.primary, scheme.onSurface, 0.25)!
          : scheme.primary,
      profileFillTop: scheme.primary.withValues(alpha: 0.02),
      profileFillBottom: scheme.primary.withValues(alpha: dark ? 0.30 : 0.18),
      ceilingLine: scheme.error.withValues(alpha: 0.75),
      ceilingFill: scheme.error.withValues(alpha: 0.07),
      decoZoneLine: decoZone,
      meanDepthLine: scheme.outline.withValues(alpha: 0.5),
      gasFlag: scheme.tertiary,
      gasFlagBackground: tint(scheme.surface, scheme.tertiary, 0.18),
      stopTagBackground: tint(scheme.surface, scheme.primary, 0.10),
      stopTagBorder: scheme.primary.withValues(alpha: 0.45),
      stopTagText: Color.lerp(scheme.primary, scheme.onSurface, 0.45)!,
      stopTagChangeBackground: tint(scheme.surface, scheme.error, 0.14),
      stopTagChangeBorder: scheme.error.withValues(alpha: 0.6),
      stopTagChangeText: Color.lerp(scheme.error, scheme.onSurface, 0.15)!,
      ghostLine: scheme.outline.withValues(alpha: 0.6),
      sourceDiveLine: scheme.tertiary.withValues(alpha: 0.85),
      scrubCursor: scheme.onSurfaceVariant,
      readoutBackground: scheme.surfaceContainerHighest.withValues(alpha: 0.95),
      readoutBorder: scheme.outline.withValues(alpha: 0.3),
      readoutText: scheme.onSurface,
      rmvProblemSolving: scheme.tertiary,
      // The elevated rates in the theme's alert and warning hues, so they
      // stand apart from the calm deco phase in every preset.
      rmvHypercapnia: status.alert.accent,
      rmvStressed: status.warn.accent,
      rmvDeco: scheme.primary,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlanChartPalette &&
      other.backdrop == backdrop &&
      other.gridLine == gridLine &&
      other.axisLabel == axisLabel &&
      other.profileLine == profileLine &&
      other.profileFillTop == profileFillTop &&
      other.profileFillBottom == profileFillBottom &&
      other.ceilingLine == ceilingLine &&
      other.ceilingFill == ceilingFill &&
      other.decoZoneLine == decoZoneLine &&
      other.meanDepthLine == meanDepthLine &&
      other.gasFlag == gasFlag &&
      other.gasFlagBackground == gasFlagBackground &&
      other.stopTagBackground == stopTagBackground &&
      other.stopTagBorder == stopTagBorder &&
      other.stopTagText == stopTagText &&
      other.stopTagChangeBackground == stopTagChangeBackground &&
      other.stopTagChangeBorder == stopTagChangeBorder &&
      other.stopTagChangeText == stopTagChangeText &&
      other.ghostLine == ghostLine &&
      other.sourceDiveLine == sourceDiveLine &&
      other.scrubCursor == scrubCursor &&
      other.readoutBackground == readoutBackground &&
      other.readoutBorder == readoutBorder &&
      other.readoutText == readoutText &&
      other.rmvProblemSolving == rmvProblemSolving &&
      other.rmvHypercapnia == rmvHypercapnia &&
      other.rmvStressed == rmvStressed &&
      other.rmvDeco == rmvDeco;

  @override
  int get hashCode => Object.hashAll([
    backdrop,
    gridLine,
    axisLabel,
    profileLine,
    profileFillTop,
    profileFillBottom,
    ceilingLine,
    ceilingFill,
    decoZoneLine,
    meanDepthLine,
    gasFlag,
    gasFlagBackground,
    stopTagBackground,
    stopTagBorder,
    stopTagText,
    stopTagChangeBackground,
    stopTagChangeBorder,
    stopTagChangeText,
    ghostLine,
    sourceDiveLine,
    scrubCursor,
    readoutBackground,
    readoutBorder,
    readoutText,
    rmvProblemSolving,
    rmvHypercapnia,
    rmvStressed,
    rmvDeco,
  ]);
}
