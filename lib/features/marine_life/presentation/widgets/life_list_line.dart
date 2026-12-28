import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/marine_life/domain/life_list_summary.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_summary_pane.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The life list's totals in one line over the Species list (issue #5905):
/// "300 species · 12 new in 2026". With [onTap], a chevron says it opens
/// the life list summary, and [hint] says where it goes to a screen reader
/// and in a pointer tooltip.
class LifeListLine extends StatelessWidget {
  const LifeListLine({
    super.key,
    required this.summary,
    required this.year,
    this.onTap,
    this.hint,
  });

  final LifeListSummary summary;
  final int year;
  final VoidCallback? onTap;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final text = Text(
      // A diver who has logged only groups (issue #5692) has no species to
      // count yet.
      summary.total == 0
          ? l10n.marineLife_speciesPage_lifeListTitle
          : l10n.marineLife_speciesPage_lifeListLine(
              summary.newThisYear,
              l10n.marineLife_speciesPage_speciesCount(summary.total),
              '$year',
            ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleSmall,
    );
    final onTap = this.onTap;
    // The chevron's room is kept even when it is not drawn, so the line is
    // as tall either way and a list under it does not move when the line
    // becomes tappable (a species opened beside it).
    final row = Row(
      children: [
        Flexible(child: text),
        Visibility(
          visible: onTap != null,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: Icon(
            Icons.chevron_right,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    final padded = Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
      child: row,
    );
    if (onTap == null) return padded;
    final hint = this.hint;
    // One node: the line read out as a button, with where it goes.
    final line = MergeSemantics(
      child: Semantics(
        button: true,
        hint: hint,
        child: InkWell(
          key: const ValueKey('species_life_list_line'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.r8),
          child: padded,
        ),
      ),
    );
    if (hint == null) return line;
    return Tooltip(message: hint, excludeFromSemantics: true, child: line);
  }
}

/// The life list summary (totals, growth and newest additions) as a sheet
/// over a phone's Species list. A species opened from it closes the sheet
/// first, then goes to [onOpen].
Future<void> showLifeListSheet(
  BuildContext context, {
  required ValueChanged<String> onOpen,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (sheetContext) => FractionallySizedBox(
    heightFactor: _sheetHeight,
    child: LifeListSummaryPane(
      onOpen: (id) {
        Navigator.of(sheetContext).pop();
        onOpen(id);
      },
    ),
  ),
);

/// How much of the screen the life list sheet takes: room for the growth
/// chart and a few rows of newest additions, with the list still showing
/// above it.
const _sheetHeight = 0.85;
