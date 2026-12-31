import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart';
import 'package:submersion/features/planner/domain/services/plan_setpoint_changes.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/presentation/providers/plan_hover.dart';
import 'package:submersion/features/planner/presentation/widgets/setpoint_label.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// A plan's deco schedule as the slate's runtime table: depth, duration,
/// runtime, gas, ppO2 and END for each line. In the editor a stop row opens
/// its minimum-time dialog; with [editable] false (a logged dive's plan,
/// shown as it was) it reads only, and [stopMinimums] marks the stops that
/// plan held to a minimum.
class PlanRuntimeTable extends ConsumerWidget {
  const PlanRuntimeTable({
    super.key,
    required this.outcome,
    required this.units,
    this.editable = true,
    this.stopMinimums,
    this.sharesHover = true,
  });

  final PlanOutcome outcome;
  final UnitFormatter units;
  final bool editable;

  /// The plan's stop minimums; null reads the editor's.
  final Map<int, int>? stopMinimums;

  /// Whether the lines join the shared hover of the plan being edited
  /// (#5540). A table of another plan, such as a logged dive's, stays out:
  /// its times are not the editor's.
  final bool sharesHover;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final lines = scheduleLines(outcome.schedule);
    final stopMinimums =
        this.stopMinimums ?? ref.watch(divePlanNotifierProvider).stopMinimums;
    final noDeco = Text(
      l10n.plannerCanvas_results_noDeco,
      style: theme.textTheme.bodyMedium,
    );
    if (lines.isEmpty) return noDeco;

    final headerStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.outline,
    );
    final glyphStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.outline,
    );
    // The gas column repeats on every line (not just the switch) so a diver
    // reading a single row never has to scroll up to see what they are
    // breathing; a switch still stands out via switchStyle below.
    final switchStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w600,
    );

    Widget cell(String text, {TextStyle? style, int flex = 1}) => Expanded(
      flex: flex,
      child: Text(text, style: style ?? theme.textTheme.bodyMedium),
    );
    Widget glyph(String text) =>
        SizedBox(width: 20, child: Text(text, style: glyphStyle));
    final marks = _routeMarks(lines);
    // The setpoint a line changes to, on a CCR loop (#6017).
    final setpoints = setpointChangesByRow(
      outcome.schedule,
      outcome.setpointChanges,
    );

    return Column(
      children: [
        if (!outcome.owesDecompression)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: noDeco,
            ),
          ),
        Row(
          children: [
            glyph(''),
            cell(l10n.plannerCanvas_table_depth, style: headerStyle),
            cell(l10n.plannerCanvas_table_duration, style: headerStyle),
            cell(l10n.plannerCanvas_table_runtime, style: headerStyle),
            cell(l10n.plannerCanvas_table_gas, style: headerStyle, flex: 2),
            cell(l10n.plannerCanvas_table_ppO2, style: headerStyle),
            cell(l10n.plannerCanvas_table_end, style: headerStyle),
          ],
        ),
        const Divider(height: 12),
        for (final (i, line) in lines.indexed) ...[
          // Each line stands for its stretch of run time, from the end of
          // the line before it, in the shared hover (#5540).
          _hoverable(
            start: i == 0 ? 0 : lines[i - 1].row.runtimeSeconds,
            end: line.row.runtimeSeconds,
            builder: (context, hovered) => DecoratedBox(
              decoration: BoxDecoration(
                color: hovered ? planHoverFill(Theme.of(context)) : null,
              ),
              child: _buildLineRow(
                context,
                ref,
                line,
                stopMinimums,
                cell,
                glyph,
                switchStyle,
                setpoint: setpoints[i],
              ),
            ),
          ),
          for (final (n, mark) in (marks[i] ?? const <_RouteMark>[]).indexed)
            _buildMarkRow(context, mark, cell, position: n),
        ],
      ],
    );
  }

  /// [builder] in the shared hover for the stretch from [start] to [end],
  /// or never lit when this table [sharesHover] not.
  Widget _hoverable({
    required int start,
    required int end,
    required Widget Function(BuildContext context, bool hovered) builder,
  }) {
    if (!sharesHover) return Builder(builder: (c) => builder(c, false));
    return PlanHoverTarget(start: start, end: end, builder: builder);
  }

  /// The overhead route's junctions, bends and turn under the line each
  /// falls in, by line index (#5540): where the team changes direction, as
  /// the sketch shows it. A point on the boundary of two lines goes under
  /// the one it ends; [_markSlackSeconds] absorbs the rounding between the
  /// route's clock and the schedule's.
  Map<int, List<_RouteMark>> _routeMarks(List<ScheduleLine> lines) {
    final overhead = outcome.overhead;
    if (overhead == null || overhead.route.wayIn.isEmpty) return const {};
    final marks = <int, List<_RouteMark>>{};
    void put(_RouteMark mark) {
      var at = lines.indexWhere(
        (l) => l.row.runtimeSeconds >= mark.seconds - _markSlackSeconds,
      );
      if (at < 0) at = lines.length - 1;
      marks.putIfAbsent(at, () => []).add(mark);
    }

    for (final w in overhead.route.waypoints) {
      put(_RouteMark(seconds: w.seconds, waypoint: w));
    }
    put(
      _RouteMark(
        seconds: overhead.turnSeconds,
        turn: true,
        pastTurn: overhead.pastTurn,
      ),
    );
    for (final list in marks.values) {
      list.sort((a, b) => a.seconds.compareTo(b.seconds));
    }
    return marks;
  }

  /// [position] is the mark's place under its line: two marks of one kind
  /// can fall on the same second, where the exit passes both ends of a
  /// passage with nothing swum in it, and each row needs a key of its own.
  Widget _buildMarkRow(
    BuildContext context,
    _RouteMark mark,
    Widget Function(String, {TextStyle? style, int flex}) cell, {
    required int position,
  }) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final color = mark.pastTurn
        ? StatusColors.of(context).alert.accent
        : mark.turn
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    final style = theme.textTheme.labelMedium?.copyWith(color: color);
    final waypoint = mark.waypoint;
    final (icon, label) = switch (waypoint) {
      null => (Icons.close, l10n.plannerOverhead_sketch_turn),
      RouteWaypoint(kind: RouteWaypointKind.junction) => (
        Icons.call_split,
        l10n.plannerOverhead_marker_junctionChip(waypoint.label),
      ),
      RouteWaypoint(kind: RouteWaypointKind.bend) => (
        Icons.turn_right,
        switch (waypoint.headingDeg) {
          final heading? => l10n.plannerOverhead_marker_bendChip(
            heading.round().toString(),
          ),
          null => l10n.plannerOverhead_marker_bend,
        },
      ),
    };
    return Padding(
      key: ValueKey(
        'planRouteMark-${waypoint?.kind.name ?? 'turn'}-${mark.seconds}'
        '${position == 0 ? '' : '-$position'}',
      ),
      padding: const EdgeInsets.symmetric(vertical: Spacing.s2),
      child: Row(
        children: [
          SizedBox(
            width: Spacing.s20,
            child: Icon(icon, size: Spacing.s16, color: color),
          ),
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: style,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // Whole minutes passed, as the result card and slate print the
          // turn.
          cell('${(mark.seconds / 60).floor()}′', style: style),
          const Spacer(flex: 4),
        ],
      ),
    );
  }

  Widget _buildLineRow(
    BuildContext context,
    WidgetRef ref,
    ScheduleLine line,
    Map<int, int> stopMinimums,
    Widget Function(String, {TextStyle? style, int flex}) cell,
    Widget Function(String) glyph,
    TextStyle? switchStyle, {
    double? setpoint,
  }) {
    final isStop = line.row.kind == PlanScheduleRowKind.stop;
    final stopDepth = line.row.depthMeters.round();
    final hasMinimum = isStop && (stopMinimums[stopDepth] ?? 0) > 0;
    final theme = Theme.of(context);

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          glyph(scheduleRowGlyph(line.row.kind)),
          cell(units.formatDepth(line.row.depthMeters, decimals: 0)),
          cell(
            line.durationLabel('′'),
            style: hasMinimum
                ? theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  )
                : null,
          ),
          cell('${line.runtimeMinutes}′'),
          if (hasMinimum)
            const Padding(
              padding: EdgeInsets.only(right: 4),
              child: Icon(Icons.push_pin, size: 14),
            ),
          cell(
            GasMix(
              o2: line.row.gasFO2 * 100,
              he: line.row.gasFHe * 100,
            ).localizedName(context.l10n),
            style: line.row.gasSwitch ? switchStyle : null,
            flex: 2,
          ),
          // A setpoint change is marked in the ppO2 it changes, as a gas
          // switch is in the gas. A line whose ppO2 does not show the new
          // setpoint (a computed ascent, read at its deeper end) names it
          // under the ppO2, so a narrow column never breaks it mid-label.
          cell(
            setpoint == null || ppO2ShowsSetpoint(line.row.ppO2, setpoint)
                ? line.row.ppO2.toStringAsFixed(2)
                : '${line.row.ppO2.toStringAsFixed(2)}\n'
                      '${setpointFlagLabel(context.l10n, setpoint)}',
            style: setpoint != null ? switchStyle : null,
          ),
          cell(units.formatDepth(line.row.endMeters, decimals: 0)),
        ],
      ),
    );

    if (!isStop || !editable) return row;

    return InkWell(
      onTap: () => showDialog<void>(
        context: context,
        builder: (dialogContext) => _StopMinimumDialog(
          stopDepth: stopDepth,
          // The stop's own whole minutes, without the travel its line folds
          // in: the minimum applies to the hold, so a larger number would
          // lengthen the stop when applied unedited. At least 1, as a stop
          // can last seconds (#5929) and 0 clears the minimum.
          currentMinutes: math.max(1, line.row.durationSeconds ~/ 60),
          currentMinimumSeconds: stopMinimums[stopDepth],
          depthLabel: units.formatDepth(stopDepth.toDouble(), decimals: 0),
        ),
      ),
      child: row,
    );
  }
}

/// How far, in seconds, a route mark may lie past a line's end and still
/// belong under it.
const _markSlackSeconds = 30;

/// A junction or bend of the route ([waypoint]), or the team's [turn], at
/// [seconds] of run time.
class _RouteMark {
  const _RouteMark({
    required this.seconds,
    this.waypoint,
    this.turn = false,
    this.pastTurn = false,
  });

  final int seconds;
  final RouteWaypoint? waypoint;
  final bool turn;

  /// The plan goes on past this turn: flagged as the sketch flags it.
  final bool pastTurn;
}

/// Owns the minutes field so the controller is disposed with the route,
/// after the pop animation, not when [showDialog] first completes.
class _StopMinimumDialog extends ConsumerStatefulWidget {
  const _StopMinimumDialog({
    required this.stopDepth,
    required this.currentMinutes,
    required this.currentMinimumSeconds,
    required this.depthLabel,
  });

  final int stopDepth;
  final int currentMinutes;
  final int? currentMinimumSeconds;
  final String depthLabel;

  @override
  ConsumerState<_StopMinimumDialog> createState() => _StopMinimumDialogState();
}

class _StopMinimumDialogState extends ConsumerState<_StopMinimumDialog> {
  late final TextEditingController _controller;
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    final seed = widget.currentMinimumSeconds != null
        ? (widget.currentMinimumSeconds! / 60).round()
        : widget.currentMinutes;
    _controller = TextEditingController(text: seed.toString());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(
        l10n.plannerCanvas_stopMinimum_dialogTitle(widget.depthLabel),
      ),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          keyboardType: TextInputType.number,
          inputFormatters: numberInputFormatters(),
          validator: numberValidator(context, integer: true),
          decoration: InputDecoration(
            labelText: l10n.plannerCanvas_stopMinimum_minutesLabel,
          ),
        ),
      ),
      actions: [
        if (widget.currentMinimumSeconds != null)
          TextButton(
            onPressed: () {
              ref
                  .read(divePlanNotifierProvider.notifier)
                  .setStopMinimum(widget.stopDepth, null);
              Navigator.of(context).pop();
            },
            child: Text(l10n.plannerCanvas_stopMinimum_clear),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () {
            // "5.5" used to close the dialog as if applied, leaving the deco
            // stop unchanged (#1900).
            if (!_formKey.currentState!.validate()) return;
            final minutes = switch (readNumber(
              _controller.text,
              integer: true,
            )) {
              NumberValue(:final value) => value.toInt(),
              // Blank closes with no change, as before.
              NumberBlank() || NumberInvalid() => null,
            };
            if (minutes != null) {
              // Non-positive is "no minimum": the engine ignores <= 0,
              // so persisting 0 would pin the row with no effect.
              ref
                  .read(divePlanNotifierProvider.notifier)
                  .setStopMinimum(
                    widget.stopDepth,
                    minutes <= 0 ? null : minutes * 60,
                  );
            }
            Navigator.of(context).pop();
          },
          child: Text(l10n.plannerCanvas_stopMinimum_apply),
        ),
      ],
    );
  }
}
