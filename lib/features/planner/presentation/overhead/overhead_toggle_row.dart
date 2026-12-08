import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

/// "Plan as overhead dive" (issue #5534): offered on open circuit without a
/// DPV mission (D13, D14). Switching off keeps the team and markers, so the
/// plan computes exactly as before until it is switched on again.
class OverheadToggleRow extends ConsumerWidget {
  const OverheadToggleRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final on = ref.watch(
      divePlanNotifierProvider.select((s) => s.overhead?.enabled ?? false),
    );
    final allowed = ref.watch(
      divePlanNotifierProvider.select(
        (s) => s.mode == PlanMode.oc && s.mission == null,
      ),
    );
    final notifier = ref.read(divePlanNotifierProvider.notifier);
    final toggle = SwitchListTile(
      key: const Key('overheadToggle'),
      contentPadding: const EdgeInsets.symmetric(horizontal: Spacing.s4),
      title: Row(
        children: [
          Flexible(
            child: Text(
              l10n.plannerOverhead_enable,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          InfoButton(
            title: l10n.plannerOverhead_enable,
            content: (context) => InfoContent(
              title: context.l10n.plannerOverhead_enable,
              summary: context.l10n.info_plannerOverhead_summary,
              howToUse: context.l10n.info_plannerOverhead_howToUse,
            ),
          ),
        ],
      ),
      value: on && allowed,
      // Off open circuit a plan left switched on shows off, and a tap
      // switches it off for good, so it does not come back on a switch back.
      onChanged: allowed
          ? notifier.setOverheadEnabled
          : on
          ? (_) => notifier.setOverheadEnabled(false)
          : null,
    );
    if (allowed || on) return toggle;
    return Tooltip(message: l10n.plannerOverhead_unavailable, child: toggle);
  }
}
