import 'package:flutter/material.dart';

import 'package:submersion/core/deco/entities/esot_run.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';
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

  const EsotSection({
    super.key,
    required this.status,
    this.showThisDive = true,
    this.selectedEsot,
    this.ownEsot,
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
    // Rounded up against its cap, so a dose a fraction over never reads as
    // exactly at it.
    final own = cursor ?? ownEsot;
    final dose = (own == null ? status.end.dose : status.start.dose + own)
        .ceilToDouble();
    final shownOwn = own ?? status.esot;
    final cap = run.dayCap;
    final dosePercent = cap > 0 ? dose / cap * 100 : 100.0;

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.o2Toxicity_esotTitle, style: textTheme.bodyMedium),
        const SizedBox(height: Spacing.s8),
        if (showThisDive) ...[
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
        OtuLimitProgressRow(
          label: l10n.o2Toxicity_esotDose,
          value: dose,
          limit: cap,
          unit: 'ESOT',
          semanticsLabel: l10n.o2Toxicity_esotSemantics(
            l10n.o2Toxicity_esotDose,
            dose.toStringAsFixed(0),
            cap.toStringAsFixed(0),
            dosePercent.toStringAsFixed(0),
          ),
        ),
        const SizedBox(height: Spacing.s6),
        OtuLimitProgressRow(
          label: daysLabel,
          value: run.days.toDouble(),
          limit: run.allowedDays.toDouble(),
          advisory: advisory,
          limitIsAllowed: true,
          showValues: false,
          semanticsLabel: l10n.o2Toxicity_esotDaysSemantics(
            daysLabel,
            daysPercent.toStringAsFixed(0),
          ),
        ),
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
