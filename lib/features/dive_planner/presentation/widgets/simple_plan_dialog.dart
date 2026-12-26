import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/setup/plan_number_field.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart'
    show resolvedPlanEngineConfigProvider;
import 'package:submersion/l10n/l10n_extension.dart';

/// Simple dialog for creating a basic rectangular dive plan.
///
/// Takes a depth (5-150 m) and a bottom time (up to 120 minutes, or as long as
/// a slower descent and a minute at depth take) counted from leaving the
/// surface, descent included (#5183). The ascent and any stops are computed by
/// the planner.
///
/// A value outside its band is refused in view, never moved to the nearest
/// end of it: that would plan a different dive from the one typed (#6016).
class SimplePlanDialog extends ConsumerStatefulWidget {
  const SimplePlanDialog({super.key});

  @override
  ConsumerState<SimplePlanDialog> createState() => _SimplePlanDialogState();
}

class _SimplePlanDialogState extends ConsumerState<SimplePlanDialog> {
  // What the boxes show, which can be outside the band until corrected.
  double _depth = 18;
  int _bottomTime = 45;

  // Whether a box shows text that is no number. Its value above is then the
  // one from before that text.
  bool _depthUnreadable = false;
  bool _timeUnreadable = false;

  final _depthField = GlobalKey<PlanNumberFieldState>();
  final _timeField = GlobalKey<PlanNumberFieldState>();

  // The band the quick plan covers, in metres and minutes. Anything outside
  // it is a dive that wants real segments rather than a rectangle.
  static const _minDepthMeters = 5.0;
  static const _maxDepthMeters = 150.0;
  static const _maxBottomTime = 120;

  /// The shortest bottom time at [depth], the same rule the deco calculator
  /// applies: the descent at the plan's rate plus a minute at depth.
  int _minBottomTimeAt(double depth) => PlanSegment.minimumBottomMinutes(
    depth: depth,
    descentRate: ref.read(resolvedPlanEngineConfigProvider).descentRate,
  );

  void _create() {
    // Tapping Create on a touch screen leaves focus in whichever box was
    // being edited, so settle both the way leaving them would before reading
    // _depth and _bottomTime.
    _depthField.currentState?.commit();
    _timeField.currentState?.commit();
    ref
        .read(divePlanNotifierProvider.notifier)
        .addSimplePlan(maxDepth: _depth, bottomTimeMinutes: _bottomTime);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final l10n = context.l10n;
    ref.watch(resolvedPlanEngineConfigProvider);

    // Narrowed inward so every whole number the box accepts is inside
    // 5-150 m: 16.4-492.1 ft becomes 17-492 ft, never 16 (4.88 m).
    final minDepth = units.convertDepth(_minDepthMeters).ceil();
    final maxDepth = units.convertDepth(_maxDepthMeters).floor();
    final depth = units.convertDepth(_depth).roundToDouble();
    final depthInBand = depth >= minDepth && depth <= maxDepth;

    // A depth still to be corrected must not put the time out of range too.
    final minTime = _minBottomTimeAt(
      _depth.clamp(_minDepthMeters, _maxDepthMeters),
    );
    // A slow descent to a deep bottom can outlast the usual limit.
    final maxTime = math.max(_maxBottomTime, minTime);
    final timeInBand = _bottomTime >= minTime && _bottomTime <= maxTime;

    final canCreate =
        depthInBand && timeInBand && !_depthUnreadable && !_timeUnreadable;

    return AlertDialog(
      // The keyboard leaves a phone too little height for the whole dialog.
      scrollable: true,
      title: Text(l10n.divePlanner_action_quickPlan),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.divePlanner_quickPlan_subtitle,
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 24),

          // Depth and bottom time as number boxes, on the same two columns
          // as the Setup accordion's rows.
          PlanNumberField(
            key: _depthField,
            label: l10n.divePlanner_quickPlan_depthLabel,
            value: units.convertDepth(_depth),
            hintValue: units.convertDepth(_depth),
            suffixText: units.depthSymbol,
            isInteger: true,
            allowEmpty: false,
            min: minDepth.toDouble(),
            max: maxDepth.toDouble(),
            rangeText: l10n.divePlanner_quickPlan_range(
              minDepth,
              maxDepth,
              units.depthSymbol,
            ),
            outOfRangeText: l10n.divePlanner_quickPlan_outOfRange(
              minDepth,
              maxDepth,
              units.depthSymbol,
            ),
            semanticsLabel: l10n.divePlanner_quickPlan_depthSemantics(
              units.formatDepth(_depth),
            ),
            onUnreadableChanged: (v) => setState(() => _depthUnreadable = v),
            onChanged: (v) {
              if (v == null) return;
              setState(() => _depth = units.depthToMeters(v));
            },
          ),
          PlanNumberField(
            key: _timeField,
            label: l10n.divePlanner_quickPlan_timeLabel,
            value: _bottomTime.toDouble(),
            hintValue: _bottomTime.toDouble(),
            suffixText: l10n.divePlanner_label_minutesUnit,
            isInteger: true,
            allowEmpty: false,
            min: minTime.toDouble(),
            max: maxTime.toDouble(),
            rangeText: l10n.divePlanner_quickPlan_range(
              minTime,
              maxTime,
              l10n.divePlanner_label_minutesUnit,
            ),
            outOfRangeText: l10n.divePlanner_quickPlan_outOfRange(
              minTime,
              maxTime,
              l10n.divePlanner_label_minutesUnit,
            ),
            semanticsLabel: l10n.divePlanner_quickPlan_bottomTimeSemantics(
              _bottomTime,
            ),
            onUnreadableChanged: (v) => setState(() => _timeUnreadable = v),
            onChanged: (v) {
              if (v == null) return;
              setState(() => _bottomTime = v.round());
            },
          ),

          const SizedBox(height: 16),

          // Preview info
          Semantics(
            label: l10n.divePlanner_quickPlan_previewSemantics(
              units.formatDepth(_depth),
              _bottomTime,
            ),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.divePlanner_quickPlan_previewTitle,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  ExcludeSemantics(
                    child: Text(
                      l10n.divePlanner_quickPlan_previewDescent(
                        units.formatDepth(_depth),
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  ExcludeSemantics(
                    child: Text(
                      l10n.divePlanner_quickPlan_previewBottomTime(_bottomTime),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  ExcludeSemantics(
                    child: Text(
                      l10n.divePlanner_quickPlan_previewAscent,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: canCreate ? _create : null,
          child: Text(l10n.divePlanner_quickPlan_create),
        ),
      ],
    );
  }
}
