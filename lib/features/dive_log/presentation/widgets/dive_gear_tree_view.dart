import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/services/dive_figure_inputs.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/equipment/domain/services/assembly_snapshot.dart';
import 'package:submersion/features/equipment/domain/services/gear_tree.dart';
import 'package:submersion/features/equipment/figure/presentation/figure_palette_theme.dart';
import 'package:submersion/features/equipment/presentation/providers/assembly_snapshot_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_arrangement_provider.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_set_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_share_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_owner_sections.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_row_label.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_row_labels_of.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_type_icon.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_group_header.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_owner_chip.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_status_indicator.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/dive_log/presentation/widgets/shared_gear_note_line.dart';

/// The gear on a dive, rendered the same way on the detail and edit pages
/// (issue #1487): the sets applied to the dive as a row of chips, then
/// every top-level row, set and hand-added alike, ordered and optionally
/// type-grouped by the diver's arrangement as one list (#2031), an
/// assembly as one collapsed row that expands in place to its parts in
/// template order.
///
/// Grouped by type, each type is named in a column at the left, beside its
/// first row, not on a heading row of its own: most types on a dive hold a
/// single item, and a heading row each nearly doubled the list's height
/// (issue #5859). The rows are compact for the same reason.
///
/// A row-removal callback puts the rows in edit mode. A top-level row,
/// loose or assembly, is removed through [onRemoveSubtree] (a loose row is
/// a one-row subtree); a part beneath an assembly through [onRemovePart];
/// a whole set through [onRemoveSet], which only affects the set chips.
///
/// [rowTrailing] adds a widget at the start of every row's trailing edge,
/// parts included; the detail page uses it for the check-in chip.
///
/// An assembly whose template has gained parts since this dive was logged
/// reads "4 of 9 components" (issue #1988), and [onUpdateAssembly] puts an
/// "Add missing parts" control on that row. Until the template and the
/// part statuses load, rows show the plain count.
class DiveGearTreeView extends ConsumerStatefulWidget {
  final List<GearLink> links;
  final void Function(EquipmentItem item)? onTap;
  final void Function(String setId)? onRemoveSet;
  final void Function(String equipmentId)? onRemoveSubtree;
  final void Function(String equipmentId)? onRemovePart;
  final Widget Function(EquipmentItem item)? rowTrailing;
  final void Function(GearLink link)? onUpdateAssembly;

  /// Whether this tree is a present-tense view of the gear. Dive edit and a
  /// planned dive pass true; a logged past dive passes false, so its record
  /// does not gain a mark about today's service state.
  final bool showServiceStatus;

  /// The diver whose dive this is. A row whose item another profile owns
  /// shows that owner's chip (issue #2046). Null shows no chips.
  final String? ownerReferenceDiverId;

  /// A note per item that is also on another profile's overlapping dive
  /// (issue #2853); null, or a null answer, shows none. Only the dive
  /// editor passes it.
  final String? Function(String equipmentId)? overlapNote;

  /// The item flashing on the figure, highlighted here too. Only a
  /// top-level row highlights: the figure draws no parts. The rows carry
  /// no figure numbers, since the figure names every item (issue #2774).
  final String? selectedItemId;

  /// A key for a top-level row, so a tap on the figure can scroll to it.
  final Key? Function(String itemId)? rowKey;

  /// The widest the type column grows. Wide enough for the common type
  /// names on one line at the default text size; a longer name, or a larger
  /// text size, wraps onto a second line rather than taking width from the
  /// item names beside it. Off the spacing scale: it is a column width, set
  /// by the labels it holds.
  static const double maxGutterWidth = 104;

  /// The share of the screen's width the type column may take. On a phone
  /// this is the tighter cap: a long type name wraps there so the item
  /// names, which carry the detail, keep their width.
  static const double maxGutterScreenShare = 0.2;

  const DiveGearTreeView({
    super.key,
    required this.links,
    this.onTap,
    this.onRemoveSet,
    this.onRemoveSubtree,
    this.onRemovePart,
    this.rowTrailing,
    this.onUpdateAssembly,
    this.showServiceStatus = false,
    this.ownerReferenceDiverId,
    this.overlapNote,
    this.selectedItemId,
    this.rowKey,
  });

  @override
  ConsumerState<DiveGearTreeView> createState() => _DiveGearTreeViewState();
}

/// The compact row's icon disc, smaller than a ListTile's default leading
/// avatar so the dense rows stay balanced (issue #5859).
const double _avatarRadius = 16;
const double _avatarIconSize = 18;

class _DiveGearTreeViewState extends ConsumerState<DiveGearTreeView> {
  final _expanded = <String>{};

  /// The type column's width: the widest type label shown, capped at
  /// [DiveGearTreeView.maxGutterWidth] and at
  /// [DiveGearTreeView.maxGutterScreenShare] of the screen. Measured at the
  /// diver's text size, so the item names keep every pixel the labels do
  /// not need.
  double _gutterWidth(BuildContext context, Iterable<EquipmentType> types) {
    final l10n = context.l10n;
    final style = Theme.of(context).textTheme.labelLarge;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    var widest = 0.0;
    for (final type in types) {
      final painter = TextPainter(
        text: TextSpan(text: type.localizedName(l10n), style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    final cap = math.min(
      DiveGearTreeView.maxGutterWidth,
      MediaQuery.sizeOf(context).width * DiveGearTreeView.maxGutterScreenShare,
    );
    return math.min(widest.ceilToDouble(), cap);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final arrangement = ref.watch(equipmentArrangementProvider);
    final setsById = {
      for (final s in ref.watch(equipmentSetsProvider).valueOrNull ?? const [])
        s.id: s,
    };
    final roots = GearTree.build(widget.links);
    final rootsById = {for (final n in roots) n.link.item.id: n};
    final setIds = GearTree.setIds(widget.links);
    final index = ref.watch(equipmentComponentsIndexProvider).value;
    final activeParts = ref.watch(activeComponentIdsProvider).value;
    final shortfalls = index == null || activeParts == null
        ? const <String, AssemblyShortfall>{}
        : AssemblySnapshot.shortfalls(
            [for (final l in widget.links) l.provenance],
            index: index,
            isActive: activeParts.contains,
          );
    // Every item on the dive, parts included, labelled as one list: telling
    // identical items apart means comparing them with their neighbours
    // (#1549).
    final labels = equipmentRowLabelsOf(context, ref, [
      for (final link in widget.links) link.item,
    ]);
    // The arrangement sees every top-level item on the dive at once; parts
    // keep template order underneath their assembly. The dive figure orders
    // the same rows the same way.
    final groups = arrangedDiveGear(
      widget.links,
      arrangement,
      typeLabel: (type) => type.localizedName(l10n),
    );
    final gutter = _gutterWidth(context, [
      for (final group in groups) ?group.type,
    ]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (setIds.isNotEmpty)
          _SetChips(
            // A deleted set, or one whose name the editor trimmed to empty,
            // takes the fallback so no chip renders without a label.
            names: {
              for (final id in setIds)
                id: switch (setsById[id]?.name.trim()) {
                  final name? when name.isNotEmpty => name,
                  _ => l10n.diveLog_gear_unknownSet,
                },
            },
            onRemove: widget.onRemoveSet,
          ),
        for (final group in groups)
          for (final (i, item) in group.items.indexed)
            ..._rows(
              context,
              rootsById[item.id]!,
              depth: 0,
              showType: group.type == null,
              shortfalls: shortfalls,
              labels: labels,
              // A flat list has no type column; a grouped one names the
              // type beside the group's first row only.
              gutter: group.type == null
                  ? null
                  : (
                      width: gutter,
                      label: i == 0
                          ? EquipmentGroupHeader.gutter(type: group.type!)
                          : null,
                    ),
            ),
      ],
    );
  }

  List<Widget> _rows(
    BuildContext context,
    GearNode node, {
    required int depth,
    required bool showType,
    required Map<String, AssemblyShortfall> shortfalls,
    required Map<String, EquipmentRowLabel> labels,
    ({double width, Widget? label})? gutter,
  }) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final item = node.link.item;
    final hasParts = node.children.isNotEmpty;
    final open = _expanded.contains(item.id);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final shortfall = shortfalls[item.id];
    // An outer assembly behind only through a nested one keeps the plain
    // count: its own parts are all there.
    final fewerParts =
        shortfall != null && shortfall.partsAvailable > shortfall.partsOnDive;
    final subtitleParts = <String>[
      ...?labels[item.id]?.subtitleParts,
      if (fewerParts)
        l10n.equipment_components_countOfTotal(
          shortfall.partsOnDive,
          shortfall.partsAvailable,
        )
      else if (hasParts)
        l10n.equipment_components_count(node.children.length),
    ];
    final removeTooltip = hasParts
        ? l10n.diveLog_gear_removeAssembly
        : depth == 0
        ? l10n.diveLog_edit_tooltip_removeEquipment
        : l10n.diveLog_gear_removePart;
    // A row gets a control only when the callback it would call is there:
    // top-level rows and assemblies remove through onRemoveSubtree, a part
    // through onRemovePart. The set header owns its own button, so no row
    // ever shows a dead icon.
    final remove = hasParts || depth == 0
        ? widget.onRemoveSubtree
        : widget.onRemovePart;
    final flashing = depth == 0 && item.id == widget.selectedItemId;
    final highlight = flashing ? figureHighlightFor(theme.colorScheme) : null;

    final tile = Padding(
      padding: EdgeInsets.only(left: 24.0 * depth),
      child: ListTile(
        key: ValueKey('gear-row-${item.id}'),
        dense: true,
        visualDensity: VisualDensity.compact,
        horizontalTitleGap: Spacing.s12,
        contentPadding: EdgeInsets.zero,
        tileColor: highlight?.fill,
        textColor: highlight?.onFill,
        iconColor: highlight?.onFill,
        leading: CircleAvatar(
          radius: _avatarRadius,
          backgroundColor: theme.colorScheme.tertiaryContainer,
          child: Icon(
            equipmentItemIcon(item),
            color: theme.colorScheme.onTertiaryContainer,
            size: _avatarIconSize,
          ),
        ),
        title: Text(item.name),
        subtitle: _rowSubtitle(subtitleParts, item.id, muted),
        onTap: widget.onTap == null ? null : () => widget.onTap!(item),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showsOwnerChip(
              item,
              widget.ownerReferenceDiverId,
              multipleDivers: ref.watch(hasMultipleDiversProvider),
            )) ...[
              EquipmentOwnerChip(ownerId: item.diverId),
              const SizedBox(width: 4),
            ],
            ServiceStatusIndicatorFor(
              equipmentId: item.id,
              density: ServiceIndicatorDensity.dot,
              enabled: widget.showServiceStatus,
            ),
            if (widget.rowTrailing case final trailing?) trailing(item),
            // Redundant under a group heading, which already names the
            // type, and for a part, whose parent row says what it is.
            if (depth == 0 && showType)
              Text(item.type.localizedName(l10n), style: muted),
            if (shortfall != null && widget.onUpdateAssembly != null)
              IconButton(
                icon: const Icon(Icons.playlist_add, size: 20),
                tooltip: l10n.diveLog_gear_addMissingParts,
                onPressed: () => widget.onUpdateAssembly!(node.link),
              ),
            if (hasParts)
              IconButton(
                icon: Icon(open ? Icons.expand_less : Icons.expand_more),
                tooltip: open
                    ? l10n.diveLog_gear_collapse
                    : l10n.diveLog_gear_expand,
                onPressed: () => setState(() {
                  if (!_expanded.remove(item.id)) _expanded.add(item.id);
                }),
              ),
            if (remove != null)
              IconButton(
                icon: const Icon(Icons.close, size: 20),
                tooltip: removeTooltip,
                onPressed: () => remove(item.id),
              )
            else if (widget.onTap != null)
              const Icon(Icons.chevron_right, size: 20),
          ],
        ),
      ),
    );
    return [
      KeyedSubtree(
        key: depth == 0 ? widget.rowKey?.call(item.id) : null,
        child: gutter == null
            ? tile
            : Row(
                children: [
                  SizedBox(width: gutter.width, child: gutter.label),
                  const SizedBox(width: Spacing.s12),
                  Expanded(child: tile),
                ],
              ),
      ),
      if (hasParts && open)
        for (final child in node.children)
          ..._rows(
            context,
            child,
            depth: depth + 1,
            showType: false,
            shortfalls: shortfalls,
            labels: labels,
            // Parts keep the column, empty, so they indent under their
            // assembly's row rather than under its type.
            gutter: gutter == null ? null : (width: gutter.width, label: null),
          ),
    ];
  }

  /// The row's details, and under them the shared gear note when there is
  /// one (issue #2853). Plain text when there is no note, as before.
  Widget? _rowSubtitle(List<String> parts, String itemId, TextStyle? muted) {
    final note = widget.overlapNote?.call(itemId);
    final details = parts.isEmpty
        ? null
        : Text(parts.join(' · '), style: muted);
    if (note == null) return details;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ?details,
        SharedGearNoteLine(note, style: muted),
      ],
    );
  }
}

/// The sets applied to the dive, one chip each. With [onRemove] the chip
/// carries a delete control; the caller decides what removing the set does
/// to its gear (the edit page asks, issue #4500).
class _SetChips extends StatelessWidget {
  /// Set id to the name shown, in the order the sets were applied.
  final Map<String, String> names;
  final void Function(String setId)? onRemove;

  const _SetChips({required this.names, this.onRemove});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final remove = onRemove;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final MapEntry(key: id, value: name) in names.entries)
            Chip(
              key: ValueKey('gear-set-$id'),
              avatar: Icon(
                Icons.inventory_2_outlined,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              label: Text(name),
              deleteIcon: const Icon(Icons.close, size: 18),
              deleteButtonTooltipMessage: context.l10n.diveLog_gear_removeSet,
              onDeleted: remove == null ? null : () => remove(id),
            ),
        ],
      ),
    );
  }
}
