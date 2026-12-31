import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_avatar.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_share_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_owner_sections.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_owner_chip.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/shared/widgets/entity_list_item.dart';
import 'package:submersion/shared/selection/selection_inset.dart';
import 'package:submersion/shared/selection/selection_leading.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_input_widget.dart';
import 'package:submersion/features/equipment/presentation/widgets/assembly_chips.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_row_label.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_location.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_tile_end_labels.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// List item widget for displaying equipment
class EquipmentListTile extends ConsumerWidget {
  final EquipmentItem item;
  final bool isSelected;
  final VoidCallback? onTap;
  final bool isSelectionMode;
  final bool isChecked;
  final ValueChanged<bool>? onCheckChanged;

  /// The item's tags, handed in by the list (issue #1942), which reads every
  /// item's tags in one batch; the tile reads no provider for them. Up to
  /// three show, then a "+N" chip.
  final List<Tag> tags;

  /// The row's label as its list computed it (issue #1549): telling identical
  /// items apart takes the whole list. Null falls back to the item's own
  /// brand and model, for a tile shown on its own.
  final EquipmentRowLabel? label;

  /// Where the item is kept (issue #3625), handed in by the list, which reads
  /// every item's place in one go. Shown under the type when no badge holds
  /// that line; null shows nothing (no recorded place, or the list already
  /// names the place in its heading).
  final EquipmentLocation? location;

  /// In the Equipment list's assembly view (issue #5071): the parts listed
  /// under the row by either link, shown in place of the component count.
  final int? partCount;

  /// In the assembly view, the assembly the row sits under: its "Part of"
  /// chip would repeat the row above, so it is left out.
  final String? hideParentId;

  /// In the assembly view, the badge also rolls up the parts installed in
  /// the item, which fold under its row there.
  final bool rollupInstalledParts;

  /// Drawn inside the card below the item (issue #5869): an assembly's fold
  /// strip and its part rows. Null for any other card.
  final Widget? footer;

  /// Wraps the item's own row, above [footer], for the list's keyboard
  /// stop: a stop around the whole card would also take a tap on a part
  /// row. Null leaves the row as it is.
  final Widget Function(Widget row)? wrapHead;

  /// Whether the Equipment page is sorted by hose length (issue #2149): a
  /// hose with a length then shows it in place of its type word.
  final bool showHoseLength;

  /// The lines under the name start where the name does: the avatar's
  /// 40 dp and the 12 dp gap after it.
  static const _contentInset = 52.0;

  const EquipmentListTile({
    super.key,
    required this.item,
    this.isSelected = false,
    this.onTap,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.onCheckChanged,
    this.tags = const [],
    this.label,
    this.location,
    this.partCount,
    this.hideParentId,
    this.rollupInstalledParts = false,
    this.footer,
    this.wrapHead,
    this.showHoseLength = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ends = equipmentEndLabels(
      context,
      ref,
      item: item,
      location: location,
      rollupInstalledParts: rollupInstalledParts,
      showHoseLength: showHoseLength,
    );
    final isOverdue = ends.isOverdue;
    // The chip block under the name is drawn only when it has something
    // to show.
    final index = ref.watch(equipmentInServiceComponentsIndexProvider).value;
    final hasChips =
        index != null &&
        AssemblyChips.showsAny(
          index,
          item.id,
          partCount: partCount,
          hideParentId: hideParentId,
        );
    final detail =
        label?.subtitle ?? (item.fullName != item.name ? item.fullName : null);
    final hasTags = tags.isNotEmpty;
    // Another profile's gear shared with this one names its owner (#2046).
    final hasOwner = showsOwnerChip(
      item,
      ref.watch(validatedCurrentDiverIdProvider).value,
      multipleDivers: ref.watch(hasMultipleDiversProvider),
    );
    final accent = resolveFeatureAccent(
      context,
      ref,
      surface: AccentSurface.list,
      featureId: 'equipment',
    );

    final secondaryTextColor = theme.colorScheme.onSurfaceVariant;

    return EntityListItem(
      footer: footer,
      color: isSelected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
          : null,
      onTap: onTap,
      selected: isSelected,
      // One button node for the whole card, as the ListTile it replaces
      // read: a screen reader hears the name, its detail and every badge
      // together.
      wrapInk: (ink) {
        final row = MergeSemantics(child: ink);
        return wrapHead?.call(row) ?? row;
      },
      child: RecordListChevronRow(
        chevronColor: secondaryTextColor,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SelectionLeading(
                  isSelectionMode: isSelectionMode,
                  isChecked: isChecked,
                  onChanged: onCheckChanged,
                  // The chosen cover photo, else the type icon (issue #3355).
                  child: EquipmentAvatar(
                    item: item,
                    radius: 20,
                    // An overdue service is a status signal, so it keeps the
                    // error colors even with accents on -- a cosmetic
                    // preference must not hide a service warning.
                    backgroundColor: isOverdue
                        ? StatusColors.of(context).alert.container
                        : accent?.withValues(alpha: 0.15) ??
                              theme.colorScheme.tertiaryContainer,
                    iconColor: isOverdue
                        ? StatusColors.of(context).alert.onContainer
                        : accent ?? theme.colorScheme.onTertiaryContainer,
                  ),
                ),
                const SizedBox(width: Spacing.s12),
                // The type ends the name line and a badge the line under
                // it, as a site's rating ends its title line. Each is capped
                // at a share of the row, so a rollup label naming a long part
                // never leaves the name one letter per line (issue #1981).
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EquipmentEndAlignedLine(
                        lead: Text(
                          item.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        end: ends.type,
                      ),
                      if (detail != null || ends.badge != null) ...[
                        const SizedBox(height: Spacing.s2),
                        EquipmentEndAlignedLine(
                          // The detail wraps, as the ListTile subtitle did,
                          // so a tie-break at its end that tells identical
                          // items apart always shows (issue #1549).
                          lead: detail == null
                              ? const SizedBox.shrink()
                              : Text(
                                  detail,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: secondaryTextColor,
                                  ),
                                ),
                          end: ends.badge,
                          endFraction: equipmentBadgeFraction(item),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (hasChips || hasTags || hasOwner)
              SelectionInset(
                isSelectionMode: isSelectionMode,
                start: _contentInset,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasChips)
                      AssemblyChips(
                        itemId: item.id,
                        partCount: partCount,
                        hideParentId: hideParentId,
                      ),
                    if (hasTags)
                      Padding(
                        padding: const EdgeInsets.only(top: Spacing.s4),
                        child: TagChips(tags: tags, maxTags: 3),
                      ),
                    if (hasOwner)
                      Padding(
                        padding: const EdgeInsets.only(top: Spacing.s4),
                        child: EquipmentOwnerChip(ownerId: item.diverId),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
