import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_browser_routes.dart';
import 'package:submersion/features/equipment/presentation/providers/gear_catalogue_review_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Where the check of existing gear against the catalogue lives (#5196).
const String kGearCatalogueReviewRoute = '/equipment/catalogue-review';

/// The value of the gear overflow menu's entry for that check.
const String kGearCatalogueReviewMenuValue = 'gear_catalogue_review';

/// The value of the gear overflow menu's entry for the catalogue browser
/// (issue #5301).
const String kCatalogueBrowserMenuValue = 'gear_catalogue_browse';

const double _iconSize = 20;

/// The gear overflow menu's catalogue entries, the same in each of the
/// places that menu is built: the check of the diver's gear, and the
/// catalogue browser (issue #5301).
List<PopupMenuEntry<String>> gearCatalogueReviewMenuEntries(
  BuildContext context,
) => [
  if (offersLogbookChanges)
    PopupMenuItem(
      value: kGearCatalogueReviewMenuValue,
      child: ListTile(
        leading: const Icon(Icons.fact_check_outlined),
        title: Text(context.l10n.equipment_catalogueReview_menu),
        contentPadding: EdgeInsets.zero,
      ),
    ),
  PopupMenuItem(
    value: kCatalogueBrowserMenuValue,
    child: ListTile(
      leading: const Icon(Icons.menu_book_outlined),
      title: Text(context.l10n.equipment_catalogueBrowser_menu),
      contentPadding: EdgeInsets.zero,
    ),
  ),
];

/// Opens the check, or the catalogue browser, when [value] is one of the
/// menu's catalogue entries; whether it was.
bool handleGearCatalogueReviewMenu(BuildContext context, String value) {
  switch (value) {
    case kGearCatalogueReviewMenuValue:
      context.push(kGearCatalogueReviewRoute);
    case kCatalogueBrowserMenuValue:
      context.push(kCatalogueBrowserPath);
    default:
      return false;
  }
  return true;
}

/// One line above the gear list while the equipment catalogue has details
/// waiting for the diver's gear, with the way to the check.
///
/// It takes no room when there is nothing new to say: no pairs, or none
/// since the diver last dismissed it. Dismissing remembers the pairs
/// waiting then, so it returns only for a pair that is new or offers more.
class GearCatalogueNotice extends ConsumerWidget {
  const GearCatalogueNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!offersLogbookChanges ||
        ref.watch(gearCatalogueNoticeCountProvider) == 0) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(
        Spacing.s12,
        Spacing.s4,
        Spacing.s4,
        Spacing.s4,
      ),
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer.withValues(alpha: 0.5),
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.fact_check_outlined,
            size: _iconSize,
            color: colorScheme.onSecondaryContainer,
          ),
          const SizedBox(width: Spacing.s8),
          // The text and its action wrap together, so a long translation
          // drops the action to its own line and never pushes it off.
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Spacing.s8,
              children: [
                Text(l10n.equipment_catalogueReview_notice),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => context.push(kGearCatalogueReviewRoute),
                  child: Text(l10n.equipment_catalogueReview_noticeReview),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: _iconSize),
            tooltip: l10n.common_action_dismiss,
            visualDensity: VisualDensity.compact,
            onPressed: () {
              final pairs =
                  ref.read(gearCataloguePairsProvider).value ?? const [];
              ref
                  .read(gearCatalogueNoticeSeenNotifierProvider.notifier)
                  .dismiss([for (final pair in pairs) pair.key]);
            },
          ),
        ],
      ),
    );
  }
}
