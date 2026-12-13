import 'package:flutter/material.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_avatar.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_share_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_owner_sections.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_owner_chip.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/presentation/utils/hose_length_label.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_status_indicator.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/equipment/presentation/providers/condition_badge_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/condition_finding_text.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_input_widget.dart';
import 'package:submersion/features/equipment/presentation/widgets/assembly_chips.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_row_label.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_location.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_tile_location.dart';
import 'package:submersion/features/firmware/presentation/widgets/firmware_update_badge.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_style.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_leading.dart';

/// One piece of equipment in a list, in detailed or compact mode (issue
/// #5542): a flat [EntityListItem] whose trailing block holds the type and
/// one status line.
class EquipmentListTile extends ConsumerWidget {
  final EquipmentItem item;
  final ListViewMode mode;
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

  /// Whether the Equipment page is sorted by hose length (issue #2149): a
  /// hose with a length then shows it in place of its type word.
  final bool showHoseLength;

  const EquipmentListTile({
    super.key,
    required this.item,
    this.mode = ListViewMode.detailed,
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
    this.showHoseLength = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    // Watched only under the hose length sort, so the other sorts never
    // rebuild on a unit change they do not show.
    final hoseLength = showHoseLength
        ? hoseLengthLabel(item, ref.watch(unitFormatterProvider), context.l10n)
        : null;
    // The rollup (issue #1487): a due part lights its assembly, and the
    // badge names the part. An ok rollup is no badge, as before.
    final rollup = ref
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
    // (condition phase 4b); a significant finding lights the avatar too.
    final finding = ref.watch(conditionBadgeProvider).value?[item.id];
    final source = pickBadgeSource(
      clockSeverity: worstClock?.status.severity,
      finding: finding,
    );
    final isOverdue = source == BadgeSource.finding
        ? finding!.severity == ConditionSeverity.significant
        : worstClock?.status.severity == ServiceClockSeverity.overdue;
    // A non-null subtitle forces the two-line tile layout, so only build one
    // when there is something to show: a differing full name, or chips.
    final index = ref.watch(equipmentComponentsIndexProvider).value;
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

    final detailed = mode == ListViewMode.detailed;
    final scheme = theme.colorScheme;
    final leadingSize = EntityListItemStyle.leadingSize(mode);
    Widget assemblyChips() => AssemblyChips(
      itemId: item.id,
      partCount: partCount,
      hideParentId: hideParentId,
    );

    return EntityListItem(
      featureId: 'equipment',
      title: item.name,
      mode: mode,
      leading: EntityListLeading(
        // The chosen cover photo takes a rounded square, the type icon a
        // circle (issue #3355); the avatar draws either.
        shape: item.coverMediaId != null
            ? EntityListLeadingShape.roundedSquare
            : EntityListLeadingShape.circle,
        fill: Colors.transparent,
        child: EquipmentAvatar(
          item: item,
          radius: leadingSize / 2,
          // An overdue service is a status signal, so it keeps the error
          // colours even with accents on: a cosmetic preference must not
          // hide a service warning.
          backgroundColor: isOverdue
              ? StatusColors.of(context).alert.container
              : accent?.withValues(
                      alpha: EntityListItemStyle.leadingAccentAlpha,
                    ) ??
                    scheme.tertiaryContainer,
          iconColor: isOverdue
              ? StatusColors.of(context).alert.onContainer
              : accent ?? scheme.onTertiaryContainer,
        ),
      ),
      subtitle: detail == null ? null : Text(detail),
      trailing: KeyedSubtree(
        key: trailingKey,
        child: _buildTrailing(
          context,
          source == BadgeSource.finding ? null : worstClock,
          source == BadgeSource.finding ? finding : null,
          firmwareUpdate: hasFirmwareUpdate(ref, item.id),
          hoseLength: hoseLength,
        ),
      ),
      footer: [
        if (hasChips) assemblyChips(),
        if (detailed && hasTags) TagChips(tags: tags, maxTags: _maxTags),
        if (hasOwner) EquipmentOwnerChip(ownerId: item.diverId),
      ],
      // A compact row has no footer, so the assembly and owner chips ride
      // its second line instead; the tags stay a detailed-row detail.
      statBadges: detailed
          ? const []
          : [
              // One wrapping badge: a lone badge yields room, so a long
              // owner name wraps instead of overflowing.
              if (hasChips || hasOwner)
                Wrap(
                  spacing: Spacing.s4,
                  runSpacing: Spacing.s4,
                  children: [
                    if (hasChips) assemblyChips(),
                    if (hasOwner) EquipmentOwnerChip(ownerId: item.diverId),
                  ],
                ),
            ],
      isSelected: isSelected,
      isChecked: isChecked,
      isSelectionMode: isSelectionMode,
      onCheckedChanged: onCheckChanged,
      onTap: onTap,
    );
  }

  static const int _maxTags = 3;

  /// The test handle on the trailing block: the type and its status line.
  static const Key trailingKey = ValueKey('equipment_row_trailing');

  Widget _buildTrailing(
    BuildContext context,
    RollupClock? worstClock,
    ConditionBadge? finding, {
    bool firmwareUpdate = false,
    String? hoseLength,
  }) {
    final theme = Theme.of(context);

    // Every label here is one line: the column is width-capped, and the
    // tile also caps its trailing height, so a wrapped label would overflow.
    final typeLabel = Text(
      hoseLength ?? item.type.localizedName(context.l10n),
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    // One second line at most, most urgent first. The place takes it only
    // when no badge needs it (issue #3625): a badge asks for action, and the
    // place is on the detail page.
    final place = location;
    final Widget? secondLine;
    if (finding != null) {
      final significant = finding.severity == ConditionSeverity.significant;
      secondLine = Text(
        conditionFindingShortLabel(finding.rule, context.l10n),
        style: theme.textTheme.labelSmall?.copyWith(
          color: significant
              ? theme.colorScheme.error
              : theme.colorScheme.tertiary,
          fontWeight: FontWeight.w600,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    } else if (worstClock != null) {
      secondLine = ServiceStatusIndicator(
        clock: worstClock,
        subjectId: item.id,
      );
    } else if (firmwareUpdate) {
      // A newer firmware release (issue #5104), below a clock or finding.
      secondLine = const FirmwareUpdateBadge();
    } else if (item.status != EquipmentStatus.active) {
      secondLine = Text(
        item.status.localizedName(context.l10n),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSecondaryContainer,
          fontWeight: FontWeight.w500,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    } else if (place != null) {
      secondLine = EquipmentTileLocation(location: place);
    } else {
      secondLine = null;
    }

    if (secondLine == null) return typeLabel;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [typeLabel, const SizedBox(height: 2), secondLine],
    );
  }
}
