import 'package:flutter/material.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/plan_issue_grouping.dart';
import 'package:submersion/features/planner/presentation/info/plan_results_info.dart';
import 'package:submersion/features/planner/presentation/providers/plan_headline_figures.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_warnings_section.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// Headline results whose height follows content rather than a card aspect ratio.
class PlanResultsSummary extends StatelessWidget {
  const PlanResultsSummary({super.key, required this.outcome, this.figures});

  final PlanOutcome outcome;

  /// Optional chart headline figures, which may be from the selected bailout
  /// rather than the authored plan shown by [outcome].
  final PlanHeadlineFigures? figures;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final inDeco = figures?.owesDecompression ?? outcome.owesDecompression;
    String minutes(int seconds) => "${(seconds / 60).round()}'";
    final cnsEnd = figures?.cnsEnd ?? outcome.cnsEnd;
    String wholeMinutes(
      int seconds,
      int? figureMinutes, {
      bool clampNegative = false,
    }) {
      if (figureMinutes == null) return minutes(seconds);
      final displayedMinutes = clampNegative && figureMinutes < 0
          ? 0
          : figureMinutes;
      return "$displayedMinutes'";
    }

    final metrics = [
      _Metric(
        label: context.l10n.divePlanner_label_runtime,
        value: wholeMinutes(
          figures?.runtimeSeconds ?? outcome.runtimeSeconds,
          figures?.runtimeMinutes,
        ),
        stale: figures?.stale ?? false,
      ),
      _Metric(
        label: inDeco
            ? context.l10n.divePlanner_label_tts
            : context.l10n.divePlanner_label_ndl,
        value: wholeMinutes(
          inDeco
              ? (figures?.ttsSeconds ?? outcome.ttsAtBottom)
              : (figures?.ndlSeconds ?? outcome.ndlAtBottom),
          inDeco ? figures?.ttsMinutes : figures?.ndlMinutes,
          clampNegative: !inDeco,
        ),
        stale: figures?.stale ?? false,
      ),
      // CNS is an untranslatable acronym (same precedent as CCR).
      _Metric(
        label: 'CNS',
        value: '${cnsEnd.round()}%',
        stale: figures?.stale ?? false,
      ),
      _Metric(
        label: context.l10n.divePlanner_label_warnings,
        value: '${groupPlanIssues(outcome.issues).length}',
        warning: outcome.issues.isNotEmpty,
        onTap: () => _showWarnings(context, infoUnits(context)),
      ),
    ];

    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Keep larger text readable rather than shrinking it to fit four
          // columns. The help button retains its own 48 px touch target.
          final columns =
              constraints.maxWidth - 48 >=
                  MediaQuery.textScalerOf(context).scale(240)
              ? 4
              : 2;
          return Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (
                      var start = 0;
                      start < metrics.length;
                      start += columns
                    )
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final metric
                                in metrics.skip(start).take(columns))
                              Expanded(child: metric),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              InfoButton(
                title: context.l10n.divePlanner_tab_results,
                content: (context) => planResultsTilesInfo(
                  context.l10n,
                  infoUnits(context),
                  inDeco: inDeco,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showWarnings(BuildContext context, UnitFormatter units) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: SafeArea(
          top: false,
          child: PlanWarningsSection(issues: outcome.issues, units: units),
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.warning = false,
    this.onTap,
    this.stale = false,
  });

  final String label;
  final String value;
  final bool warning;
  final VoidCallback? onTap;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = warning ? scheme.error : scheme.onSurface;
    final metric = Semantics(
      label: '$label: $value',
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: Ink(
        decoration: BoxDecoration(
          color: warning
              ? Color.alphaBlend(
                  scheme.error.withValues(alpha: 0.12),
                  scheme.surface,
                )
              : null,
          border: BorderDirectional(
            end: BorderSide(color: scheme.outlineVariant),
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10,
                    color: warning ? color : scheme.onSurfaceVariant,
                    letterSpacing: 0,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    if (warning) ...[
                      Icon(Icons.warning_amber_rounded, size: 14, color: color),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: Text(
                        value,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                    ),
                    if (onTap != null)
                      Icon(Icons.chevron_right, size: 14, color: color),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return stale ? Opacity(opacity: 0.5, child: metric) : metric;
  }
}
