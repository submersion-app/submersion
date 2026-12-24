import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_units.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Says that a regulator set still stores first-stage values of its own,
/// which nothing uses, and offers to move them (issue #5807), except in a
/// view-only browser. They can come from before the set had a first stage,
/// an import or an older version.
class FirstStageSpecsNotice extends StatelessWidget {
  const FirstStageSpecsNotice({
    super.key,
    required this.set,
    required this.units,
    required this.onMove,
  });

  final EquipmentItem set;
  final UnitFormatter units;
  final VoidCallback onMove;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final details = [
      for (final attr in firstStageSpecsOf(set))
        '${attributeLabel(l10n, attr.key)}: '
            '${formatAttributeValue(attr, EquipmentAttributeCatalog.defFor(attr.key), units, l10n)}',
    ].join(' · ');
    return Container(
      margin: const EdgeInsets.symmetric(vertical: Spacing.s8),
      padding: const EdgeInsets.all(Spacing.s12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(Radii.r8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: scheme.onSecondaryContainer),
          const SizedBox(width: Spacing.s8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.equipment_firstStage_ownDetails(details),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                if (offersLogbookChanges) ...[
                  const SizedBox(height: Spacing.s8),
                  // A filled button of its own, so it reads on the container.
                  FilledButton(
                    key: const ValueKey('first-stage-move'),
                    onPressed: onMove,
                    child: Text(l10n.equipment_firstStage_move),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
