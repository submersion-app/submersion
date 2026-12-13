import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_style.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

import 'package:submersion/shared/widgets/record_list_card.dart';

/// One track entry's row, shared by [GpsTrackListTile] and
/// [NavTrackListRow] so both kinds of entry in the Tracks list look and
/// react like a dive entry: a flat row with a divider below it, the shared
/// selection fill while it is highlighted, a chevron at its end, and the
/// shared row padding (issue #5542). [builder] returns the entry's
/// [ListTile] and receives the row's text colours for anything the tile
/// theme does not reach, such as the stat row's accent.
///
/// The tile's `selected` stays the split layout's live pick alone: that is
/// what tells assistive technology the entry is picked, which the entry
/// merely last opened is not, and [highlighted]'s fill marks both. The fill
/// is all that shows the pick, so a selected tile paints the same as any
/// other: its title, subtitle and icons share the row's `selectedColor`,
/// and the tile gives its title [RecordCardColors.primaryText] itself.
class TrackListCard extends StatelessWidget {
  const TrackListCard({
    super.key,
    required this.highlighted,
    required this.onTap,
    required this.builder,
  });

  /// The test handle on the row's surface, which carries its fill.
  static const Key surfaceKey = ValueKey('track_list_row_surface');

  /// Filled: the split layout's live pick, or the entry last opened.
  final bool highlighted;

  final VoidCallback onTap;
  final Widget Function(RecordCardColors colors) builder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fill = highlighted
        ? recordCardSelectionFill(theme.colorScheme)
        : null;
    final colors = RecordCardColors.forFill(theme.colorScheme, fill);
    return Semantics(
      button: true,
      child: Material(
        key: surfaceKey,
        color: fill ?? Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: theme.colorScheme.outlineVariant,
                  width: EntityListItemStyle.dividerThickness,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: Spacing.s16),
              child: RecordListChevronRow(
                chevronColor: colors.secondaryText,
                child: ListTileTheme.merge(
                  contentPadding: const EdgeInsetsDirectional.only(
                    start: Spacing.s16,
                  ),
                  // A tile without its own onTap reads as disabled to its
                  // mouse region and shows the basic cursor over the row's
                  // click one.
                  mouseCursor: const WidgetStatePropertyAll(
                    SystemMouseCursors.click,
                  ),
                  // The shared row's title and subtitle roles.
                  titleTextStyle: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.primaryText,
                  ),
                  subtitleTextStyle: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.secondaryText,
                  ),
                  iconColor: colors.secondaryText,
                  selectedColor: colors.secondaryText,
                  child: builder(colors),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
