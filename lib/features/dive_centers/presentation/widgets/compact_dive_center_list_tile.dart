import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_closed_tag.dart';
import 'package:submersion/shared/selection/selection_checkbox_slot.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_avatar.dart';
import 'package:submersion/shared/widgets/country_flag.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// The gap after a centre's logo. It is off the spacing scale, kept at the
/// value the compact row has always used rather than moved to a nearby step.
const double _logoGap = 10;

/// Two-line compact card tile for the dive center list.
///
/// Line 1: Center name (expanded) | Dive count text
/// Line 2: Location string (secondary text color)
/// A chevron centred on both lines follows them at the card's end.
class CompactDiveCenterListTile extends StatelessWidget {
  final DiveCenter center;
  final int diveCount;

  /// The centre's price per dive as shown, such as "€45.00 a dive" or
  /// "from €35.00 a dive" (issues #5286, #5671); null when it has none.
  final String? priceLabel;
  final bool isSelected;
  final VoidCallback? onTap;
  final bool isSelectionMode;
  final bool isChecked;
  final ValueChanged<bool>? onCheckChanged;

  const CompactDiveCenterListTile({
    super.key,
    required this.center,
    required this.diveCount,
    this.priceLabel,
    this.isSelected = false,
    this.onTap,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.onCheckChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final cardColor = isSelected
        ? colorScheme.primaryContainer.withValues(alpha: 0.5)
        : null;
    final secondaryTextColor = colorScheme.onSurfaceVariant;

    final card = Card(
      margin: const EdgeInsets.symmetric(
        horizontal: Spacing.s16,
        vertical: Spacing.s2,
      ),
      color: cardColor,
      child: Semantics(
        button: true,
        label: center.name,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.r12),
          child: Padding(
            padding: const EdgeInsets.all(kRecordCardCompactPadding),
            child: RecordListChevronRow(
              chevronSize: RecordListChevron.compactSize,
              chevronColor: secondaryTextColor,
              // The row's width caps the price label, so a narrow phone
              // keeps room for the place (issue #5671).
              child: LayoutBuilder(
                builder: (context, constraints) => Row(
                  children: [
                    // The checkbox sits beside the whole two-line block rather
                    // than on line 1, so it stays vertically centred against it.
                    SelectionCheckboxSlot(
                      isSelectionMode: isSelectionMode,
                      isChecked: isChecked,
                      onChanged: onCheckChanged,
                    ),
                    // A logo only when the center has one; the compact row has
                    // no store icon to replace (#4460).
                    if (center.logo != null) ...[
                      DiveCenterAvatar(
                        logo: center.logo,
                        radius: 16,
                        shape: DiveCenterAvatarShape.roundedSquare,
                        cornerRadius: Radii.r6,
                      ),
                      const SizedBox(width: _logoGap),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Line 1: center name, dive count
                          Row(
                            children: [
                              Expanded(
                                child: DiveCenterNameWithTag(
                                  closed: center.isPermanentlyClosed,
                                  gap: Spacing.s6,
                                  name: Text(
                                    center.name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              const SizedBox(width: Spacing.s8),
                              Text(
                                '$diveCount dives',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: secondaryTextColor),
                              ),
                            ],
                          ),
                          // Line 2: location, and the price per dive
                          if (center.fullLocationString != null ||
                              priceLabel != null) ...[
                            const SizedBox(height: Spacing.s2),
                            Row(
                              children: [
                                Expanded(
                                  child: Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: LocationWithFlag(
                                      section: FlagSection.diveCenters,
                                      country: center.country,
                                      text: Text(
                                        center.fullLocationString ?? '',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: secondaryTextColor,
                                            ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ),
                                // Capped, so a long translated "from" label
                                // cannot push past the row, and wrapped rather
                                // than cut, so the amount always shows (issue
                                // #5671).
                                if (priceLabel case final label?) ...[
                                  const SizedBox(width: Spacing.s8),
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: listPriceLabelMaxWidth(
                                        constraints.maxWidth,
                                      ),
                                    ),
                                    child: Text(
                                      label,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                      textAlign: TextAlign.end,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // A permanently closed center stays listed, greyed (#3379).
    return greyIfClosed(closed: center.isPermanentlyClosed, child: card);
  }
}
