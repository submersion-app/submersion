import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_dependency.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_units.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row_group.dart';

/// The connection, ports and ratings of one first stage of a regulator set,
/// read only, under a heading that opens the first stage's own page, where
/// they are changed (issue #5807).
class FirstStageSpecsBlock extends StatelessWidget {
  const FirstStageSpecsBlock({
    super.key,
    required this.stage,
    required this.units,
  });

  final EquipmentItem stage;
  final UnitFormatter units;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rows = [
      for (final attr in firstStageSpecsOf(stage))
        if (EquipmentAttributeCatalog.defFor(attr.key) case final def?)
          if (attributeDependencyMet(def, stage.attrText))
            DetailRow.text(
              label: attributeLabel(l10n, attr.key),
              value: formatAttributeValue(attr, def, units, l10n),
              valueStyle: theme.textTheme.bodyMedium,
            ),
    ];
    return Container(
      key: ValueKey('first-stage-block-${stage.id}'),
      margin: const EdgeInsets.symmetric(vertical: Spacing.s8),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(Radii.r8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Its own node: the Details card merges its rows into one, which
          // would give this link no tap of its own.
          Semantics(
            container: true,
            button: true,
            child: InkWell(
              onTap: () => context.push('/equipment/${stage.id}'),
              borderRadius: BorderRadius.circular(Radii.r8),
              child: Padding(
                padding: const EdgeInsets.all(Spacing.s12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.equipment_firstStage_from(stage.name),
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: Spacing.s8),
                    Icon(Icons.chevron_right, color: scheme.primary),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: Spacing.s12,
              end: Spacing.s12,
              bottom: Spacing.s8,
            ),
            child: rows.isEmpty
                ? Text(
                    l10n.equipment_firstStage_empty,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                : DetailRowGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: rows,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
