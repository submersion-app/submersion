import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/services/bailout_rmv_phases.dart';
import 'package:submersion/features/planner/domain/services/schedule_minutes.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_palette.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_rmv_bands.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The name of a bailout breathing-rate phase (issue #5646).
String rmvPhaseName(AppLocalizations l10n, BailoutRmvPhaseKind kind) =>
    switch (kind) {
      BailoutRmvPhaseKind.problemSolving =>
        l10n.plannerCanvas_rmvPhase_problemSolving,
      BailoutRmvPhaseKind.hypercapnia =>
        l10n.plannerCanvas_rmvPhase_hypercapnia,
      BailoutRmvPhaseKind.stressed => l10n.plannerCanvas_rmvPhase_stressed,
      BailoutRmvPhaseKind.deco => l10n.plannerCanvas_rmvPhase_deco,
    };

/// The runtime, depth and time left at the scrub cursor, and on the bailout
/// chart the breathing-rate phase there (issue #5646).
class PlanScrubReadout extends ConsumerWidget {
  const PlanScrubReadout({
    super.key,
    required this.runtimeSeconds,
    required this.depthMeters,
    required this.units,
    required this.palette,
    this.rmvBand,
  });

  /// The bailout phase at the cursor; null off the bailout ascent.
  final CanvasRmvBand? rmvBand;

  final double runtimeSeconds;
  final double depthMeters;
  final UnitFormatter units;
  final PlanChartPalette palette;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final minutes = (runtimeSeconds / 60).round();
    final outcome = ref.watch(planOutcomeProvider);
    var text = context.l10n.plannerCanvas_scrub_readout(
      minutes.toString(),
      units.formatDepth(depthMeters, decimals: 0),
    );
    // The plan's own remaining time, not a bailout TTS: the runtime its table
    // prints less the minute shown here, so the two add up to it (#5038).
    final remaining = math.max(
      0,
      planScheduleMinutes(outcome).runtime - minutes,
    );
    text +=
        ' · '
        '${context.l10n.plannerCanvas_scrub_tts('$remaining')}';
    final band = rmvBand;
    if (band != null) {
      final l10n = context.l10n;
      final phase = rmvPhaseName(l10n, band.kind);
      text +=
          ' · ${l10n.plannerCanvas_scrub_rmv(phase, units.formatRmv(band.amv))}';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.readoutBackground,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.readoutBorder),
      ),
      child: Text(
        text,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: palette.readoutText,
        ),
      ),
    );
  }
}
