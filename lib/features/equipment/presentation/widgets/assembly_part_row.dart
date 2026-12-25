import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_share_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_owner_sections.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_type_icon.dart';
import 'package:submersion/features/equipment/presentation/widgets/assembly_row_frame.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_owner_chip.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_tile_end_labels.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/selection_checkbox_slot.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// One part inside an assembly's card in the Equipment list (issue #5869):
/// a slim row under the card's fold strip, so a rig reads as one card
/// rather than a card per part.
///
/// The row shows the part's type icon and name, and at its end the most
/// urgent badge (service, condition, firmware, status) or else its type,
/// as the cards' end labels do. A tap opens the part, exactly as tapping
/// its own card did. A part with parts of its own ([isExpanded] not null)
/// takes a fold chevron in the icon's place, outside the row's ink, so
/// folding it never opens it.
class AssemblyPartRow extends ConsumerWidget {
  const AssemblyPartRow({
    super.key,
    required this.item,
    required this.depth,
    this.isSelected = false,
    this.onTap,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.onCheckChanged,
    this.isExpanded,
    this.onToggle,
    this.detail,
    this.showHoseLength = false,
    this.wrapRow,
  });

  final EquipmentItem item;

  /// How many assemblies deep the part sits; 1 directly under the card's
  /// assembly. Each level past the first indents, up to
  /// [kAssemblyMaxIndentLevels].
  final int depth;

  final bool isSelected;
  final VoidCallback? onTap;
  final bool isSelectionMode;
  final bool isChecked;
  final ValueChanged<bool>? onCheckChanged;

  /// Whether the part's own parts show; null for a part with none.
  final bool? isExpanded;
  final VoidCallback? onToggle;

  /// What the list's row label adds after the name (issue #1549): brand and
  /// model, and the tie-break that tells identical parts apart. Null shows
  /// the name alone.
  final String? detail;

  /// Whether the list is sorted by hose length (issue #2149).
  final bool showHoseLength;

  /// Wraps the tappable row, not the fold chevron beside it, so a gesture
  /// the list adds there (the hold to edit, #5732) never takes a press on
  /// the chevron. Null leaves the row as it is.
  final Widget Function(Widget row)? wrapRow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final secondary = scheme.onSurfaceVariant;
    // Parts installed in this part fold under it too, so its badge rolls
    // them up, as an assembly's card does.
    final ends = equipmentEndLabels(
      context,
      ref,
      item: item,
      rollupInstalledParts: true,
      showHoseLength: showHoseLength,
    );
    final hasOwner = showsOwnerChip(
      item,
      ref.watch(validatedCurrentDiverIdProvider).value,
      multipleDivers: ref.watch(hasMultipleDiversProvider),
    );
    final indent =
        math.max(0, math.min(depth, kAssemblyMaxIndentLevels) - 1) *
        kAssemblyIndentStep;
    final expanded = isExpanded;

    final content = Row(
      children: [
        SelectionCheckboxSlot(
          isSelectionMode: isSelectionMode,
          isChecked: isChecked,
          onChanged: onCheckChanged,
          gap: Spacing.s4,
        ),
        if (expanded == null)
          SizedBox(
            width: kAssemblyChevronWidth,
            child: Icon(
              equipmentItemIcon(item),
              size: RecordListChevron.denseSize,
              color: secondary,
            ),
          ),
        Expanded(
          child: EquipmentEndAlignedLine(
            lead: Row(
              children: [
                Flexible(
                  flex: 3,
                  child: Text(
                    item.name,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (detail case final detail?) ...[
                  const SizedBox(width: Spacing.s6),
                  Flexible(
                    flex: 2,
                    child: Text(
                      detail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: secondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                if (hasOwner) ...[
                  const SizedBox(width: Spacing.s6),
                  EquipmentOwnerIcon(ownerId: item.diverId, size: 14),
                ],
              ],
            ),
            end: ends.badge ?? ends.type,
          ),
        ),
        const SizedBox(width: Spacing.s4),
        RecordListChevron(size: RecordListChevron.denseSize, color: secondary),
      ],
    );

    final Widget row = MergeSemantics(
      child: Semantics(
        button: true,
        selected: isSelected,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: kMinInteractiveDimension,
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                end: kRecordCardDetailedPadding,
              ),
              child: content,
            ),
          ),
        ),
      ),
    );

    return Ink(
      decoration: BoxDecoration(
        // Selection is a fill (docs/developer/ui-conventions.md), the same
        // one the cards take.
        color: isSelected
            ? scheme.primaryContainer.withValues(alpha: 0.5)
            : null,
        border: Border(
          top: BorderSide(color: scheme.outlineVariant, width: 0.5),
        ),
      ),
      child: Padding(
        // The icon's slot centres under the detailed card's 40 dp avatar,
        // 12 dp in from the card's edge.
        padding: EdgeInsetsDirectional.only(start: Spacing.s8 + indent),
        child: Row(
          children: [
            if (expanded != null)
              SizedBox(
                width: kAssemblyChevronWidth,
                child: Semantics(
                  expanded: expanded,
                  child: IconButton(
                    icon: Icon(
                      expanded ? Icons.expand_more : Icons.chevron_right,
                    ),
                    tooltip: expanded
                        ? context.l10n.equipment_list_hideParts
                        : context.l10n.equipment_list_showParts,
                    constraints: const BoxConstraints(
                      minWidth: kMinInteractiveDimension,
                      minHeight: kMinInteractiveDimension,
                    ),
                    onPressed: onToggle,
                  ),
                ),
              ),
            Expanded(child: wrapRow?.call(row) ?? row),
          ],
        ),
      ),
    );
  }
}
