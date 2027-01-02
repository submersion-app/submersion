import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/domain/species_grouping.dart';
import 'package:submersion/features/marine_life/domain/species_rarity.dart';
import 'package:submersion/features/marine_life/presentation/widgets/seen_species_tile.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_card.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_groups_section.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_picture_view.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/collapsible_group_header.dart';
import 'package:submersion/shared/widgets/hold_to_edit/hold_to_edit.dart';

/// The Species page's tiles, grouped (issues #5027, #5905): one grid for no
/// grouping, and stacked sections with pinned, foldable headers for First
/// seen, Trip and Site. It scrolls one way only. In list mode every
/// grouping is stacked sections of rows.
class SpeciesGroupedView extends StatefulWidget {
  const SpeciesGroupedView({
    super.key,
    required this.groups,
    required this.by,
    required this.grid,
    required this.pictures,
    required this.rarityOf,
    required this.onOpen,
    this.onEdit,
    this.groupEntries = const [],
    this.covers = const {},
    this.header,
    this.selectedId,
  });

  final List<SpeciesGroup> groups;

  /// The groups of animals seen (issue #5692), in one section after the
  /// species whatever [by] is.
  final List<SeenSpecies> groupEntries;
  final SpeciesGroupBy by;
  final bool grid;

  /// The picture of each species; an absent one shows the category tile.
  final Map<String, SpeciesPicture> pictures;
  final SpeciesRarity? Function(SeenSpecies entry) rarityOf;
  final ValueChanged<SeenSpecies> onOpen;

  /// Opens a species for editing when its row or card is held (#5732); null
  /// leaves the rows without the hold.
  final ValueChanged<SeenSpecies>? onEdit;

  /// The newest tagged photo of each species, for list rows.
  final Map<String, MediaItem> covers;

  /// Scrolls above the cards (the life list header and the controls).
  final Widget? header;

  /// The species open beside the list on a wide window, marked as selected.
  final String? selectedId;

  @override
  State<SpeciesGroupedView> createState() => _SpeciesGroupedViewState();
}

class _SpeciesGroupedViewState extends State<SpeciesGroupedView> {
  final Set<String> _collapsed = {};

  @override
  Widget build(BuildContext context) {
    final header = widget.header;
    // Measured here, once, not in each section's layout callback: those
    // rerun on every scroll frame for each section above the viewport, and
    // a diver with hundreds of trips or sites has hundreds of sections.
    final caption = SpeciesCard.captionHeight(context);
    return CustomScrollView(
      slivers: [
        if (header != null) SliverToBoxAdapter(child: header),
        ..._body(context, caption),
        if (widget.groupEntries.isNotEmpty) ...[
          const SliverToBoxAdapter(
            child: SpeciesGroupsHeading(
              key: ValueKey('species_groups_section'),
            ),
          ),
          _entries(widget.groupEntries, const {}, caption),
        ],
        const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
      ],
    );
  }

  List<Widget> _body(BuildContext context, double caption) {
    if (widget.by == SpeciesGroupBy.none) {
      final entries = widget.groups.expand((g) => g.entries).toList();
      return [if (entries.isNotEmpty) _entries(entries, const {}, caption)];
    }
    return [
      for (final group in widget.groups) _section(context, group, caption),
    ];
  }

  String _label(BuildContext context, SpeciesGroup group) {
    final l10n = context.l10n;
    if (group.year != null) return '${group.year}';
    final place = group.place;
    if (place == null) return '';
    if (place.id == null || place.name.trim().isEmpty) {
      return widget.by == SpeciesGroupBy.site
          ? l10n.marineLife_speciesPage_noSite
          : l10n.marineLife_speciesPage_noTrip;
    }
    return place.name;
  }

  Widget _card(SeenSpecies entry, {bool firstSeenHere = false}) => _holdable(
    entry,
    SpeciesCard(
      entry: entry,
      picture: widget.pictures[entry.species.id] ?? const NoPicture(),
      rarity: widget.rarityOf(entry),
      firstSeenHere: firstSeenHere,
      selected: entry.species.id == widget.selectedId,
      onTap: () => widget.onOpen(entry),
    ),
  );

  Widget _holdable(SeenSpecies entry, Widget child) {
    final onEdit = widget.onEdit;
    return HoldToEdit(
      onEdit: onEdit == null || entry.species.id == widget.selectedId
          ? null
          : () => onEdit(entry),
      child: child,
    );
  }

  /// [caption] is [SpeciesCard.captionHeight], measured by [build].
  Widget _entries(
    List<SeenSpecies> entries,
    Set<String> firstSeenHere,
    double caption,
  ) {
    if (!widget.grid) {
      return SliverList.builder(
        itemCount: entries.length,
        itemBuilder: (context, index) {
          final entry = entries[index];
          final picture = widget.pictures[entry.species.id];
          return _holdable(
            entry,
            SeenSpeciesTile(
              entry: entry,
              cover: widget.covers[entry.species.id],
              leading: picture == null || picture is NoPicture
                  ? null
                  : SpeciesPictureView(
                      picture: picture,
                      category: entry.species.category,
                      // The leading thumbnail, in points.
                      targetSize: const Size.square(kSeenSpeciesThumbSize),
                    ),
              selected: entry.species.id == widget.selectedId,
              onTap: () => widget.onOpen(entry),
            ),
          );
        },
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          // As many columns as fit at most kSpeciesCardMaxWidth each, each
          // tile as tall as its picture and name need at this text size.
          final width = constraints.crossAxisExtent;
          final columns = math.max(
            1,
            ((width + 8) / (kSpeciesCardMaxWidth + 8)).ceil(),
          );
          final cell = (width - 8 * (columns - 1)) / columns;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              mainAxisExtent: cell + caption,
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              return _card(
                entry,
                firstSeenHere: firstSeenHere.contains(entry.species.id),
              );
            },
          );
        },
      ),
    );
  }

  Widget _section(BuildContext context, SpeciesGroup group, double caption) {
    final expanded = !_collapsed.contains(group.key);
    final l10n = context.l10n;
    return SliverMainAxisGroup(
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _SectionHeader(
            // A pinned header is one height, so a long trip or site name
            // is shortened to one line rather than wrapping out of it. A
            // screen reader still reads the whole name.
            child: DefaultTextStyle.merge(
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: CollapsibleGroupHeader(
                key: ValueKey('species_section_${group.key}'),
                label: _label(context, group),
                countLabel: l10n.marineLife_speciesPage_speciesCount(
                  group.entries.length,
                ),
                isExpanded: expanded,
                isHeading: true,
                onTap: () => setState(() {
                  if (!_collapsed.remove(group.key)) _collapsed.add(group.key);
                }),
              ),
            ),
            color: Theme.of(context).colorScheme.surface,
            height: math.max(48, MediaQuery.textScalerOf(context).scale(56)),
          ),
        ),
        if (expanded) _entries(group.entries, group.firstSeenHere, caption),
      ],
    );
  }
}

class _SectionHeader extends SliverPersistentHeaderDelegate {
  _SectionHeader({
    required this.child,
    required this.color,
    required this.height,
  });

  final Widget child;
  final Color color;

  /// Grows with the text size, so a large one is not clipped.
  final double height;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => ColoredBox(
    color: color,
    child: Align(alignment: AlignmentDirectional.centerStart, child: child),
  );

  @override
  bool shouldRebuild(_SectionHeader oldDelegate) =>
      oldDelegate.child != child ||
      oldDelegate.color != color ||
      oldDelegate.height != height;
}
