import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/equipment/presentation/providers/condition_badge_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/condition_finding_text.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_share_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_owner_sections.dart';
import 'package:submersion/features/equipment/presentation/utils/hose_length_label.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_owner_chip.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_status_indicator.dart';
import 'package:submersion/shared/selection/selection_checkbox_slot.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/firmware/presentation/widgets/firmware_update_badge.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/entity_list_item.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// Single-row flat tile for the equipment list (maximum density).
///
/// Row: Equipment name (expanded, then an owner icon on another profile's
/// gear) | Type label (~80px) | Service status (~80px) | Chevron
class DenseEquipmentListTile extends ConsumerWidget {
  final EquipmentItem item;
  final bool isSelected;
  final VoidCallback? onTap;
  final bool isSelectionMode;
  final bool isChecked;
  final ValueChanged<bool>? onCheckChanged;

  /// In the Equipment list's assembly view (issue #5071): the parts listed
  /// under the row by either link, in place of the component count.
  final int? partCount;

  /// In the assembly view, the badge also rolls up the parts installed in
  /// the item, which fold under its row there.
  final bool rollupInstalledParts;

  /// Whether the Equipment page is sorted by hose length (issue #2149): a
  /// hose with a length then shows it in the type column.
  final bool showHoseLength;

  const DenseEquipmentListTile({
    super.key,
    required this.item,
    this.isSelected = false,
    this.onTap,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.onCheckChanged,
    this.partCount,
    this.rollupInstalledParts = false,
    this.showHoseLength = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The rollup (issue #1487): a due part lights its assembly, except one
    // the diver does not own (#3326), whose status holds the slot. A fill
    // card (#6093) is no gear to look after.
    final maintained = !item.isRental && !item.isFillCard;
    final rollup = !maintained
        ? null
        : ref
              .watch(
                rollupInstalledParts
                    ? equipmentAssemblyRollupClockProvider
                    : equipmentRollupClockProvider,
              )
              .value?[item.id];
    final worstClock =
        rollup == null || rollup.status.severity == ServiceClockSeverity.ok
        ? null
        : rollup;
    // A condition finding competes with the clock for the one badge slot
    // (condition phase 4b); info findings never reach the map. One left on
    // gear the diver does not own (#3326) is not theirs to act on.
    final finding = !maintained
        ? null
        : ref.watch(conditionBadgeProvider).value?[item.id];
    final source = pickBadgeSource(
      clockSeverity: worstClock?.status.severity,
      finding: finding,
    );
    final isAssembly =
        (partCount ??
            ref
                .watch(equipmentInServiceComponentsIndexProvider)
                .value
                ?.componentCount(item.id) ??
            0) >
        0;
    final colorScheme = Theme.of(context).colorScheme;
    final rowColor = isSelected
        ? colorScheme.primaryContainer.withValues(alpha: 0.5)
        : null;
    final secondaryTextColor = colorScheme.onSurfaceVariant;
    final hoseLength = showHoseLength
        ? hoseLengthLabel(item, ref.watch(unitFormatterProvider), context.l10n)
        : null;
    // Another profile's gear shared with this one marks its owner (#2046),
    // as the compact card does.
    final hasOwner = showsOwnerChip(
      item,
      ref.watch(validatedCurrentDiverIdProvider).value,
      multipleDivers: ref.watch(hasMultipleDiversProvider),
    );

    return EntityListItem(
      layout: EntityListItemLayout.dense,
      color: rowColor,
      onTap: onTap,
      semanticsLabel: item.name,
      selected: isSelected,
      child: Row(
        children: [
          SelectionCheckboxSlot(
            isSelectionMode: isSelectionMode,
            isChecked: isChecked,
            onChanged: onCheckChanged,
            gap: Spacing.s8,
          ),
          if (isAssembly) ...[
            Icon(
              Icons.account_tree_outlined,
              size: 14,
              color: secondaryTextColor,
            ),
            const SizedBox(width: Spacing.s4),
          ],
          // Equipment name (expanded), then the owner icon right after it
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    item.name,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (hasOwner) ...[
                  const SizedBox(width: Spacing.s6),
                  EquipmentOwnerIcon(ownerId: item.diverId, size: 14),
                ],
              ],
            ),
          ),
          const SizedBox(width: Spacing.s8),
          // Type label (~80px)
          SizedBox(
            width: 80,
            child: Text(
              hoseLength ?? item.type.localizedName(context.l10n),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: secondaryTextColor),
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
            ),
          ),
          const SizedBox(width: Spacing.s8),
          // Service status indicator (~80px)
          SizedBox(
            width: 80,
            child: source == BadgeSource.finding
                ? _buildFindingStatus(context, finding!)
                : _buildServiceStatus(
                    context,
                    worstClock,
                    firmwareUpdate:
                        maintained && hasFirmwareUpdate(ref, item.id),
                  ),
          ),
          RecordListChevron(
            size: RecordListChevron.denseSize,
            color: secondaryTextColor,
          ),
        ],
      ),
    );
  }

  Widget _buildFindingStatus(BuildContext context, ConditionBadge finding) {
    final theme = Theme.of(context);
    final significant = finding.severity == ConditionSeverity.significant;
    return Text(
      conditionFindingShortLabel(finding.rule, context.l10n),
      style: theme.textTheme.labelSmall?.copyWith(
        color: significant
            ? theme.colorScheme.error
            : theme.colorScheme.tertiary,
        fontWeight: FontWeight.w600,
      ),
      textAlign: TextAlign.right,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _buildServiceStatus(
    BuildContext context,
    RollupClock? worstClock, {
    bool firmwareUpdate = false,
  }) {
    final theme = Theme.of(context);

    if (worstClock != null) {
      // Right-aligned like every other state in this column and the type
      // column beside it.
      return ServiceStatusIndicator(
        clock: worstClock,
        subjectId: item.id,
        textAlign: TextAlign.right,
      );
    }

    // A newer firmware release (issue #5104), below the clock.
    if (firmwareUpdate) {
      return const FirmwareUpdateBadge(textAlign: TextAlign.right);
    }

    if (item.status != EquipmentStatus.active) {
      return Text(
        item.status.localizedName(context.l10n),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSecondaryContainer,
          fontWeight: FontWeight.w500,
        ),
        textAlign: TextAlign.right,
        overflow: TextOverflow.ellipsis,
      );
    }

    return const SizedBox.shrink();
  }
}
