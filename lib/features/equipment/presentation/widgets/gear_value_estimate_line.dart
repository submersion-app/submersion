import 'package:flutter/material.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_value_estimate.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_units.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A catalogue record's name as the estimate lines show it.
String gearEstimateModelName(EquipmentCatalogueRecord record) =>
    '${record.manufacturer} ${record.model}';

/// Under an empty weight or buoyancy in the gear editor: the closest
/// catalogue model's figure and Use (issue #5145). Under a value taken that
/// way: the model it came from, so it reads as an estimate until the diver
/// types their own. Shows nothing when there is neither.
class GearValueEstimateLine extends StatelessWidget {
  const GearValueEstimateLine({
    super.key,
    required this.attrKey,
    required this.units,
    required this.onUse,
    this.offer,
    this.estimatedFrom,
  });

  final String attrKey;
  final UnitFormatter units;

  /// The estimate to offer for the empty field, if any.
  final GearValueEstimate? offer;

  /// The model the field's current value was estimated from, if it was.
  final String? estimatedFrom;

  final void Function(GearValueEstimate estimate) onUse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (offer case final estimate?) {
      final shown = formatAttributeValue(
        EquipmentAttribute.curated(
          equipmentId: '',
          key: attrKey,
          valueNum: estimate.value,
        ),
        EquipmentAttributeCatalog.defFor(attrKey),
        units,
        l10n,
      );
      return Padding(
        key: ValueKey('gear-estimate-offer-$attrKey'),
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(
              l10n.equipment_estimate_offer(
                shown,
                gearEstimateModelName(estimate.source),
              ),
              style: style,
            ),
            TextButton(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () => onUse(estimate),
              child: Text(l10n.equipment_estimate_use),
            ),
          ],
        ),
      );
    }
    if (estimatedFrom case final model?) {
      return Padding(
        key: ValueKey('gear-estimate-source-$attrKey'),
        padding: const EdgeInsets.only(top: 4),
        child: Text(l10n.equipment_estimate_source(model), style: style),
      );
    }
    return const SizedBox.shrink();
  }
}
