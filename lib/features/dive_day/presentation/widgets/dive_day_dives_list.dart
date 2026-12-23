import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_day/domain/dive_day_dives.dart';
import 'package:submersion/features/dive_day/presentation/debrief/debrief_answers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/gps_log/presentation/widgets/track_row_labels.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The least height of a row in the day's list: taller than a list tile,
/// since a tap on it opens the dive's debrief with wet hands (issue #6052).
const double _rowMinHeight = 72;

/// The dives of the day, oldest first: when each went in, how long it
/// lasted, whether its position was captured and how much of its debrief is
/// answered. A tap on a dive that has surfaced asks for its debrief; the
/// trailing button opens the dive.
class DiveDayDivesList extends ConsumerWidget {
  const DiveDayDivesList({
    super.key,
    required this.dives,
    required this.onDebrief,
    required this.onOpenDive,
    this.scrollable = true,
  });

  final List<Dive> dives;
  final void Function(Dive dive) onDebrief;
  final void Function(Dive dive) onOpenDive;

  /// False inside a page that scrolls as a whole: the list then lays out
  /// every row and leaves the scrolling to the page.
  final bool scrollable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    return ListView.separated(
      shrinkWrap: !scrollable,
      physics: scrollable ? null : const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
      itemCount: dives.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) => _DiveRow(
        number: index + 1,
        dive: dives[index],
        units: units,
        onDebrief: onDebrief,
        onOpenDive: onOpenDive,
      ),
    );
  }
}

class _DiveRow extends StatelessWidget {
  const _DiveRow({
    required this.number,
    required this.dive,
    required this.units,
    required this.onDebrief,
    required this.onOpenDive,
  });

  final int number;
  final Dive dive;
  final UnitFormatter units;
  final void Function(Dive dive) onDebrief;
  final void Function(Dive dive) onOpenDive;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Only a draft is ever still in the water. A dive logged by hand or
    // imported may carry no exit time, and is long out of it.
    final surfaced = !(dive.isDraft && dive.exitTime == null);
    final runtime = dive.effectiveRuntime;
    final detail = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final hasPosition = dive.entryLocation != null;
    return InkWell(
      onTap: surfaced ? () => onDebrief(dive) : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _rowMinHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Wrap(
                      spacing: Spacing.s12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          l10n.diveDay_diveNumber(number),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          units.formatTime(dive.effectiveEntryTime),
                          style: theme.textTheme.titleMedium,
                        ),
                        if (!surfaced)
                          Text(
                            l10n.diveDay_dive_inWater,
                            style: theme.textTheme.titleMedium,
                          )
                        else if (runtime != null)
                          Text(
                            formatCompactDuration(runtime),
                            style: theme.textTheme.titleMedium,
                          ),
                      ],
                    ),
                    const SizedBox(height: Spacing.s4),
                    Wrap(
                      spacing: Spacing.s16,
                      runSpacing: Spacing.s4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              hasPosition
                                  ? Icons.location_on
                                  : Icons.location_off,
                              size: _factIconSize,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: Spacing.s4),
                            Flexible(
                              child: Text(
                                hasPosition
                                    ? l10n.diveDay_dive_position
                                    : l10n.diveDay_dive_noPosition,
                                style: detail,
                              ),
                            ),
                          ],
                        ),
                        if (surfaced)
                          Text(
                            l10n.diveDay_dive_debriefProgress(
                              debriefAnsweredCount(dive),
                              DebriefQuestion.values.length,
                            ),
                            style: detail,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.diveDay_dive_open,
                icon: const Icon(Icons.chevron_right),
                onPressed: () => onOpenDive(dive),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small, to sit beside a line of detail text.
const double _factIconSize = 16;

/// The day in three numbers, with the way on to the dive computer download
/// when the device can do one.
class DiveDaySummaryCard extends StatelessWidget {
  const DiveDaySummaryCard({super.key, required this.summary, this.onDownload});

  final DiveDaySummary summary;

  /// Null where the device cannot download from a dive computer.
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final onDownload = this.onDownload;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Stat(value: summary.dives, label: l10n.diveDay_summary_dives),
                _Stat(
                  value: summary.withPosition,
                  label: l10n.diveDay_summary_withPosition,
                ),
                _Stat(
                  value: summary.awaitingDownload,
                  label: l10n.diveDay_summary_awaitingDownload,
                ),
              ],
            ),
            if (onDownload != null) ...[
              const SizedBox(height: Spacing.s8),
              OutlinedButton.icon(
                onPressed: onDownload,
                icon: const Icon(Icons.bluetooth),
                label: Text(l10n.diveDay_downloadFromComputer),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: [
          Text('$value', style: theme.textTheme.headlineSmall),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
