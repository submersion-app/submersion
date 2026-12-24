import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/services/dive_figure_inputs.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/equipment/domain/services/assembly_snapshot.dart';
import 'package:submersion/features/equipment/domain/services/equipment_arranger.dart';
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
import 'package:submersion/features/equipment/presentation/widgets/not_owned_badge.dart';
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

  /// The width the type column prefers not to pass. Wide enough for the
  /// common type names on one line at the default text size; a longer
  /// name wraps between its words rather than taking width from the item
  /// names beside it. Off the spacing scale: it is a column width, set by
  /// the labels it holds.
  static const double maxGutterWidth = 104;

  /// The share of the list's width the type column prefers not to pass. On
  /// a phone this is the tighter cap: a long type name wraps there so the
  /// item names, which carry the detail, keep their width.
  static const double maxGutterScreenShare = 0.2;

  /// The least room a row's name must keep beside the type column. A list
  /// where any row would have less, beside its icon and its controls, goes
  /// back to a heading row per type: a name squeezed to a few letters per
  /// line costs more height than the headings it saves (an assembly in the
  /// edit card on a phone, or a large text size). Off the spacing scale: it
  /// is a text measure, about eight characters of a dense row's title.
  static const double minNameWidth = 64;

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

/// The trailing chevron on a read-only row that opens its item.
const double _chevronSize = 20;

/// Hiragana, katakana, CJK ideographs and Hangul: scripts whose text may
/// break between any two characters, unlike a word of spaced script.
final _breaksBetweenCharacters = RegExp(
  r'[\u3040-\u30FF\u3400-\u9FFF\uAC00-\uD7AF\uF900-\uFAFF]',
);

/// Whitespace a line may break at: not before a character that cannot
/// start a line, so "galleggiante /" counts as the one piece it lays out
/// as (UAX 14 keeps a slash, a closing bracket or a stop with the word
/// before it).
final _lineBreakSpace = RegExp(r'\s+(?![/)\]},.:;!?])');

/// The least room ListTile keeps for a trailing widget, gap included,
/// however narrow the widget (its trailing slot is
/// max(width + horizontalTitleGap, 32)).
const double _minTrailingSlot = 32;

/// The service status dot (ServiceIndicatorDensity.dot).
const double _serviceDotSize = 8;

/// The owner's icon in a dense row, as the equipment list's dense rows
/// draw it (issue #5542).
const double _ownerIconSize = 14;

/// How far a part indents under its assembly, per level.
const double _depthIndent = Spacing.s24;

class _DiveGearTreeViewState extends ConsumerState<DiveGearTreeView> {
  final _expanded = <String>{};

  /// The type column's width for a list [listWidth] wide: the widest type
  /// label shown, capped at [DiveGearTreeView.maxGutterWidth] and at
  /// [DiveGearTreeView.maxGutterScreenShare] of the list, but never
  /// narrower than the widest piece of any label that cannot break, so a
  /// name wraps where its script allows and never inside a word
  /// ("Tauchcomputer", "Merülésszámítógép"), while Japanese, Chinese and
  /// Korean, which may break between characters, keep to the cap. Measured
  /// in the style the label renders in, at the diver's text size.
  ///
  /// Null when a label would still need more than
  /// [EquipmentGroupHeader.gutterMaxLines] lines at that width: the list
  /// then shows headings rather than cut a type name short.
  double? _gutterWidth(
    BuildContext context,
    Iterable<EquipmentType> types,
    double listWidth,
  ) {
    final l10n = context.l10n;
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(Theme.of(context).textTheme.labelLarge);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    double measure(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    var widestLabel = 0.0;
    var widestWord = 0.0;
    for (final type in types) {
      final name = type.localizedName(l10n);
      widestLabel = math.max(widestLabel, measure(name));
      for (final word in name.split(_lineBreakSpace)) {
        // A word in Japanese, Chinese or Korean script may break between
        // its characters, so it sets no floor. (TextPainter's
        // minIntrinsicWidth cannot stand in here: it treats a run of
        // katakana as one unbreakable piece, though layout breaks it.)
        if (word.isEmpty || _breaksBetweenCharacters.hasMatch(word)) continue;
        widestWord = math.max(widestWord, measure(word));
      }
    }
    final cap = math.min(
      DiveGearTreeView.maxGutterWidth,
      listWidth * DiveGearTreeView.maxGutterScreenShare,
    );
    final width = math.max(math.min(widestLabel, cap), widestWord);
    final column = width.ceilToDouble();
    for (final type in types) {
      final painter = TextPainter(
        text: TextSpan(text: type.localizedName(l10n), style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: EquipmentGroupHeader.gutterMaxLines,
      )..layout(maxWidth: column);
      final cut = painter.didExceedMaxLines;
      painter.dispose();
      if (cut) return null;
    }
    return column;
  }

  /// The width a row's controls take on its trailing edge, as [_rows]
  /// draws them: the owner's icon, the service dot, the check-in slot, the
  /// update, expand and remove buttons, or the chevron. The dot counts on
  /// every row of a present-tense view, due or not, so a clock coming due
  /// never switches the list's layout.
  double _controlsWidth(
    GearNode node,
    Map<String, AssemblyShortfall> gaps, {
    required int depth,
    required bool multipleDivers,
  }) {
    const button = kMinInteractiveDimension;
    final item = node.link.item;
    final hasParts = node.children.isNotEmpty;
    final remove = hasParts || depth == 0
        ? widget.onRemoveSubtree
        : widget.onRemovePart;
    final owner = showsOwnerChip(
      item,
      widget.ownerReferenceDiverId,
      multipleDivers: multipleDivers,
    );
    return (owner ? _ownerIconSize + Spacing.s4 : 0) +
        (widget.showServiceStatus ? _serviceDotSize : 0) +
        (widget.rowTrailing == null ? 0 : button) +
        (gaps[node.link.item.id] != null && widget.onUpdateAssembly != null
            ? button
            : 0) +
        (hasParts ? button : 0) +
        (remove != null
            ? button
            : widget.onTap != null
            ? _chevronSize
            : 0);
  }

  /// Whether every row, parts included and expanded or not, keeps
  /// [DiveGearTreeView.minNameWidth] for its name beside a type column
  /// [gutter] wide, in a list [listWidth] wide: what ListTile hands its
  /// title once the icon with its gap and the trailing slot with its gap
  /// are laid out. Parts count while folded, so opening an assembly never
  /// switches the list's layout.
  bool _namesFit(
    Iterable<GearNode> nodes,
    Map<String, AssemblyShortfall> gaps, {
    required double gutter,
    required double listWidth,
    required bool multipleDivers,
    int depth = 0,
  }) {
    const leading = _avatarRadius * 2 + Spacing.s12;
    for (final node in nodes) {
      final room =
          listWidth -
          gutter -
          Spacing.s12 -
          _depthIndent * depth -
          leading -
          math.max(
            _controlsWidth(
                  node,
                  gaps,
                  depth: depth,
                  multipleDivers: multipleDivers,
                ) +
                Spacing.s12,
            _minTrailingSlot,
          );
      if (room < DiveGearTreeView.minNameWidth) return false;
      if (!_namesFit(
        node.children,
        gaps,
        gutter: gutter,
        listWidth: listWidth,
        multipleDivers: multipleDivers,
        depth: depth + 1,
      )) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final arrangement = ref.watch(equipmentArrangementProvider);
    final setsById = <String, EquipmentSet>{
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
    final types = [for (final group in groups) ?group.type];
    final multipleDivers = ref.watch(hasMultipleDiversProvider);

    // The equipment card never sits in an IntrinsicHeight pair
    // (kDiveDetailSectionPairs), so it may measure its own width here.
    return LayoutBuilder(
      builder: (context, constraints) {
        final listWidth = constraints.maxWidth;
        final width = types.isEmpty
            ? null
            : _gutterWidth(context, types, listWidth);
        // A grouped list falls back to a heading per type when the column
        // would squeeze a row's name (see DiveGearTreeView.minNameWidth).
        final gutter =
            width != null &&
                (!listWidth.isFinite ||
                    _namesFit(
                      roots,
                      shortfalls,
                      gutter: width,
                      listWidth: listWidth,
                      multipleDivers: multipleDivers,
                    ))
            ? width
            : null;
        return _list(
          context,
          setIds: setIds,
          setsById: setsById,
          groups: groups,
          rootsById: rootsById,
          shortfalls: shortfalls,
          labels: labels,
          gutter: gutter,
          multipleDivers: multipleDivers,
        );
      },
    );
  }

  Widget _list(
    BuildContext context, {
    required List<String> setIds,
    required Map<String, EquipmentSet> setsById,
    required List<EquipmentGroup> groups,
    required Map<String, GearNode> rootsById,
    required Map<String, AssemblyShortfall> shortfalls,
    required Map<String, EquipmentRowLabel> labels,
    required double? gutter,
    required bool multipleDivers,
  }) {
    final l10n = context.l10n;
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
        for (final group in groups) ...[
          if (group.type != null && gutter == null)
            EquipmentGroupHeader(type: group.type!),
          for (final (i, item) in group.items.indexed)
            ..._rows(
              context,
              rootsById[item.id]!,
              depth: 0,
              showType: group.type == null,
              shortfalls: shortfalls,
              labels: labels,
              multipleDivers: multipleDivers,
              // A flat list has no type column; a grouped one names the
              // type beside the group's first row only.
              gutter: group.type == null || gutter == null
                  ? null
                  : (
                      width: gutter,
                      label: i == 0
                          ? EquipmentGroupHeader.gutter(type: group.type!)
                          : null,
                    ),
            ),
        ],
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
    required bool multipleDivers,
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
      // Where a rental came from (issue #3326). An item bought since keeps
      // the text, which then says nothing about it.
      if (item.isNotOwned)
        if (item.borrowedFrom case final from?)
          l10n.equipment_notOwned_from(from),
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
      padding: EdgeInsets.only(left: _depthIndent * depth),
      child: ListTile(
        key: ValueKey('gear-row-${item.id}'),
        dense: true,
        visualDensity: VisualDensity.compact,
        horizontalTitleGap: Spacing.s12,
        // The leading slot is the avatar's own width, as _namesFit counts
        // it, whatever a theme's ListTile default.
        minLeadingWidth: _avatarRadius * 2,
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
        subtitle: _rowSubtitle(subtitleParts, item, muted),
        onTap: widget.onTap == null ? null : () => widget.onTap!(item),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showsOwnerChip(
              item,
              widget.ownerReferenceDiverId,
              multipleDivers: multipleDivers,
            )) ...[
              // The dense row's form, named in its tooltip (issue #5542);
              // _controlsWidth counts its width.
              EquipmentOwnerIcon(ownerId: item.diverId, size: _ownerIconSize),
              const SizedBox(width: Spacing.s4),
            ],
            ServiceStatusIndicatorFor(
              equipmentId: item.id,
              density: ServiceIndicatorDensity.dot,
              enabled: widget.showServiceStatus && !item.isNotOwned,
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
              const Icon(Icons.chevron_right, size: _chevronSize),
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
            multipleDivers: multipleDivers,
            // Parts keep the column, empty, so they indent under their
            // assembly's row rather than under its type.
            gutter: gutter == null ? null : (width: gutter.width, label: null),
          ),
    ];
  }

  /// The row's details, and under them the shared gear note when there is
  /// one (issue #2853). Plain text when there is no note, as before. Gear
  /// not owned leads with its badge (issue #3326): here rather than in the
  /// trailing slot, where it would take its width from the name.
  Widget? _rowSubtitle(
    List<String> parts,
    EquipmentItem item,
    TextStyle? muted,
  ) {
    final note = widget.overlapNote?.call(item.id);
    final text = parts.isEmpty ? null : Text(parts.join(' · '), style: muted);
    final details = item.isNotOwned
        ? Wrap(
            spacing: Spacing.s6,
            runSpacing: Spacing.s2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [const NotOwnedBadge(), ?text],
          )
        : text;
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
