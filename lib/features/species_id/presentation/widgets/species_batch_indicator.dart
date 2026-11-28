import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_batch_progress_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Find species over many dives, seen from every page (issue #5127): a run
/// carries on whatever page the diver opens, so its progress shows in the
/// navigation. Tapping it opens the full progress card.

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
              padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: SpeciesBatchProgressCard(margin: EdgeInsets.zero),
            ),
          );
        },
      ),
    );

int _percent(SpeciesBatchProgress p) => (p.fraction * 100).floor();

/// The navigation rail's widths, open (its `minExtendedWidth` in the main
/// scaffold) and closed (Material's default).
const double kRailExtendedWidth = 190;
const double kRailCollapsedWidth = 80;

/// The pill at the foot of the navigation rail, pinned below its scroll:
/// ring and percentage, with its label while the rail is [extended]. Draws
/// nothing while no run goes.
class SpeciesBatchRailPill extends ConsumerWidget {
  const SpeciesBatchRailPill({super.key, required this.extended});

  /// Whether the rail shows its labels, so the pill has room for its own.
  final bool extended;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(speciesBatchProgressProvider);
    if (progress == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final tooltip = l10n.speciesBatch_progress(
      progress.diveNumber,
      progress.diveCount,
      progress.itemsDone,
      progress.itemsTotal,
    );
    final ring = SizedBox.square(
      dimension: 20,
      child: CircularProgressIndicator(
        strokeWidth: 2.5,
        value: progress.itemsTotal == 0 ? null : progress.fraction,
      ),
    );
    // No wider than the rail above it, open or closed: a long translation
    // is cut short rather than widening the navigation.
    return ConstrainedBox(
      key: const ValueKey('species_batch_rail_pill'),
      constraints: BoxConstraints(
        maxWidth: extended ? kRailExtendedWidth : kRailCollapsedWidth,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
        child: Tooltip(
          message: tooltip,
          child: Material(
            color: progress.paused
                ? theme.colorScheme.errorContainer
                : theme.colorScheme.secondaryContainer,
            shape: const StadiumBorder(),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => showSpeciesBatchSheet(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: extended
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ring,
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              l10n.speciesBatch_pill(_percent(progress)),
                              style: theme.textTheme.labelLarge,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      )
                    : ring,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The slim strip above a phone's bottom navigation, like the GPS
/// recording's. Draws nothing while no run goes.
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
    return Material(
      key: const ValueKey('species_batch_strip'),
      color: background,
      child: InkWell(
        onTap: () => showSpeciesBatchSheet(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(
              minHeight: 2,
              value: progress.itemsTotal == 0 ? null : progress.fraction,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.travel_explore_outlined,
                    size: 18,
                    color: foreground,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.speciesBatch_progress(
                        progress.diveNumber,
                        progress.diveCount,
                        progress.itemsDone,
                        progress.itemsTotal,
                      ),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: foreground,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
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
