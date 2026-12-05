import 'package:flutter/material.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/selection_checkbox_slot.dart';
import 'package:submersion/shared/widgets/country_flag.dart';
import 'package:submersion/features/shared_library/presentation/widgets/library_site_badge.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// Single-row flat tile for the site list (maximum density).
///
/// Row: Site name (expanded) | Location (truncated) | Dive count | Chevron
class DenseSiteListTile extends StatelessWidget {
  final String name;
  final String? location;
  final int diveCount;
  final VoidCallback? onTap;
  final bool isSelectionMode;
  final bool isSelected;
  final bool isHighlighted;
  final bool showSharedBadge;

  /// The site, when the row should show a shared site library badge (issue #2567).
  final DiveSite? site;

  const DenseSiteListTile({
    super.key,
    required this.name,
    this.location,
    required this.diveCount,
    this.onTap,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.isHighlighted = false,
    this.showSharedBadge = false,
    this.site,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final rowColor = (isSelected || isHighlighted)
        ? colorScheme.primaryContainer.withValues(alpha: 0.5)
        : null;
    final secondaryTextColor = colorScheme.onSurfaceVariant;

    return Semantics(
      button: true,
      label: name,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: rowColor,
          border: Border(
            bottom: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.5),
              width: 0.5,
            ),
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: kRecordRowDenseHorizontalPadding,
              vertical: 10,
            ),
            child: Row(
              children: [
                SelectionCheckboxSlot(
                  isSelectionMode: isSelectionMode,
                  isChecked: isSelected,
                  onChanged: (_) => onTap?.call(),
                  gap: 8,
                ),
                // Site name (expanded)
                Expanded(
                  child: Text(
                    name,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (showSharedBadge) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message:
                        context.l10n.accessibility_label_sharedWithProfiles,
                    child: Icon(
                      Icons.people_outline,
                      size: 16,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
                if (site != null) LibrarySiteBadge(site: site!),
                const SizedBox(width: 8),
                // Location (truncated, ~100px width)
                if (location != null)
                  SizedBox(
                    width: 100,
                    // The column is right-aligned, so the flag sits just
                    // before the text rather than at the column's far edge.
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: LocationWithFlag(
                        section: FlagSection.sites,
                        country: site?.country,
                        countryCode: site?.countryCode,
                        text: Text(
                          location!,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: secondaryTextColor),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          // A truncated location is as wide as its glyphs, so
                          // it keeps the flag's gap and the column's edge.
                          textWidthBasis: TextWidthBasis.longestLine,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                // Dive count (~40px)
                SizedBox(
                  width: 40,
                  child: Text(
                    '$diveCount',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: secondaryTextColor),
                    textAlign: TextAlign.right,
                  ),
                ),
                RecordListChevron(
                  size: RecordListChevron.denseSize,
                  color: secondaryTextColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
