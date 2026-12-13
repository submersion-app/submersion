// The detailed row of the dive centre list, split from
// dive_center_list_content.dart to keep that file within the size limit.

import 'package:flutter/material.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/selection_leading.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_closed_tag.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_avatar.dart';
import 'package:submersion/shared/widgets/country_flag.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// List tile widget for a dive center
class DiveCenterListTile extends ConsumerWidget {
  final DiveCenter center;
  final bool isSelected;
  final VoidCallback? onTap;
  final bool isSelectionMode;
  final bool isChecked;
  final ValueChanged<bool>? onCheckChanged;

  const DiveCenterListTile({
    super.key,
    required this.center,
    this.isSelected = false,
    this.onTap,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.onCheckChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final diveCountAsync = ref.watch(diveCenterDiveCountProvider(center.id));
    final priceLabel = centerListPriceLabel(
      context.l10n,
      ref.watch(centerListPricesProvider).value?[center.id],
      ref.watch(defaultCurrencyProvider),
    );

    final card = Card(
      margin: const EdgeInsets.symmetric(
        horizontal: Spacing.s16,
        vertical: Spacing.s4,
      ),
      color: isSelected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
          : null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.r12),
        child: Padding(
          padding: const EdgeInsets.all(kRecordCardDetailedPadding),
          // The row's width caps the price label, so a narrow phone keeps
          // room for the name (issue #5671).
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                // Logo or store icon, which becomes the checkbox in selection
                // mode.
                SelectionLeading(
                  isSelectionMode: isSelectionMode,
                  isChecked: isChecked,
                  onChanged: onCheckChanged,
                  child: DiveCenterAvatar(
                    logo: center.logo,
                    radius: 24,
                    shape: DiveCenterAvatarShape.roundedSquare,
                  ),
                ),
                const SizedBox(width: Spacing.s16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DiveCenterNameWithTag(
                        closed: center.isPermanentlyClosed,
                        name: Text(
                          center.name,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      if (center.fullLocationString != null) ...[
                        const SizedBox(height: Spacing.s4),
                        // The flag takes the pin's place; the pin returns when
                        // there is no flag (issue #5333).
                        LocationWithFlag(
                          section: FlagSection.diveCenters,
                          country: center.country,
                          fallbackLeading: Icon(
                            Icons.location_on_outlined,
                            size: 16,
                            color: theme.colorScheme.outline,
                          ),
                          text: Text(
                            center.fullLocationString!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.outline,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      if (center.affiliations.isNotEmpty) ...[
                        const SizedBox(height: Spacing.s4),
                        Text(
                          center.affiliationsDisplay,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (center.rating != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.star,
                            size: 16,
                            color: Colors.amber.shade700,
                          ),
                          const SizedBox(width: Spacing.s4),
                          Text(
                            formatRatingForDisplay(center.rating!),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: Spacing.s4),
                    diveCountAsync.when(
                      data: (count) => Text(
                        context.l10n.diveCenters_label_diveCount(count),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                      loading: () => const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      error: (e, s) => const SizedBox(),
                    ),
                    // Its price per dive, for comparing centres (#5286).
                    if (priceLabel case final label?) ...[
                      const SizedBox(height: Spacing.s4),
                      // Capped and wrapped, never cut, so a long translated
                      // "from" label neither squeezes the name nor loses its
                      // amount at a large text size (issue #5671).
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: listPriceLabelMaxWidth(
                            constraints.maxWidth,
                          ),
                        ),
                        child: Text(
                          label,
                          key: ValueKey('center-price-${center.id}'),
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                RecordListChevron(color: theme.colorScheme.outline),
              ],
            ),
          ),
        ),
      ),
    );
    // A permanently closed center stays listed, greyed (#3379).
    return greyIfClosed(closed: center.isPermanentlyClosed, child: card);
  }
}
