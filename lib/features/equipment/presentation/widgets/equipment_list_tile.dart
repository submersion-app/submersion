import 'package:flutter/material.dart';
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
import 'package:submersion/shared/widgets/entity_list_item.dart';
import 'package:submersion/shared/selection/selection_inset.dart';
import 'package:submersion/shared/selection/selection_leading.dart';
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
import 'package:submersion/shared/widgets/max_width_fraction.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_row_label.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_location.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_tile_location.dart';
import 'package:submersion/features/firmware/presentation/widgets/firmware_update_badge.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// An [EquipmentListTile]'s card margin in the assembly view (issue #5071):
/// the row's chevron gutter stands in for the start side.
const EdgeInsetsGeometry kFramedEquipmentTileMargin =
    EdgeInsetsDirectional.only(end: 16, top: 4, bottom: 4);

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

  /// The card's margin; null keeps the list's usual 16 dp sides. The
  /// assembly view passes [kFramedEquipmentTileMargin], its chevron gutter
  /// taking the start side's place.
  final EdgeInsetsGeometry? margin;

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
    this.margin,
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

    final trailing = _trailing(
      context,
      source == BadgeSource.finding ? null : worstClock,
      source == BadgeSource.finding ? finding : null,
      firmwareUpdate: hasFirmwareUpdate(ref, item.id),
      hoseLength: hoseLength,
    );
    final secondaryTextColor = theme.colorScheme.onSurfaceVariant;

    return EntityListItem(
      margin: margin ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: isSelected
          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
          : null,
      onTap: onTap,
      addSemantics: false,
      // One node for the whole card, as the ListTile it replaces read: a
      // screen reader hears the name, its detail and every badge together.
      wrapInk: (ink) => MergeSemantics(child: ink),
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
                const SizedBox(width: 12),
                // The type ends the name line and a badge the line under
                // it, as a site's rating ends its title line. Each is capped
                // at a share of the row, so a rollup label naming a long part
                // never leaves the name one letter per line (issue #1981).
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _EndAlignedLine(
                        lead: Text(
                          item.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        end: trailing.type,
                      ),
                      if (detail != null || trailing.badge != null) ...[
                        const SizedBox(height: 2),
                        _EndAlignedLine(
                          lead: detail == null
                              ? const SizedBox.shrink()
                              : Text(
                                  detail,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: secondaryTextColor,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                          end: trailing.badge,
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
                        padding: const EdgeInsets.only(top: 4),
                        child: TagChips(tags: tags, maxTags: 3),
                      ),
                    if (hasOwner)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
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

  /// The type label for the end of the name line, and the one badge, most
  /// urgent first, for the end of the line under it.
  ({Widget type, Widget? badge}) _trailing(
    BuildContext context,
    RollupClock? worstClock,
    ConditionBadge? finding, {
    bool firmwareUpdate = false,
    String? hoseLength,
  }) {
    final theme = Theme.of(context);

    // Every label here is one line: each is width-capped at the end of its
    // line, so a wrapped label would push the card taller than its text.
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

    return (type: typeLabel, badge: secondLine);
  }
}

/// One line of the card: [lead] takes the room, and [end], when there is
/// one, sits at the line's end, capped at a share of it (issue #1981).
class _EndAlignedLine extends StatelessWidget {
  const _EndAlignedLine({required this.lead, this.end});

  final Widget lead;
  final Widget? end;

  @override
  Widget build(BuildContext context) {
    final end = this.end;
    if (end == null) return lead;
    // A Row offers its end child unbounded width, so the line's own width
    // is handed down first for the fraction to cap against.
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Expanded(child: lead),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth),
            child: MaxWidthFraction(
              fraction: kListTileTrailingMaxWidthFraction,
              child: end,
            ),
          ),
        ],
      ),
    );
  }
}
