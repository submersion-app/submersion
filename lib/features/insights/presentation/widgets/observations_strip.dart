import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/observations_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/observation_card.dart';
import 'package:submersion/features/insights/presentation/widgets/stat_section_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';
import 'package:submersion/shared/widgets/info_sheet/dive_terms.dart';

/// Up to three observations at the top of the Insights Overview page
/// (#2381, moved off the phone landing in #4559).
/// Takes no space at all while loading or when there is nothing to say;
/// [padding] applies only when it shows something.
class ObservationsStrip extends ConsumerWidget {
  final EdgeInsetsGeometry padding;

  const ObservationsStrip({super.key, this.padding = EdgeInsets.zero});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final strip = ref.watch(observationStripProvider);
    final filtered = ref.watch(
      insightsFilterProvider.select((f) => f.hasActiveFilters),
    );
    return strip.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => Padding(
        padding: padding,
        child: StatEmptyState(
          icon: Icons.error_outline,
          message: l10n.insights_observations_error,
          action: l10n.insights_records_retry,
          onAction: () => retryObservations(ref),
        ),
      ),
      data: (observations) {
        if (observations.isEmpty) return const SizedBox.shrink();
        final theme = Theme.of(context);
        // One card holds the header and every observation, hairlines between
        // the rows, so the strip reads as a single section like Records
        // below it rather than a stack of separate boxes (#5328).
        return Padding(
          padding: padding,
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    Spacing.s16,
                    Spacing.s4,
                    Spacing.s4,
                    0,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.insights_observations_title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => openObservationsPage(context),
                        child: Text(l10n.insights_observations_seeAll),
                      ),
                      HeaderInfoButton(
                        title: l10n.insights_observations_title,
                        height: 40,
                        content: (context) => termsInfo(
                          context.l10n,
                          infoUnits(context),
                          title: context.l10n.insights_observations_title,
                          summary:
                              context.l10n.info_insights_observations_summary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (filtered)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Spacing.s16,
                      0,
                      Spacing.s16,
                      Spacing.s4,
                    ),
                    child: Text(
                      l10n.insights_observations_filterNote,
                      key: const Key('observations-filter-note'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                for (final (i, o) in observations.indexed) ...[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      indent: Spacing.s12,
                      endIndent: Spacing.s12,
                    ),
                  ObservationTile(observation: o),
                ],
                const SizedBox(height: Spacing.s4),
              ],
            ),
          ),
        );
      },
    );
  }
}
