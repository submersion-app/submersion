import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Below this width, at normal text size, the toggle takes its own line: the
/// bar, the count and a translated chip no longer share one.
const double _oneLineMinWidth = 320;

/// How far a run has got, and the Hide done toggle while it is still open.
class SessionProgressRow extends StatelessWidget {
  const SessionProgressRow({
    super.key,
    required this.resolved,
    required this.total,
    required this.hideDone,
    required this.onHideDoneChanged,
  });

  final int resolved;
  final int total;
  final bool hideDone;

  /// Null on a locked run, which always shows every step.
  final ValueChanged<bool>? onHideDoneChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final progress = Row(
      children: [
        Expanded(
          child: LinearProgressIndicator(
            value: total == 0 ? 0 : resolved / total,
            minHeight: 8,
            borderRadius: BorderRadius.circular(Radii.r4),
          ),
        ),
        const SizedBox(width: Spacing.s12),
        Text(
          l10n.preDive_runner_progress(resolved, total),
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ],
    );
    final onChanged = onHideDoneChanged;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s16,
        vertical: Spacing.s8,
      ),
      child: onChanged == null
          ? progress
          : LayoutBuilder(
              builder: (context, constraints) {
                final toggle = FilterChip(
                  label: Text(l10n.preDive_runner_hideDone),
                  selected: hideDone,
                  onSelected: onChanged,
                );
                final oneLine =
                    constraints.maxWidth >=
                    MediaQuery.textScalerOf(context).scale(_oneLineMinWidth);
                return oneLine
                    ? Row(
                        children: [
                          Expanded(child: progress),
                          const SizedBox(width: Spacing.s12),
                          toggle,
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [progress, toggle],
                      );
              },
            ),
    );
  }
}
