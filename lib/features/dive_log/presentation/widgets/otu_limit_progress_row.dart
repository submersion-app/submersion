import 'package:flutter/material.dart';

import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// "Days in a row: 3", or "15+" for a run that began before the 15 days
/// REPEX tabulates.
String otuRunLabel(AppLocalizations l10n, OtuRun run) =>
    l10n.o2Toxicity_otuRun(run.startedEarlier ? '${run.days}+' : '${run.days}');

/// One oxygen total against its limit: "label  value / limit OTU (pct%)"
/// over a progress bar coloured by how close the total is to the limit.
///
/// Shared by [O2ToxicityCard]'s OTU and ESOT rows and the CNS/OTU readout's
/// totals card, so the limit colours stay in one place.
class OtuLimitProgressRow extends StatelessWidget {
  final String label;
  final double value;
  final double limit;

  /// The unit after the readout, such as OTU or ESOT.
  final String unit;

  /// Reads as an advisory rather than a limit: a full amber bar, never the
  /// error colour.
  final bool advisory;

  /// Whether the readout gives "value / limit unit (pct%)" or the percent
  /// alone, for a row whose label already says the values.
  final bool showValues;

  /// What a screen reader announces, in place of the OTU sentence.
  final String? semanticsLabel;

  /// Whether reaching [limit] exactly is still within it, as for days a run
  /// allows: only going past it takes the error colour.
  final bool limitIsAllowed;

  const OtuLimitProgressRow({
    super.key,
    required this.label,
    required this.value,
    required this.limit,
    this.unit = 'OTU',
    this.advisory = false,
    this.showValues = true,
    this.semanticsLabel,
    this.limitIsAllowed = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // Nothing left for the day (a 0 limit) reads as full.
    final percent = limit > 0 ? (value / limit) * 100 : 100.0;
    final color = colorFor(
      context,
      value: value,
      limit: limit,
      advisory: advisory,
      limitIsAllowed: limitIsAllowed,
    );
    final percentText = '${percent.toStringAsFixed(0)}%';

    return Semantics(
      label:
          semanticsLabel ??
          context.l10n.o2Toxicity_otuSemantics(
            label,
            value.toStringAsFixed(0),
            limit.toStringAsFixed(0),
            percent.toStringAsFixed(0),
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Not flexible: a short numeric readout laid out at its own
              // width, so the label takes all the rest and the value stays
              // at the right edge (an Expanded/Flexible pair splits 50/50).
              Text(
                showValues
                    ? '${value.toStringAsFixed(0)} / '
                          '${limit.toStringAsFixed(0)} $unit ($percentText)'
                    : percentText,
                style: textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: advisory ? 1.0 : (percent / 100).clamp(0.0, 1.0),
              minHeight: 10,
              backgroundColor: colorScheme.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }

  /// The colour of [value] against [limit]: green, amber, orange, then the
  /// error colour at the limit. An [advisory] row is the theme's warning
  /// colour, and with [limitIsAllowed] reaching the limit exactly reads
  /// orange, not red.
  static Color colorFor(
    BuildContext context, {
    required double value,
    required double limit,
    bool advisory = false,
    bool limitIsAllowed = false,
  }) {
    if (advisory) return StatusColors.of(context).warn.accent;
    final colorScheme = Theme.of(context).colorScheme;
    final percent = limit > 0 ? (value / limit) * 100 : 100.0;
    if (limitIsAllowed && limit > 0 && value <= limit && percent >= 100) {
      return _limitColor(80, colorScheme);
    }
    return _limitColor(percent, colorScheme);
  }

  static Color _limitColor(double percent, ColorScheme colorScheme) {
    if (percent >= 100) return colorScheme.error;
    if (percent >= 80) return Colors.orange;
    if (percent >= 50) return Colors.amber;
    return Colors.green;
  }
}
