import 'package:flutter/material.dart';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/segment_phase.dart';
import 'package:submersion/features/planner/domain/services/segment_chain.dart';
import 'package:submersion/features/planner/presentation/providers/plan_hover.dart';
import 'package:submersion/features/planner/presentation/widgets/setpoint_label.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Room the segment title leaves on its right for the edit and delete
/// buttons that float over the tile.
const double _titleInset = 64;

/// One segment of the plan's list.
class SegmentTile extends StatelessWidget {
  final ResolvedLeg leg;

  /// Elapsed dive time at the end of this leg in the whole minutes the
  /// runtime table prints, taken from a second chain that also carries the
  /// configured gas-switch stop time (#3263), so this matches the computed
  /// deco schedule's RT column even when [leg]'s own runtimeSeconds, resolved
  /// from the plain authored segments, does not.
  final int runtimeMinutes;

  /// How long the segment is flown: its own time, or the travel when a
  /// rate-split leg's travel outlasts it (#5183).
  final int flownSeconds;

  /// Whether [leg] is a descent that holds at its target for the rest of
  /// its time, read as the bottom with the descent included (#5183).
  final bool bottomWithDescent;
  final bool switchedGas;

  /// The setpoints the loop changes to on this leg, in order (#6017), null
  /// when it keeps the one before.
  final List<double>? setpointChange;
  final UnitFormatter units;
  final int index;
  final bool selected;

  /// Whether another view points at this segment's run time (#5540).
  final bool hovered;

  /// All three null show the segment read-only: no selecting, editing,
  /// deleting or dragging.
  final VoidCallback? onSelect;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  /// What the segment carries of an overhead plan's route, under the
  /// subtitle.
  final Widget? details;

  const SegmentTile({
    super.key,
    required this.leg,
    required this.runtimeMinutes,
    required this.flownSeconds,
    this.bottomWithDescent = false,
    required this.switchedGas,
    this.setpointChange,
    required this.units,
    required this.index,
    required this.selected,
    this.hovered = false,
    this.onSelect,
    this.onEdit,
    this.onDelete,
    this.details,
  });

  bool get _readOnly => onEdit == null;

  PlanSegment get segment => leg.segment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Edit/delete are pinned to the tile's top-right corner with a Positioned
    // overlay rather than laid out inside ListTile's title: ListTile centers
    // a custom title widget as one block, so a Row placed there drifted away
    // from the corner instead of landing flush against it. The overlay's
    // right inset matches contentPadding's, so the buttons align with the
    // trailing drag handle below them. The description reserves the same
    // width so it wraps around the buttons instead of under them.
    const compactButton = BoxConstraints.tightFor(width: 28, height: 28);
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.edit, size: 16),
          padding: EdgeInsets.zero,
          constraints: compactButton,
          visualDensity: VisualDensity.compact,
          tooltip: context.l10n.divePlanner_segmentList_editSegment,
          onPressed: onEdit,
        ),
        IconButton(
          icon: const Icon(Icons.delete, size: 16),
          padding: EdgeInsets.zero,
          constraints: compactButton,
          visualDensity: VisualDensity.compact,
          tooltip: context.l10n.divePlanner_segmentList_deleteSegment,
          onPressed: onDelete,
        ),
      ],
    );

    final subtitle = Text(
      _formatSubtitle(context.l10n),
      style: theme.textTheme.bodySmall,
    );

    return Stack(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.only(left: 12, right: 8),
          horizontalTitleGap: 10,
          selected: selected,
          selectedTileColor: theme.colorScheme.primaryContainer.withValues(
            alpha: 0.35,
          ),
          tileColor: hovered ? planHoverFill(theme) : null,
          onTap: onSelect,
          leading: _SegmentIcon(
            phase: bottomWithDescent ? SegmentPhase.level : leg.phase,
          ),
          trailing: _readOnly
              ? null
              : ReorderableDragStartListener(
                  index: index,
                  child: const Icon(Icons.drag_handle, size: 18),
                ),
          title: Padding(
            padding: EdgeInsets.only(right: _readOnly ? 0 : _titleInset),
            child: Text(
              _formatDescription(context.l10n),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          subtitle: details == null
              ? subtitle
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [subtitle, details!],
                ),
        ),
        if (!_readOnly) Positioned(top: 6, right: 8, child: actions),
      ],
    );
  }

  /// Duration, runtime and gas.
  ///
  /// Runtime is the slate's RT column: elapsed dive time at the end of this
  /// leg, so the diver can read off when they leave each depth without adding
  /// the durations up in their head, printed as the runtime table prints it
  /// (#5038).
  String _formatSubtitle(AppLocalizations l10n) {
    final rt = '${l10n.plannerCanvas_table_runtime} $runtimeMinutes\u2032';
    final gas = switchedGas
        ? l10n.divePlanner_segmentList_gasSwitch(
            segment.gasMix.localizedName(l10n),
          )
        : segment.gasMix.localizedName(l10n);
    final duration = segment
        .copyWith(durationSeconds: flownSeconds)
        .durationFormatted;
    final setpoint = [
      for (final bar in setpointChange ?? const <double>[])
        ' • ${l10n.divePlanner_segmentList_setpointChange(formatSetpoint(bar))}',
    ].join();
    return '$duration • $rt • $gas$setpoint';
  }

  /// Format the leg description with proper unit settings.
  ///
  /// Four cases, from the derived phase, where there used to be six from a
  /// declared type. A flat leg reads as the bottom or as a stop depending on
  /// where it sits in the profile, which is the chain's call.
  String _formatDescription(AppLocalizations l10n) {
    final startDepth = units.formatDepth(leg.startDepth);
    final endDepth = units.formatDepth(leg.endDepth);
    final durationMin = leg.durationSeconds ~/ 60;

    if (bottomWithDescent) {
      return l10n.divePlanner_segmentList_bottomWithDescent(
        endDepth,
        durationMin,
      );
    }
    return switch (leg.phase) {
      SegmentPhase.descent => l10n.divePlanner_segmentList_descent(
        startDepth,
        endDepth,
      ),
      SegmentPhase.level => l10n.divePlanner_segmentList_bottom(
        endDepth,
        durationMin,
      ),
      SegmentPhase.ascent => l10n.divePlanner_segmentList_ascent(
        startDepth,
        endDepth,
      ),
      SegmentPhase.stop => l10n.divePlanner_segmentList_deco(
        endDepth,
        durationMin,
      ),
    };
  }
}

class _SegmentIcon extends StatelessWidget {
  final SegmentPhase phase;

  const _SegmentIcon({required this.phase});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final (IconData icon, Color color) = switch (phase) {
      SegmentPhase.descent => (Icons.arrow_downward, Colors.blue),
      SegmentPhase.level => (Icons.horizontal_rule, theme.colorScheme.primary),
      SegmentPhase.ascent => (Icons.arrow_upward, Colors.green),
      SegmentPhase.stop => (Icons.stop_circle, Colors.orange),
    };

    return CircleAvatar(
      backgroundColor: color.withValues(alpha: 0.2),
      child: Icon(icon, color: color, size: 20),
    );
  }
}
