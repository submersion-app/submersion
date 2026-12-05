import 'package:flutter/material.dart';

import 'package:submersion/core/deco/entities/esot_run.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';
import 'package:submersion/features/dive_log/presentation/widgets/o2_stacked_limit_bar.dart';
import 'package:submersion/features/dive_log/presentation/widgets/otu_limit_progress_row.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// ESOT (DMAC 35) beside OTU: the dive's own ESOT, the dose since the last
/// 12 h rest against the day's cap, and the run's diving days against what
/// its highest day allows (#5254).
class EsotSection extends StatelessWidget {
  final EsotStatus status;

  /// Whether to show the dive's own ESOT row (not on the live readout).
  final bool showThisDive;

  /// The dive's own ESOT at the profile cursor, while scrubbing: the dive
  /// row reads it, and the dose row reads the carried dose plus it.
  final double? selectedEsot;

  /// The dive's own ESOT as the shown computer read it, when that may differ
  /// from the analysis [status] was built from (a consolidated dive viewed
  /// with another source). The dose row is then the carried start plus it.
  final double? ownEsot;

  /// Whether to draw the rows as the profile panel's OTU bars are drawn:
  /// what came before the dive in grey, what the dive added up to the
  /// cursor growing over it, and footers naming both. The dive's own row is
  /// then left out, since the footers give it.
  final bool stacked;

  /// How far through the dive the profile cursor is, 0 to 1. In [stacked]
  /// rows the diving days the dive is on fill by it.
  final double? selectedProgress;

  const EsotSection({
    super.key,
    required this.status,
    this.showThisDive = true,
    this.selectedEsot,
    this.ownEsot,
    this.stacked = false,
    this.selectedProgress,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final run = status.run;
    final noteStyle = textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );

    final cursor = selectedEsot;
    // Stacked rows read the dive's end and draw the cursor over it, as the
    // OTU bars do; plain rows read the cursor's dose in place of the end.
    final own = stacked ? ownEsot : cursor ?? ownEsot;
    // Rounded up against its cap, so a dose a fraction over never reads as
    // exactly at it.
    final dose = (own == null ? status.end.dose : status.start.dose + own)
        .ceilToDouble();
    final shownOwn = own ?? status.esot;
    final cap = run.dayCap;
    final dosePercent = cap > 0 ? dose / cap * 100 : 100.0;
    final doseSemantics = l10n.o2Toxicity_esotSemantics(
      l10n.o2Toxicity_esotDose,
      dose.toStringAsFixed(0),
      cap.toStringAsFixed(0),
      dosePercent.toStringAsFixed(0),
    );

    // Past Table 2 is advice, not a limit, unless the run is also over the
    // days its highest dose allows.
    final limitedByDose =
        run.allowedDays < EsotRun.tableDays && run.overAllowed;
    final advisory = run.beyondTable && !limitedByDose;
    final daysLabel = run.beyondTable
        ? l10n.o2Toxicity_esotDaysBeyond
        : l10n.o2Toxicity_esotDays(run.days, run.allowedDays);
    final daysPercent = run.allowedDays > 0
        ? run.days / run.allowedDays * 100
        : 100.0;
    final daysSemantics = l10n.o2Toxicity_esotDaysSemantics(
      daysLabel,
      daysPercent.toStringAsFixed(0),
    );
    final daysColor = OtuLimitProgressRow.colorFor(
      context,
      value: run.days.toDouble(),
      limit: run.allowedDays.toDouble(),
      advisory: advisory,
      limitIsAllowed: true,
    );

    final List<Widget> rows;
    if (stacked) {
      final start = status.start.dose;
      final atCursor = cursor == null ? '' : '${cursor.toStringAsFixed(0)} / ';
      // The days the dive is on fill as the cursor moves; the days before
      // them are the prior part.
      final added = status.diveDays.clamp(0, run.days);
      final priorDays = run.days - added;
      final progress = selectedProgress?.clamp(0.0, 1.0);
      // A run past its allowance is drawn against its own days, so the days
      // it is over by still show past the grey.
      final dayScale = run.days > run.allowedDays ? run.days : run.allowedDays;
      rows = [
        O2StackedLimitSection(
          label: l10n.o2Toxicity_esotDose,
          headerValue:
              '$atCursor${dose.toStringAsFixed(0)} / '
              '${cap.toStringAsFixed(0)} ESOT',
          color: OtuLimitProgressRow.colorFor(context, value: dose, limit: cap),
          semanticsLabel: doseSemantics,
          totalFraction: cap > 0 ? dose / cap : 1.0,
          priorFraction: cap > 0 ? start / cap : 1.0,
          cursorFraction: cursor != null && cap > 0 ? cursor / cap : null,
          priorLabel: l10n.o2Toxicity_esotStart(start.toStringAsFixed(0)),
          addedLabel: l10n.o2Toxicity_addedThisDive(
            shownOwn.toStringAsFixed(0),
          ),
        ),
        const SizedBox(height: Spacing.s8),
        O2StackedLimitSection(
          label: daysLabel,
          headerValue: '${daysPercent.toStringAsFixed(0)}%',
          color: daysColor,
          semanticsLabel: daysSemantics,
          totalFraction: dayScale > 0 ? run.days / dayScale : 1.0,
          priorFraction: dayScale > 0 ? priorDays / dayScale : 1.0,
          cursorFraction: progress != null && added > 0 && dayScale > 0
              ? added * progress / dayScale
              : null,
          priorLabel: l10n.o2Toxicity_esotPriorDays(priorDays),
          addedLabel: l10n.o2Toxicity_esotAddedDays(added),
        ),
      ];
    } else {
      rows = [
        OtuLimitProgressRow(
          label: l10n.o2Toxicity_esotDose,
          value: dose,
          limit: cap,
          unit: 'ESOT',
          semanticsLabel: doseSemantics,
        ),
        const SizedBox(height: Spacing.s6),
        OtuLimitProgressRow(
          label: daysLabel,
          value: run.days.toDouble(),
          limit: run.allowedDays.toDouble(),
          advisory: advisory,
          limitIsAllowed: true,
          showValues: false,
          semanticsLabel: daysSemantics,
        ),
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.o2Toxicity_esotTitle, style: textTheme.bodyMedium),
        const SizedBox(height: Spacing.s8),
        if (showThisDive && !stacked) ...[
          Semantics(
            label: l10n.o2Toxicity_esotValueSemantics(
              l10n.o2Toxicity_thisDive,
              shownOwn.toStringAsFixed(0),
            ),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.o2Toxicity_thisDive,
                      overflow: TextOverflow.ellipsis,
                      style: noteStyle,
                    ),
                  ),
                  const SizedBox(width: Spacing.s8),
                  Text(
                    '${shownOwn.toStringAsFixed(0)} ESOT',
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Spacing.s6),
        ],
        ...rows,
        if (status.end.isMinimum) ...[
          const SizedBox(height: Spacing.s4),
          Text(l10n.o2Toxicity_esotMinimum, style: noteStyle),
        ],
        if (status.end.includesRebreather || run.includesRebreather) ...[
          const SizedBox(height: Spacing.s4),
          Text(l10n.o2Toxicity_esotRebreatherNote, style: noteStyle),
        ],
      ],
    );
  }
}
