import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/core/utils/minutes_seconds.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_resolver.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_route_actions.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_units.dart';
import 'package:submersion/features/planner/presentation/providers/plan_hover.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// How a current along the direction swum reads: "20 m/min against me".
String overheadCurrentText(
  AppLocalizations l10n,
  OverheadUnits units,
  double againstMetersPerMinute,
) => againstMetersPerMinute == 0
    ? l10n.plannerOverhead_current_none
    : againstMetersPerMinute > 0
    ? l10n.plannerOverhead_current_againstValue(
        units.current(againstMetersPerMinute),
      )
    : l10n.plannerOverhead_current_withValue(
        units.current(-againstMetersPerMinute),
      );

/// "T1 reached", or "Back at T1" when the name was used before and the row
/// closes a loop (issue #6156).
class OverheadJunctionTile extends ConsumerWidget {
  const OverheadJunctionTile({
    super.key,
    required this.junction,
    required this.closesLoop,
    required this.index,
  });

  final RouteJunction junction;
  final bool closesLoop;

  /// The row's place in the list, for its drag handle.
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return ListTile(
      key: Key('overheadJunction-${junction.id}'),
      dense: true,
      contentPadding: const EdgeInsets.only(
        left: Spacing.s12,
        right: Spacing.s8,
      ),
      horizontalTitleGap: _titleGap,
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.secondaryContainer,
        child: Icon(
          closesLoop ? Icons.sync : Icons.call_split,
          size: Spacing.s20,
          color: theme.colorScheme.onSecondaryContainer,
        ),
      ),
      title: Text(
        closesLoop
            ? l10n.plannerOverhead_t_rowBack(junction.label)
            : l10n.plannerOverhead_t_row(junction.label),
        style: theme.textTheme.titleSmall,
      ),
      onTap: () => editOverheadJunction(context, ref, junction),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.edit, size: Spacing.s16),
            visualDensity: VisualDensity.compact,
            tooltip: l10n.plannerOverhead_t_edit,
            onPressed: () => editOverheadJunction(context, ref, junction),
          ),
          IconButton(
            icon: const Icon(Icons.delete, size: Spacing.s16),
            visualDensity: VisualDensity.compact,
            tooltip: l10n.plannerOverhead_t_delete,
            onPressed: () => removeOverheadJunction(context, ref, junction),
          ),
          ReorderableDragStartListener(
            index: index,
            child: const Icon(Icons.drag_handle, size: _dragHandleSize),
          ),
        ],
      ),
    );
  }

  /// The segment tile's drag handle, so the two line up in one list.
  static const double _dragHandleSize = 18;

  /// The segment tile's gap between icon and title, for the same reason.
  static const double _titleGap = 10;
}

/// The way back the planner swims before a segment that starts at a T:
/// greyed, and never edited. It lights with the other times the team is in
/// the passages it runs through.
class OverheadReturnRow extends StatelessWidget {
  const OverheadReturnRow({
    super.key,
    required this.label,
    required this.span,
    this.passageSpans = const {},
  });

  final String label;
  final PlanHoverRange span;
  final Map<int, List<PlanHoverRange>> passageSpans;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final duration = formatMinutesSeconds(span.end - span.start);
    return PlanHoverTarget(
      start: span.start,
      end: span.end,
      related: planPassageMoments(passageSpans, span.start, span.end),
      builder: (_, hovered) => Container(
        color: hovered ? planHoverFill(theme) : null,
        padding: const EdgeInsets.fromLTRB(
          Spacing.s24,
          Spacing.s4,
          Spacing.s8,
          Spacing.s4,
        ),
        child: Row(
          children: [
            Icon(Icons.u_turn_left, size: Spacing.s16, color: color),
            const SizedBox(width: Spacing.s16),
            Expanded(
              child: Text(
                '${context.l10n.plannerOverhead_marker_turnBackChip(label)}'
                ' • $duration',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: color,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What a segment carries of the route, under its duration: the heading and
/// the current, greyed when taken over from before it, and what the diver
/// still has to look at.
class OverheadSegmentDetails extends ConsumerWidget {
  const OverheadSegmentDetails({
    super.key,
    required this.segmentId,
    required this.route,
    required this.resolved,
    required this.stranded,
    this.blocked = false,
  });

  final String segmentId;
  final SegmentRoute route;
  final ResolvedSegmentRoute resolved;

  /// Whether the segment starts at a T not reached before it.
  final bool stranded;

  /// Whether a current bars the way back to the T the segment starts at, so
  /// the plan carries on from the last point.
  final bool blocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = OverheadUnits(ref.watch(unitFormatterProvider));
    final status = StatusColors.of(context);
    final own = theme.textTheme.bodySmall;
    final taken = own?.copyWith(
      color: theme.colorScheme.outline,
      fontStyle: FontStyle.italic,
    );
    final heading = resolved.headingDeg;
    final against = resolved.againstMetersPerMinute;

    Widget item(IconData icon, String text, TextStyle? style, {Color? color}) =>
        Text.rich(
          TextSpan(
            children: [
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: Spacing.s4),
                  child: Icon(
                    icon,
                    size: Spacing.s12,
                    color: color ?? style?.color,
                  ),
                ),
              ),
              TextSpan(text: text),
            ],
          ),
          style: style,
        );

    final values = [
      if (heading != null)
        item(
          Icons.explore_outlined,
          units.heading(heading),
          route.headingDeg == null ? taken : own,
        ),
      // "No current" is said only where the diver said it.
      if (against != null &&
          (against != 0 || route.againstMetersPerMinute != null))
        item(
          Icons.waves,
          overheadCurrentText(l10n, units, against),
          route.againstMetersPerMinute == null ? taken : own,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (values.isNotEmpty)
          Wrap(spacing: Spacing.s12, runSpacing: Spacing.s2, children: values),
        if (resolved.needsCurrentCheck)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Spacing.s8,
            children: [
              item(
                Icons.help_outline,
                l10n.plannerOverhead_current_check,
                own,
                color: status.warn.accent,
              ),
              TextButton(
                key: Key('overheadCurrentOk-$segmentId'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => confirmOverheadCurrent(ref, segmentId),
                child: Text(l10n.plannerOverhead_current_ok),
              ),
            ],
          ),
        if (stranded)
          item(
            Icons.error_outline,
            l10n.plannerOverhead_start_ignored(route.startsAt ?? ''),
            own,
            color: status.alert.accent,
          )
        else if (blocked) ...[
          item(
            Icons.u_turn_left,
            l10n.plannerOverhead_marker_turnBackChip(route.startsAt ?? ''),
            own,
          ),
          item(
            Icons.error_outline,
            l10n.plannerOverhead_issue_blocked,
            own,
            color: status.alert.accent,
          ),
        ],
      ],
    );
  }
}
