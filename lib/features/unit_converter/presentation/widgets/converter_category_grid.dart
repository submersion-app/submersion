import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/unit_converter/domain/converter_category.dart';
import 'package:submersion/features/unit_converter/presentation/unit_converter_labels.dart';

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
    // A tile must hold the longest word of any name, so names wrap between
    // words and never inside one. Measured as drawn, through the real text
    // scaler: on Android 14 and later large text scales nonlinearly, so a
    // width scaled like a font size would not track it.
    final style = ConverterCategoryTile.nameStyle(Theme.of(context));
    final scaler = MediaQuery.textScalerOf(context);
    var longestWord = 0.0;
    for (final c in ConverterCategory.values) {
      for (final word in converterCategoryLabel(context, c).split(' ')) {
        final painter = TextPainter(
          text: TextSpan(text: word, style: style),
          textDirection: Directionality.of(context),
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        if (painter.width > longestWord) longestWord = painter.width;
        painter.dispose();
      }
    }
    final minTile =
        longestWord + 2 * ConverterCategoryTile.verticalLayoutPadding + 1;
    // Beside its icon a name has less room than under it. A single column
    // keeps the shorter icon-beside-name tile unless that would break a word
    // the icon-above tile still fits; when neither fits, the shorter one wins.
    final besideWidth =
        longestWord +
        2 * ConverterCategoryTile.horizontalLayoutPadding +
        (IconTheme.of(context).size ?? const IconThemeData.fallback().size!) +
        ConverterCategoryTile.horizontalGap +
        1;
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
                                horizontal:
                                    perRow == 1 &&
                                    (besideWidth <= constraints.maxWidth ||
                                        minTile > constraints.maxWidth),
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

  /// Side padding of a tile with its icon above its name; the grid counts it
  /// when sizing its columns.
  static const double verticalLayoutPadding = Spacing.s4;

  /// Side padding of a tile with its icon beside its name, and the gap
  /// between the two; the grid counts both before choosing that layout.
  static const double horizontalLayoutPadding = Spacing.s12;
  static const double horizontalGap = Spacing.s12;

  /// The style a tile's name is drawn in, before its colour; the grid
  /// measures names with it.
  static TextStyle? nameStyle(ThemeData theme) => theme.textTheme.labelMedium;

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
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: kMinInteractiveDimension,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: horizontal
                    ? horizontalLayoutPadding
                    : verticalLayoutPadding,
                vertical: Spacing.s8,
              ),
              child: Flex(
                direction: horizontal ? Axis.horizontal : Axis.vertical,
                mainAxisAlignment: horizontal
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.center,
                spacing: horizontal ? horizontalGap : Spacing.s4,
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
                      textAlign: horizontal
                          ? TextAlign.start
                          : TextAlign.center,
                      style: nameStyle(theme)?.copyWith(color: foreground),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
