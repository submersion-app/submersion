import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/weight_planner/presentation/providers/plan_rig_provider.dart';
import 'package:submersion/features/weight_planner/presentation/widgets/plan_rig_profile_fields.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// The planned dive's max depth and bottom time (issue #5028), on the shared
/// planning rig. The thumb and label follow a drag live; the rig, and so the
/// model, changes only when the drag ends.
class PlanRigProfileSliders extends ConsumerStatefulWidget {
  const PlanRigProfileSliders({super.key});

  static const depthKey = ValueKey('plan-rig-depth');
  static const bottomKey = ValueKey('plan-rig-bottom');

  @override
  ConsumerState<PlanRigProfileSliders> createState() =>
      _PlanRigProfileSlidersState();
}

class _PlanRigProfileSlidersState extends ConsumerState<PlanRigProfileSliders> {
  double? _depthDraft;
  int? _bottomDraft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final rig = ref.watch(planRigNotifierProvider);
    final notifier = ref.read(planRigNotifierProvider.notifier);
    final depth = _depthDraft ?? rig.maxDepthM;
    final bottom = _bottomDraft ?? rig.bottomMinutes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${l10n.diveLog_detail_stat_maxDepth}: ${units.formatDepth(depth)}',
          style: theme.textTheme.bodySmall,
        ),
        Slider(
          key: PlanRigProfileSliders.depthKey,
          value: depth.clamp(
            PlanRigProfileFields.minDepthM,
            PlanRigProfileFields.maxDepthM,
          ),
          min: PlanRigProfileFields.minDepthM,
          max: PlanRigProfileFields.maxDepthM,
          divisions:
              (PlanRigProfileFields.maxDepthM - PlanRigProfileFields.minDepthM)
                  .round(),
          onChanged: AppHaptics.of(context).slider(
            (v) => setState(() => _depthDraft = v),
            min: PlanRigProfileFields.minDepthM,
            max: PlanRigProfileFields.maxDepthM,
            stepped: true,
          ),
          onChangeEnd: (v) {
            setState(() => _depthDraft = null);
            notifier.setMaxDepth(v);
          },
        ),
        Text(
          '${l10n.diveLog_detail_stat_bottomTime}: '
          '${l10n.diveLog_sources_minutes(bottom)}',
          style: theme.textTheme.bodySmall,
        ),
        Slider(
          key: PlanRigProfileSliders.bottomKey,
          value: bottom.toDouble().clamp(
            PlanRigProfileFields.minMinutes.toDouble(),
            PlanRigProfileFields.maxMinutes.toDouble(),
          ),
          min: PlanRigProfileFields.minMinutes.toDouble(),
          max: PlanRigProfileFields.maxMinutes.toDouble(),
          divisions:
              PlanRigProfileFields.maxMinutes - PlanRigProfileFields.minMinutes,
          onChanged: AppHaptics.of(context).slider(
            (v) => setState(() => _bottomDraft = v.round()),
            min: PlanRigProfileFields.minMinutes.toDouble(),
            max: PlanRigProfileFields.maxMinutes.toDouble(),
            stepped: true,
          ),
          onChangeEnd: (v) {
            setState(() => _bottomDraft = null);
            notifier.setBottomMinutes(v.round());
          },
        ),
      ],
    );
  }
}
