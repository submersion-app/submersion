import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_match_review_page.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_match_review_notifier.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/tile_subtitle_action.dart';

/// The import summary's way to the site review, for those of [diveIds] that
/// have a position but no site. Shows nothing when there are none.
///
/// The active profile's dives get a button under the summary. Dives that
/// went to another profile get a text action in that profile's row, with its
/// [diverId]: the review then matches that profile's sites (issue #5967).
class ImportMatchSitesOffer extends ConsumerWidget {
  const ImportMatchSitesOffer({super.key, required this.diveIds, this.diverId});

  final List<String> diveIds;

  /// The profile the dives went to, when it is not the active one.
  final String? diverId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (diveIds.isEmpty) return const SizedBox.shrink();
    final ids =
        ref
            .watch(
              eligibleImportedDivesProvider(
                ImportedDiveIds(diveIds, diverId: diverId),
              ),
            )
            .value ??
        const <String>[];
    if (ids.isEmpty) return const SizedBox.shrink();
    final label = context.l10n.importSummary_matchSitesButton(ids.length);
    void open() => context.push(
      SiteMatchReviewPage.location(diverId: diverId),
      extra: ids,
    );
    if (diverId != null) {
      return TileSubtitleAction(label: label, onPressed: open);
    }
    return Padding(
      padding: const EdgeInsets.only(top: Spacing.s12),
      child: FilledButton.icon(
        icon: const Icon(Icons.add_location_alt_outlined),
        label: Text(label),
        onPressed: open,
      ),
    );
  }
}
