import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The width a legend row gives its swatch, so the texts line up.
const double _swatchWidth = 28;

/// One record layer's block in the Insights map's legend (issue #6086): the
/// layer's name, a row per mark it draws, and notes for what it counted
/// but could not place.
class MapLegendBlock extends StatelessWidget {
  const MapLegendBlock({
    super.key,
    required this.title,
    this.rows = const [],
    this.notes = const [],
    this.trailing,
  });

  final String title;

  /// A mark as it is drawn on the map, and what it stands for.
  final List<(Widget swatch, String text)> rows;
  final List<String> notes;

  /// Anything else under the notes (a retry button).
  final Widget? trailing;

  /// A layer's block for the state of its data: the block [data] builds;
  /// the "None in this view" note when [isEmpty], so a diver who switched
  /// the layer on is not left wondering whether it worked; the failure
  /// with a retry on error; and the title alone while it loads.
  static Widget async<T>({
    required String title,
    required AsyncValue<T> value,
    required bool Function(T value) isEmpty,
    required MapLegendBlock Function(T value) data,
    required VoidCallback onRetry,
  }) => _AsyncLegendBlock<T>(
    title: title,
    value: value,
    isEmpty: isEmpty,
    data: data,
    onRetry: onRetry,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final muted = textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: textTheme.labelMedium),
        for (final (swatch, text) in rows)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: _swatchWidth,
                  child: Center(child: swatch),
                ),
                const SizedBox(width: Spacing.s8),
                Flexible(child: Text(text, style: textTheme.bodySmall)),
              ],
            ),
          ),
        for (final note in notes)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s4),
            child: Text(note, style: muted),
          ),
        ?trailing,
      ],
    );
  }
}

class _AsyncLegendBlock<T> extends StatelessWidget {
  const _AsyncLegendBlock({
    super.key,
    required this.title,
    required this.value,
    required this.isEmpty,
    required this.data,
    required this.onRetry,
  });

  final String title;
  final AsyncValue<T> value;
  final bool Function(T value) isEmpty;
  final MapLegendBlock Function(T value) data;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (value.hasValue) {
      final loaded = value.requireValue;
      return isEmpty(loaded)
          ? MapLegendBlock(title: title, notes: [l10n.insights_map_legend_none])
          : data(loaded);
    }
    if (value.hasError) {
      return MapLegendBlock(
        title: title,
        notes: [l10n.insights_map_legend_loadFailed],
        trailing: TextButton(
          onPressed: onRetry,
          child: Text(l10n.diveLog_error_retry),
        ),
      );
    }
    return MapLegendBlock(title: title);
  }
}
