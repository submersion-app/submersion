import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/domain/trim_lead_row.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_fit_dropdown.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_panel_row.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_side_switch.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_weight_field.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The pockets a weight can be carried in, in the order Carried in offers
/// them.
const kTrimWeightSpots = [
  TrimSpot.hipPockets,
  TrimSpot.trimPockets,
  TrimSpot.waist,
  TrimSpot.backplate,
  TrimSpot.ankles,
  TrimSpot.thigh,
  TrimSpot.chestClip,
];

/// Weights (issue #5249): a row per weight, its amount a field to type in,
/// with labelled Carried in and, for a pocket with sides, Side. The heading
/// gives the total and, From your gear, the weight the diver's history
/// suggests ([suggestedKg]). Tapping a row picks that weight on the divers.
class TrimWeightsSection extends StatelessWidget {
  const TrimWeightsSection({
    super.key,
    required this.controller,
    required this.units,
    this.suggestedKg,
  });

  final TrimTryoutController controller;
  final UnitFormatter units;
  final double? suggestedKg;

  static ValueKey<String> rowKey(String id) => ValueKey('trim-weight-$id');
  static ValueKey<String> fieldKey(String id) =>
      ValueKey('trim-weight-field-$id');
  static ValueKey<String> spotKey(String id) =>
      ValueKey('trim-weight-spot-$id');
  static ValueKey<String> sideKey(String id) =>
      ValueKey('trim-weight-side-$id');
  static ValueKey<String> removeKey(String id) =>
      ValueKey('trim-weight-remove-$id');
  static const addKey = ValueKey('trim-weight-add');

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => _section(context),
  );

  Widget _section(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final rows = controller.leadRows;
    final suggested = suggestedKg;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TrimPanelHeading(
          title: l10n.trim_weights_title,
          trailing: l10n.trim_lead_total(
            units.formatWeight(trimShownKg(controller.leadTotalKg)),
          ),
        ),
        if (suggested != null)
          Text(
            l10n.trim_lead_need(units.formatWeight(trimShownKg(suggested))),
            style: muted,
          ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
            child: Text(l10n.trim_weights_none, style: muted),
          ),
        for (final row in rows) _row(context, row),
        const SizedBox(height: Spacing.s8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: addKey,
            onPressed: controller.addLeadRow,
            icon: const Icon(Icons.add),
            label: Text(l10n.trim_lead_add),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, TrimLeadRow row) {
    final l10n = context.l10n;
    final spots = [
      ...kTrimWeightSpots,
      if (!kTrimWeightSpots.contains(row.spot)) row.spot,
    ];
    return TrimPanelRow(
      key: rowKey(row.id),
      selected: controller.selectedId == row.id,
      onTap: () => controller.select(row.id),
      name: trimElementName(row.toElement(), l10n),
      trailing: [
        TrimWeightField(
          key: fieldKey(row.id),
          kg: row.kg,
          units: units,
          label: l10n.trim_lead_weight,
          onChanged: (kg) => controller.setLeadKg(row.id, kg),
        ),
        IconButton(
          key: removeKey(row.id),
          tooltip: l10n.trim_lead_remove,
          visualDensity: VisualDensity.compact,
          onPressed: () => controller.removeLeadRow(row.id),
          icon: const Icon(Icons.close),
        ),
      ],
      controls: [
        TrimLabelled(
          label: l10n.trim_lead_carriedIn,
          child: TrimFitDropdown<TrimSpot>(
            key: spotKey(row.id),
            value: row.spot,
            onChanged: (s) => controller.setLeadSpot(row.id, s),
            choices: [for (final s in spots) (s, s.label(l10n))],
          ),
        ),
        if (row.spot.sided)
          TrimLabelled(
            label: l10n.trim_lead_side,
            child: TrimSideSwitch(
              key: sideKey(row.id),
              value: row.lateral,
              onChanged: (side) => controller.setLeadSide(row.id, side),
            ),
          ),
      ],
    );
  }
}
