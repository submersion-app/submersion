import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The colours of a category bar list with no pie (dive types, #3048; the
/// diver's own roles, #4409), taken in order.
const kDistributionBarColors = [
  Color(0xFF42A5F5), // blue.shade400
  Color(0xFF26A69A), // teal.shade400
  Color(0xFFFFA726), // orange.shade400
  Color(0xFFAB47BC), // purple.shade400
  Color(0xFF66BB6A), // green.shade400
  Color(0xFFEF5350), // red.shade400
  Color(0xFF5C6BC0), // indigo.shade400
  Color(0xFFFFCA28), // amber.shade400
];

/// One row of the bar list that replaced the separate pie legend + full-list
/// combination below each pie (issue #3074): a label, a bar whose length is
/// proportional to [fraction], and the same "count • duration" trailing text
/// the old `ListTile` rows showed. [color] is the caller's `_depthColors`
/// entry for a depth bucket, so the bar matches its pie slice, or its
/// `_typeColors` entry for a dive type, which has no pie (issue #3048).
class DistributionBarRow extends StatelessWidget {
  final String label;
  final int count;
  final int? totalDurationSeconds;
  final Color color;

  /// 0-1 share of the largest visible bucket/type. Floored well above zero
  /// so a bucket that is tiny next to the largest one (e.g. 1 dive out of
  /// 407) still renders a visible sliver instead of vanishing -- the same
  /// failure mode this bar list replaced the pie's legend for.
  final double fraction;
  final Key? fillKey;

  /// Set to open the dives behind the row in one tap (issue #3805).
  final VoidCallback? onTap;

  /// Replaces the "count • duration" text, for a list whose rows count
  /// something else beside the dives (the roles of others, #5581).
  final String? trailingText;

  /// A second line under the bar, for a figure that would not fit beside
  /// the trailing text on a phone (the people of a role, #5581).
  final String? secondLine;

  /// The label column's width; [secondLine] starts where the bar does.
  static const double _labelWidth = 88;

  const DistributionBarRow({
    super.key,
    required this.label,
    required this.count,
    required this.totalDurationSeconds,
    required this.color,
    required this.fraction,
    this.fillKey,
    this.onTap,
    this.trailingText,
    this.secondLine,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final duration = Duration(seconds: totalDurationSeconds ?? 0);
    final trailing =
        trailingText ??
        '${l10n.insights_filterBar_diveCount(count)} • '
            '${duration.inHours}h ${duration.inMinutes % 60}m';

    final row = Row(
      children: [
        SizedBox(
          width: _labelWidth,
          child: Text(
            label,
            style: theme.textTheme.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SizedBox(
            height: 14,
            child: FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: fraction.clamp(0.03, 1.0),
              child: Container(
                key: fillKey,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            trailing,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        if (onTap != null) const Icon(Icons.chevron_right, size: 16),
      ],
    );
    final second = secondLine;
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
      child: second == null
          ? row
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                row,
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: _labelWidth + Spacing.s8,
                  ),
                  child: Text(
                    second,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
    );

    return Semantics(
      label: second == null
          ? '$label, $trailing'
          : '$label, $trailing, $second',
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}
