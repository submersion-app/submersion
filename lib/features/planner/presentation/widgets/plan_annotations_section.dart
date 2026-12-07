import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/plan_annotation.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_annotation_display.dart';
import 'package:submersion/features/planner/presentation/widgets/plan_annotation_editing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Notes section of Plan Setup (issue #3533): every note on the plan in
/// runtime order, each opening its editor, and a button that adds one at the
/// end of the planned segments. A locked plan lists its notes read-only.
class PlanAnnotationsSection extends ConsumerWidget {
  const PlanAnnotationsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final annotations = ref.watch(
      divePlanNotifierProvider.select((s) => s.annotations),
    );
    final locked = ref.watch(planLockedProvider);
    final units = ref.watch(unitFormatterProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (annotations.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
            child: Text(
              l10n.planAnnotation_section_empty,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        for (final annotation in annotations)
          ListTile(
            key: ValueKey('planAnnotation_row_${annotation.id}'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(planAnnotationIconData(annotation.icon)),
            title: Text(
              annotation.tag,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              [
                l10n.planAnnotation_list_subtitle(
                  units.formatDepth(annotation.depthMeters, decimals: 0),
                  formatPlanRuntime(annotation.runtimeSeconds),
                ),
                if (annotation.description.isNotEmpty) annotation.description,
              ].join('\n'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: locked ? null : const Icon(Icons.edit_outlined),
            onTap: locked
                ? null
                : () => editPlanAnnotation(context, ref, existing: annotation),
          ),
        if (!locked)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('planAnnotation_add'),
              onPressed: () {
                final (seconds, depth) = planAnnotationDefaultPoint(
                  ref.read(divePlanNotifierProvider),
                );
                editPlanAnnotation(
                  context,
                  ref,
                  seconds: seconds,
                  depthMeters: depth,
                );
              },
              icon: const Icon(Icons.add),
              label: Text(l10n.planAnnotation_action_add),
            ),
          ),
      ],
    );
  }
}
