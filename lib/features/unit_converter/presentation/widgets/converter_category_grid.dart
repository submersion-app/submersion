import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/unit_converter/domain/converter_category.dart';
import 'package:submersion/features/unit_converter/presentation/unit_converter_labels.dart';

/// Every category of the converter at once, three to a row, so a diver sees
/// what it can convert without scrolling a row of chips sideways.
class ConverterCategoryGrid extends StatelessWidget {
  const ConverterCategoryGrid({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final ConverterCategory selected;
  final ValueChanged<ConverterCategory> onSelected;

  static const int _perRow = 3;

  @override
  Widget build(BuildContext context) {
    const categories = ConverterCategory.values;
    return Column(
      spacing: Spacing.s8,
      children: [
        for (var start = 0; start < categories.length; start += _perRow)
          // One height per row, so a name that wraps to two lines (German
          // at large text) does not leave its neighbours short.
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Spacing.s8,
              children: [
                for (final c in categories.skip(start).take(_perRow))
                  Expanded(
                    child: ConverterCategoryTile(
                      category: c,
                      selected: c == selected,
                      onTap: () => onSelected(c),
                    ),
                  ),
              ],
            ),
          ),
      ],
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
  });

  final ConverterCategory category;
  final bool selected;
  final VoidCallback onTap;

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
            padding: const EdgeInsets.symmetric(
              horizontal: Spacing.s4,
              vertical: Spacing.s8,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: Spacing.s4,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    converterCategoryIcon(category),
                    color: foreground,
                  ),
                ),
                Text(
                  converterCategoryLabel(context, category),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: foreground,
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
