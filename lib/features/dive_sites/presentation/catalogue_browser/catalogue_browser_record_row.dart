import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_site_display.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/catalogue_kind_glyph.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One record of the site catalogue in a browse list: its kind, its name,
/// where it is and how deep, and whether the diver already has it.
///
/// The row only shows the record. Adding it is on the record's own page.
class CatalogueBrowserRecordRow extends ConsumerWidget {
  const CatalogueBrowserRecordRow({
    super.key,
    required this.record,
    required this.onTap,
    this.isMine = false,
    this.selected = false,
  });

  final CatalogueBrowseRecord record;
  final VoidCallback onTap;

  /// Whether one of the diver's sites stands for this record.
  final bool isMine;

  /// Whether a wide window shows this record beside the list.
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final place = record.place;
    final maxDepth = record.maxDepth;
    final depth = maxDepth == null
        ? null
        : l10n.siteCatalogue_row_maxDepth(catalogueDepth(units, maxDepth));
    final where = place != null && depth != null
        ? l10n.siteCatalogue_row_placeDepth(place, depth)
        : place ?? depth;
    return ListTile(
      selected: selected,
      // Selection is a fill (ui-conventions), as in the gear catalogue.
      selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
      leading: Icon(catalogueKindIcon(record.kind)),
      title: Text(record.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      // The mark is a line of its own, never the trailing widget: a tile
      // lays its trailing out first, and a label there would squeeze the
      // name in a language with longer words.
      subtitle: where == null && !isMine
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (where != null)
                  Text(where, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (isMine) const _MineMark(),
              ],
            ),
      onTap: onTap,
    );
  }
}

/// "In my sites": an icon and the words, so it reads without colour.
class _MineMark extends StatelessWidget {
  const _MineMark();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.check_circle_outline, size: 16, color: color),
        const SizedBox(width: Spacing.s4),
        Flexible(
          child: Text(
            context.l10n.siteCatalogue_inMySites,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
