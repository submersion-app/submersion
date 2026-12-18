import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/unit_converter/domain/converter_category.dart';
import 'package:submersion/features/unit_converter/presentation/unit_converter_labels.dart';

/// The narrowest a tile may be at normal text size before the grid drops a
/// column. Off the spacing scale on purpose: it is the reading width of the
/// longest one-word category name, so names wrap between words and never
/// inside one.
const double kConverterCategoryTileMinWidth = 104;

/// Every category of the converter at once, so a diver sees what it can
/// convert without scrolling a row of chips sideways: three to a row, fewer
/// as large text widens the names, and one per row (icon beside name) at the
/// largest sizes.
class ConverterCategoryGrid extends StatelessWidget {
  const ConverterCategoryGrid({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final ConverterCategory selected;
  final ValueChanged<ConverterCategory> onSelected;

  static const int _maxPerRow = 3;

  @override
  Widget build(BuildContext context) {
    final minTile = MediaQuery.textScalerOf(
      context,
    ).scale(kConverterCategoryTileMinWidth);
    return LayoutBuilder(
      builder: (context, constraints) {
        final fit =
            ((constraints.maxWidth + Spacing.s8) / (minTile + Spacing.s8))
                .floor();
        final perRow = fit.clamp(1, _maxPerRow);
        const categories = ConverterCategory.values;
        return Column(
          spacing: Spacing.s8,
          children: [
            for (var start = 0; start < categories.length; start += perRow)
              // One height per row, so a name that wraps does not leave its
              // neighbours short.
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: Spacing.s8,
                  children: [
                    for (var i = start; i < start + perRow; i++)
                      Expanded(
                        // A short last row keeps the tiles' width.
                        child: i < categories.length
                            ? ConverterCategoryTile(
                                category: categories[i],
                                selected: categories[i] == selected,
                                horizontal: perRow == 1,
                                onTap: () => onSelected(categories[i]),
                              )
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// One category of [ConverterCategoryGrid]: its icon above its name. The
/// selected one is filled, as selection is across the app.
class ConverterCategoryTile extends StatelessWidget {
  const ConverterCategoryTile({
    super.key,
    required this.category,
    required this.selected,
    required this.onTap,
    this.horizontal = false,
  });

  final ConverterCategory category;
  final bool selected;
  final VoidCallback onTap;

  /// Icon beside the name rather than above it, for a grid one tile wide.
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = selected
        ? scheme.onPrimaryContainer
        : scheme.onSurfaceVariant;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.r12),
      side: selected
          ? BorderSide.none
          : BorderSide(color: scheme.outlineVariant),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontal ? Spacing.s12 : Spacing.s4,
              vertical: Spacing.s8,
            ),
            child: Flex(
              direction: horizontal ? Axis.horizontal : Axis.vertical,
              mainAxisAlignment: horizontal
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              spacing: horizontal ? Spacing.s12 : Spacing.s4,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    converterCategoryIcon(category),
                    color: foreground,
                  ),
                ),
                Flexible(
                  child: Text(
                    converterCategoryLabel(context, category),
                    textAlign: horizontal ? TextAlign.start : TextAlign.center,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
