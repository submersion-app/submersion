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
/// Takes a depth (5-40 m) and a bottom time (5-120 minutes) counted from
/// leaving the surface, descent included (#5183). The ascent and any stops
/// are computed by the planner.
class SimplePlanDialog extends ConsumerStatefulWidget {
  const SimplePlanDialog({super.key});

  @override
  ConsumerState<SimplePlanDialog> createState() => _SimplePlanDialogState();
}

class _SimplePlanDialogState extends ConsumerState<SimplePlanDialog> {
  double _depth = 18;
  int _bottomTime = 45;

  final _depthField = GlobalKey<PlanNumberFieldState>();
  final _timeField = GlobalKey<PlanNumberFieldState>();

  // The band the quick plan covers, in metres and minutes. Anything outside
  // it is a dive that wants real segments rather than a rectangle.
  static const _minDepthMeters = 5.0;
  static const _maxDepthMeters = 40.0;
  static const _minBottomTime = 5.0;
  static const _maxBottomTime = 120.0;

  /// The shortest bottom time at [depth]: the descent comes out of it, so
  /// it must outlast the descent at the plan's rate.
  int _minBottomTimeAt(double depth) => math.max(
    _minBottomTime.toInt(),
    PlanSegment.minimumBottomMinutes(
      depth: depth,
      descentRate: ref.read(resolvedPlanEngineConfigProvider).descentRate,
    ),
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

    return AlertDialog(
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
            // Narrowed inward so every whole number the box accepts is inside
            // 5-40 m: 16.4-131.2 ft becomes 17-131 ft, never 16 (4.88 m).
            min: units.convertDepth(_minDepthMeters).ceilToDouble(),
            max: units.convertDepth(_maxDepthMeters).floorToDouble(),
            semanticsLabel: l10n.divePlanner_quickPlan_depthSemantics(
              units.formatDepth(_depth),
            ),
            onChanged: (v) {
              if (v == null) return;
              setState(() {
                _depth = units.depthToMeters(v);
                _bottomTime = math.max(_bottomTime, _minBottomTimeAt(_depth));
              });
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
            min: _minBottomTimeAt(_depth).toDouble(),
            max: _maxBottomTime,
            semanticsLabel: l10n.divePlanner_quickPlan_bottomTimeSemantics(
              _bottomTime,
            ),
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
          onPressed: _create,
          child: Text(l10n.divePlanner_quickPlan_create),
        ),
      ],
    );
  }
}
