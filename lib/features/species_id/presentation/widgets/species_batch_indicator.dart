import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/species_id/domain/entities/dive_species_run_state.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_batch_progress_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/core/theme/spacing.dart';

/// The progress card in a bottom sheet, closed by itself when the run ends.
Future<void> showSpeciesBatchSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => Consumer(
        builder: (context, ref, _) {
          ref.listen(speciesBatchProgressProvider, (_, next) {
            if (next == null && Navigator.of(sheetContext).canPop()) {
              Navigator.of(sheetContext).pop();
            }
          });
          return const SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                Spacing.s16,
                0,
                Spacing.s16,
                Spacing.s16,
              ),
              child: SpeciesBatchProgressCard(margin: EdgeInsets.zero),
            ),
          );
        },
      ),
    );

int _percent(SpeciesBatchProgress p) => (p.fraction * 100).floor();

/// Find species over many dives, seen from every page (issue #5127): a run
/// carries on whatever page the diver opens, so a strip across the window
/// shows it for as long as it goes, above the content on a desktop and
/// above the bottom navigation on a phone. A tap opens the full progress
/// card, with Resume and Cancel. Draws nothing while no run goes.
class SpeciesBatchStrip extends ConsumerWidget {
  const SpeciesBatchStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(speciesBatchProgressProvider);
    if (progress == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final background = progress.paused
        ? scheme.errorContainer
        : scheme.secondaryContainer;
    final foreground = progress.paused
        ? scheme.onErrorContainer
        : scheme.onSecondaryContainer;
    final status = progress.stopping
        ? l10n.speciesBatch_stopping
        : !progress.paused
        ? l10n.speciesBatch_progressTitle
        : progress.pauseReason == DiveRunPause.tooHot
        ? l10n.speciesReview_pausedHot
        : l10n.speciesBatch_pausedBackground;
    final counts = l10n.speciesBatch_progress(
      progress.diveNumber,
      progress.diveCount,
      progress.itemsDone,
      progress.itemsTotal,
    );
    return Material(
      key: const ValueKey('species_batch_strip'),
      color: background,
      child: InkWell(
        onTap: () => showSpeciesBatchSheet(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(
              minHeight: 3,
              value: progress.itemsTotal == 0 ? null : progress.fraction,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Spacing.s16,
                vertical: Spacing.s8,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.travel_explore_outlined,
                    size: 18,
                    color: foreground,
                  ),
                  const SizedBox(width: Spacing.s8),
                  Expanded(
                    child: Text(
                      '$status · $counts',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: foreground,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: Spacing.s8),
                  Text(
                    l10n.speciesBatch_percent(_percent(progress)),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: foreground,
                    ),
                  ),
                  Icon(Icons.chevron_right, color: foreground),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
