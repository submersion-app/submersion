import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/presentation/overhead/overhead_section.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_toggle_row.dart';

/// The overhead toggle and, once it is on, the Overhead section (issue
/// #5534), for the phone's Plan tab, which has no room for the editor
/// pane's own rows. Nothing on a DPV mission (D14). A locked plan shows
/// its section but takes no input.
class OverheadEditorRows extends ConsumerWidget {
  const OverheadEditorRows({super.key, required this.locked});

  final bool locked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final missionOn = ref.watch(
      divePlanNotifierProvider.select((s) => s.mission != null),
    );
    if (missionOn) return const SizedBox.shrink();
    final overheadOn = ref.watch(
      divePlanNotifierProvider.select(
        (s) => (s.overhead?.enabled ?? false) && s.mode == PlanMode.oc,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!locked) const OverheadToggleRow(),
        if (overheadOn)
          IgnorePointer(ignoring: locked, child: const OverheadSection()),
      ],
    );
  }
}
