import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_sites/data/services/download_site_assigner.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_match_review_notifier.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_wizard_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The import summary's report of the dives a dive computer download linked
/// to the nearest own site (issue #5967): how many, to which sites and how
/// far, with Undo. Shows nothing when nothing was linked.
class AutoSiteAssignmentBox extends ConsumerStatefulWidget {
  const AutoSiteAssignmentBox({super.key});

  @override
  ConsumerState<AutoSiteAssignmentBox> createState() =>
      _AutoSiteAssignmentBoxState();
}

class _AutoSiteAssignmentBoxState extends ConsumerState<AutoSiteAssignmentBox> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(importWizardNotifierProvider);
    final linked = state.autoSites.linked;
    if (linked.isEmpty) return const SizedBox.shrink();
    final l = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final noteStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final sites = [
      for (final entry in _nearestBySite(linked))
        l.importSummary_autoSites_entry(
          entry.siteName,
          units.formatGeoDistance(entry.distanceMeters),
        ),
    ].join(', ');

    return Card(
      margin: const EdgeInsets.only(top: Spacing.s24),
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.add_location_alt, color: theme.colorScheme.primary),
                const SizedBox(width: Spacing.s8),
                Expanded(
                  child: Text(
                    l.importSummary_autoSites_title(linked.length),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Spacing.s4),
            Text(sites, style: noteStyle),
            if (state.autoSitesUndoFailed) ...[
              const SizedBox(height: Spacing.s4),
              Text(
                l.importSummary_autoSites_undoFailed,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: Spacing.s12),
            if (state.autoSitesUndone)
              Row(
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: theme.textTheme.bodyMedium?.fontSize,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: Spacing.s4),
                  Expanded(
                    child: Text(
                      l.importSummary_autoSites_undone,
                      style: noteStyle,
                    ),
                  ),
                ],
              )
            else
              OutlinedButton.icon(
                onPressed: _busy ? null : _undo,
                icon: const Icon(Icons.undo),
                label: Text(l.importSummary_autoSites_undo),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _undo() async {
    setState(() => _busy = true);
    await ref.read(importWizardNotifierProvider.notifier).undoAutoSites();
    // The wizard may have closed meanwhile, and [ref] with it.
    if (!mounted) return;
    // The unlinked dives may need the summary's Match sites offer again.
    ref.invalidate(eligibleImportedDivesProvider);
    setState(() => _busy = false);
  }

  /// Each site once, at the shortest distance any dive had to it, in the
  /// order the sites were first linked.
  static List<AutoAssignedDive> _nearestBySite(List<AutoAssignedDive> linked) {
    final bySite = <String, AutoAssignedDive>{};
    for (final entry in linked) {
      final seen = bySite[entry.siteId];
      if (seen == null || entry.distanceMeters < seen.distanceMeters) {
        bySite[entry.siteId] = entry;
      }
    }
    return bySite.values.toList();
  }
}
