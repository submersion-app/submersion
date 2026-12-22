import 'package:flutter/material.dart';

import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/legible_hue.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_metric_colors.dart';
import 'package:submersion/features/planner/domain/services/bailout_rmv_phases.dart';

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

  /// The bailout's breathing-rate phases (issue #5646): the problem-solving
  /// hold, hypercapnia, stressed and deco. Each colours its stretch of the
  /// bailout profile line and its legend dot (issue #5965).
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
    Color tint(Color base, Color over, double amount) =>
        Color.alphaBlend(over.withValues(alpha: amount), base);
    final backdrop = dark
        ? tint(scheme.surfaceContainerLowest, scheme.primary, 0.04)
        : tint(scheme.surfaceContainerLow, scheme.primary, 0.03);
    final profileFillBottom = scheme.primary.withValues(
      alpha: dark ? 0.30 : 0.18,
    );
    // Where the profile gradient is densest: the foot of the plot, which a
    // phase starting at depth runs over.
    final deepFill = Color.alphaBlend(profileFillBottom, backdrop);
    // A phase is a 2.6 px line, so it needs the 3:1 of a graphic against
    // both the bare backdrop and the profile fill it borders; amber and green
    // fall short of that on a light theme. The fill is a primary tint of the
    // backdrop, so both pull a phase the same way (darker on a light theme,
    // lighter on a dark one) and the second walk keeps what the first won.
    Color phase(Color hue) => legibleHueOn(
      legibleHueOn(hue, backdrop, minContrast: _phaseContrast),
      deepFill,
      minContrast: _phaseContrast,
    );
    return PlanChartPalette(
      backdrop: backdrop,
      gridLine: scheme.outline.withValues(alpha: dark ? 0.14 : 0.18),
      axisLabel: scheme.onSurfaceVariant.withValues(alpha: 0.8),
      // Lerp toward onSurface brightens in dark themes and is a no-op in
      // light themes - stays in the primary family either way.
      profileLine: dark
          ? Color.lerp(scheme.primary, scheme.onSurface, 0.25)!
          : scheme.primary,
      profileFillTop: scheme.primary.withValues(alpha: 0.02),
      profileFillBottom: profileFillBottom,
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
      // Fixed data hues, not scheme roles: a preset may give two roles the
      // same colour, and the four phases must read apart in every theme.
      rmvProblemSolving: phase(AppColors.trimix),
      rmvHypercapnia: phase(AppColors.error),
      rmvStressed: phase(AppColors.warning),
      rmvDeco: phase(AppColors.success),
    );
  }

  /// The contrast a phase line keeps against the backdrop and the deepest
  /// profile fill: the graphics minimum in docs/developer/ui-conventions.md.
  static const double _phaseContrast = 3;

  /// The colour of [kind]'s stretch of the bailout profile and legend.
  Color rmvColor(BailoutRmvPhaseKind kind) => switch (kind) {
    BailoutRmvPhaseKind.problemSolving => rmvProblemSolving,
    BailoutRmvPhaseKind.hypercapnia => rmvHypercapnia,
    BailoutRmvPhaseKind.stressed => rmvStressed,
    BailoutRmvPhaseKind.deco => rmvDeco,
  };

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
