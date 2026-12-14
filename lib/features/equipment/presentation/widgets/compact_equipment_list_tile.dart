import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_location.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_share_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_owner_sections.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_row_label.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_owner_chip.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_tile_end_labels.dart';
import 'package:submersion/shared/selection/selection_checkbox_slot.dart';
import 'package:submersion/shared/widgets/entity_list_item.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// A [CompactEquipmentListTile]'s card margin in the assembly view: the
/// row's chevron gutter stands in for the start side, as for the detailed
/// card, with the compact card's 2 dp between rows.
const EdgeInsetsGeometry kFramedCompactEquipmentTileMargin =
    EdgeInsetsDirectional.only(
      end: Spacing.s16,
      top: Spacing.s2,
      bottom: Spacing.s2,
    );

/// Two-line compact card for the equipment list (issue #5542), laid out like
/// the compact site and dive cards.
///
/// Line 1: the name, an owner icon on another profile's gear, then the type
/// at the line's end.
/// Line 2: the brand and model (or the list's own label), then the one
/// badge: service, condition, firmware, status or where the item is kept.
/// There is no avatar, and no tags or chips, as on the other compact cards;
/// the owner icon stands in for the detailed card's owner chip.
class CompactEquipmentListTile extends ConsumerWidget {
  const CompactEquipmentListTile({
    super.key,
    required this.item,
    this.isSelected = false,
    this.onTap,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.onCheckChanged,
    this.label,
    this.location,
    this.rollupInstalledParts = false,
    this.margin,
    this.showHoseLength = false,
  });

  final EquipmentItem item;
  final bool isSelected;
  final VoidCallback? onTap;
  final bool isSelectionMode;
  final bool isChecked;
  final ValueChanged<bool>? onCheckChanged;

  /// The row's label as its list computed it (issue #1549); null falls back
  /// to the item's own brand and model.
  final EquipmentRowLabel? label;

  /// Where the item is kept (issue #3625), shown when no badge needs line 2.
  final EquipmentLocation? location;

  /// In the assembly view, the badge also rolls up the parts installed in
  /// the item.
  final bool rollupInstalledParts;

  /// The card's margin; null keeps the compact card's usual margin. The
  /// assembly view passes [kFramedCompactEquipmentTileMargin].
  final EdgeInsetsGeometry? margin;

  /// Whether the list is sorted by hose length (issue #2149): a hose with a
  /// length then shows it in place of its type word.
  final bool showHoseLength;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final secondaryTextColor = theme.colorScheme.onSurfaceVariant;
    final ends = equipmentEndLabels(
      context,
      ref,
      item: item,
      location: location,
      rollupInstalledParts: rollupInstalledParts,
      showHoseLength: showHoseLength,
    );
    final detail =
        label?.subtitle ?? (item.fullName != item.name ? item.fullName : null);
    // Another profile's gear shared with this one marks its owner (#2046).
    final hasOwner = showsOwnerChip(
      item,
      ref.watch(validatedCurrentDiverIdProvider).value,
      multipleDivers: ref.watch(hasMultipleDiversProvider),
    );

    return EntityListItem(
      layout: EntityListItemLayout.compact,
      margin: margin,
      color: isSelected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
          : null,
      onTap: onTap,
      selected: isSelected,
      // One button node for the whole card, as on the detailed card.
      wrapInk: (ink) => MergeSemantics(child: ink),
      child: RecordListChevronRow(
        chevronSize: RecordListChevron.compactSize,
        chevronColor: secondaryTextColor,
        child: Row(
          children: [
            SelectionCheckboxSlot(
              isSelectionMode: isSelectionMode,
              isChecked: isChecked,
              onChanged: onCheckChanged,
              gap: Spacing.s8,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EquipmentEndAlignedLine(
                    lead: Row(
                      children: [
                        Flexible(
                          child: Text(
                            item.name,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (hasOwner) ...[
                          const SizedBox(width: Spacing.s6),
                          EquipmentOwnerIcon(ownerId: item.diverId),
                        ],
                      ],
                    ),
                    end: ends.type,
                  ),
                  if (detail != null || ends.badge != null) ...[
                    const SizedBox(height: Spacing.s2),
                    EquipmentEndAlignedLine(
                      lead: detail == null
                          ? const SizedBox.shrink()
                          : Text(
                              detail,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: secondaryTextColor,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                      end: ends.badge,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
