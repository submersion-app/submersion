import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_colors.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_style.dart';

/// One figure on a row's stats line: an icon and its pre-formatted text,
/// such as a dive count or a depth already in the diver's units.
class EntityListStat {
  const EntityListStat({
    required this.text,
    this.icon,
    this.tooltip,
    this.muted = false,
  });

  /// Null draws the text alone, for a field that has no icon.
  final IconData? icon;
  final String text;

  /// A longer description, shown on hover and read by screen readers.
  final String? tooltip;

  /// Drawn in the quiet secondary colour, for a placeholder such as "--"
  /// where the record has no value.
  final bool muted;
}

/// Draws an [EntityListStat] in the row's accent colour.
class EntityListStatView extends StatelessWidget {
  const EntityListStatView({super.key, required this.stat});

  final EntityListStat stat;

  @override
  Widget build(BuildContext context) {
    final colors = EntityListItemColors.of(context);
    final color = stat.muted ? colors.secondaryText : colors.accent;
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: color, fontWeight: FontWeight.w600);
    final view = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (stat.icon case final icon?) ...[
          ExcludeSemantics(
            child: Icon(
              icon,
              size: EntityListItemStyle.statIconSize,
              color: color,
            ),
          ),
          const SizedBox(width: Spacing.s4),
        ],
        Flexible(
          child: Text(
            stat.text,
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            softWrap: false,
          ),
        ),
      ],
    );
    final tooltip = stat.tooltip;
    return tooltip == null ? view : Tooltip(message: tooltip, child: view);
  }
}
