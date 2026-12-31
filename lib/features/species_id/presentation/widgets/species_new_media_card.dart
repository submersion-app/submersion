import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/find_species_batch_flow.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/core/theme/spacing.dart';

/// Home's hint for photos and videos added since it last offered them and
/// not yet checked for species (issue #5127), for instance after a
/// manifest brought new ones or a dive computer download linked some.
/// Find species opens the usual confirmation for exactly those dives;
/// nothing ever starts on its own. Not now hides it until more come.
class SpeciesNewMediaCard extends ConsumerWidget {
  const SpeciesNewMediaCard({super.key, this.margin});

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hint = ref.watch(speciesNewMediaProvider).value;
    if (hint == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Card(
      key: const ValueKey('species_new_media'),
      margin: margin,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Spacing.s16,
          Spacing.s12,
          Spacing.s8,
          Spacing.s4,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  Icons.travel_explore_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: Spacing.s12),
                Expanded(
                  child: Text(
                    l10n.speciesBatch_newMediaTitle,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Spacing.s8),
            Text(
              l10n.speciesBatch_newMediaBody(
                l10n.speciesBatch_items(hint.items),
                l10n.speciesBatch_dives(hint.diveIds.length),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    key: const ValueKey('species_new_media_dismiss'),
                    onPressed: () => _dismiss(ref),
                    child: Text(l10n.speciesBatch_newMediaDismiss),
                  ),
                  TextButton(
                    key: const ValueKey('species_new_media_find'),
                    onPressed: () => _find(context, ref, hint.diveIds),
                    child: Text(l10n.speciesBatch_newMediaFind),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _dismiss(WidgetRef ref) async {
    await ref.read(speciesNewMediaMarkProvider).dismiss();
    ref.invalidate(speciesNewMediaProvider);
  }

  /// The run looks at them: they are no longer new. Backing out of the
  /// confirmation leaves the hint as it was.
  Future<void> _find(
    BuildContext context,
    WidgetRef ref,
    List<String> diveIds,
  ) async {
    final mark = ref.read(speciesNewMediaMarkProvider);
    final outcome = await findSpeciesInDives(context, diveIds);
    if (outcome != BulkActionOutcome.completed) return;
    await mark.dismiss();
  }
}
