import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';

/// Horizontal bars of counts, one row per category, in the order given
/// (issue #1765).
///
/// For distributions whose categories overlap, such as a dive counted under
/// every type of its site, where a pie's shares would misread. A plain widget
/// rather than a rotated fl_chart `BarChart`, whose axis labels rotate with
/// the bars.
class HorizontalCategoryBarChart extends StatelessWidget {
  const HorizontalCategoryBarChart({
    super.key,
    required this.data,
    this.barColor,
    this.formatCount,
    this.countWidth = 40,
    this.scaleTo,
    this.onRowTap,
    this.labelMaxLines = 1,
  });

  final List<({String label, int count})> data;
  final Color? barColor;

  /// The text beside each bar; the bare count when null. A longer text,
  /// such as a count with its share, needs a wider [countWidth].
  final String Function(int count)? formatCount;

  /// The width of the column the count text is drawn in, kept equal on
  /// every row so the bars share one right edge.
  final double countWidth;

  /// The count a full-width bar stands for; the largest count when null.
  /// Shares of a whole pass the whole, so each bar's length matches its
  /// share.
  final int? scaleTo;

  /// Called with the index in [data] of a tapped row. Null leaves the chart
  /// read-only; when set, every row with dives is a button at the minimum
  /// touch target, with a chevron.
  final void Function(int index)? onRowTap;

  /// How many lines a category label may take before it is cut with an
  /// ellipsis. One keeps every row the same height; a chart whose labels
  /// run to two words, such as Sidemount rebreather (issue #5785), allows
  /// two.
  final int labelMaxLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (data.isEmpty) {
      return SizedBox(
        height: 120,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.bar_chart,
                size: 48,
                color: theme.colorScheme.primary.withValues(alpha: 0.5),
              ),
              const SizedBox(height: 8),
              Text(
                context.l10n.insights_chart_noBarData,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final color = barColor ?? theme.colorScheme.primary;
    final maxCount =
        scaleTo ?? data.map((e) => e.count).reduce((a, b) => a > b ? a : b);

    Widget row(({String label, int count}) item) => Row(
      children: [
        SizedBox(
          width: 120,
          child: Text(
            item.label,
            style: theme.textTheme.bodySmall,
            maxLines: labelMaxLines,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Expanded(
          child: FractionallySizedBox(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: maxCount == 0
                ? 0
                : (item.count / maxCount).clamp(0.0, 1.0),
            child: Container(
              height: 16,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: countWidth,
          // Shrinks a count too long for the column (a large text scale, a
          // 4-digit count with its share) instead of wrapping it onto a
          // second line.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerEnd,
            child: Text(
              _countText(item.count),
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.end,
              maxLines: 1,
            ),
          ),
        ),
        if (onRowTap != null && item.count > 0)
          const Icon(Icons.chevron_right, size: 16),
      ],
    );

    return Semantics(
      label: context.l10n.insights_chart_barSemanticLabel(data.length),
      child: Column(
        children: [
          for (final (index, item) in data.indexed)
            if (onRowTap case final onTap? when item.count > 0)
              Semantics(
                container: true,
                button: true,
                label: context.l10n.insights_chart_barRowSemanticLabel(
                  _countText(item.count),
                  item.label,
                ),
                child: InkWell(
                  onTap: () => onTap(index),
                  borderRadius: BorderRadius.circular(8),
                  child: ExcludeSemantics(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: kMinInteractiveDimension,
                      ),
                      child: row(item),
                    ),
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: row(item),
              ),
        ],
      ),
    );
  }

  String _countText(int count) => formatCount?.call(count) ?? '$count';
}
