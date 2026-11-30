import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/domain/trim_lead_row.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_section_card.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The pockets a lead weight can be carried in, in the order Carried in
/// offers them.
const kTrimLeadSpots = [
  TrimSpot.hipPockets,
  TrimSpot.trimPockets,
  TrimSpot.waist,
  TrimSpot.backplate,
  TrimSpot.ankles,
  TrimSpot.thigh,
  TrimSpot.chestClip,
];

/// Your lead (issue #5028): a row per weight, each with labelled Weight,
/// Carried in and, for a pocket with sides, Side; Add a weight below. The
/// header gives the total and, From your gear, the lead the diver's history
/// suggests ([suggestedKg]).
class TrimLeadCard extends StatelessWidget {
  const TrimLeadCard({
    super.key,
    required this.controller,
    required this.units,
    this.suggestedKg,
  });

  final TrimTryoutController controller;
  final UnitFormatter units;
  final double? suggestedKg;

  static ValueKey<String> rowKey(String id) => ValueKey('trim-lead-$id');
  static ValueKey<String> minusKey(String id) =>
      ValueKey('trim-lead-minus-$id');
  static ValueKey<String> plusKey(String id) => ValueKey('trim-lead-plus-$id');
  static ValueKey<String> spotKey(String id) => ValueKey('trim-lead-spot-$id');
  static ValueKey<String> sideKey(String id) => ValueKey('trim-lead-side-$id');
  static ValueKey<String> removeKey(String id) =>
      ValueKey('trim-lead-remove-$id');
  static const addKey = ValueKey('trim-lead-add');

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => _card(context),
  );

  Widget _card(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final rows = controller.leadRows;
    final suggested = suggestedKg;
    return TrimSectionCard(
      icon: Icons.fitness_center,
      title: l10n.trim_lead_title,
      trailing: Text(
        l10n.trim_lead_total(
          units.formatWeight(trimShownKg(controller.leadTotalKg)),
        ),
        style: theme.textTheme.labelLarge,
      ),
      help: [
        if (suggested != null)
          l10n.trim_lead_need(units.formatWeight(trimShownKg(suggested))),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: Spacing.s24),
            _row(context, rows[i]),
          ],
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
      ),
    );
  }

  Widget _row(BuildContext context, TrimLeadRow row) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final step = trimLeadStepKg(units);
    final spots = [
      ...kTrimLeadSpots,
      if (!kTrimLeadSpots.contains(row.spot)) row.spot,
    ];
    return Column(
      key: rowKey(row.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                trimElementName(row.toElement(), l10n),
                style: theme.textTheme.titleSmall,
              ),
            ),
            IconButton(
              key: removeKey(row.id),
              tooltip: l10n.trim_lead_remove,
              visualDensity: VisualDensity.compact,
              onPressed: () => controller.removeLeadRow(row.id),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        Wrap(
          spacing: Spacing.s16,
          runSpacing: Spacing.s8,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            _Labelled(
              label: l10n.trim_lead_weight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton.outlined(
                    key: minusKey(row.id),
                    visualDensity: VisualDensity.compact,
                    onPressed: row.kg <= 0
                        ? null
                        : () => controller.setLeadKg(row.id, row.kg - step),
                    icon: const Icon(Icons.remove),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Spacing.s8),
                    child: Text(
                      units.formatWeight(trimShownKg(row.kg)),
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                  IconButton.outlined(
                    key: plusKey(row.id),
                    visualDensity: VisualDensity.compact,
                    onPressed: () =>
                        controller.setLeadKg(row.id, row.kg + step),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
            _Labelled(
              label: l10n.trim_lead_carriedIn,
              child: DropdownButton<TrimSpot>(
                key: spotKey(row.id),
                value: row.spot,
                isDense: true,
                onChanged: (s) {
                  if (s != null) controller.setLeadSpot(row.id, s);
                },
                items: [
                  for (final s in spots)
                    DropdownMenuItem(value: s, child: Text(s.label(l10n))),
                ],
              ),
            ),
            if (row.spot.sided)
              _Labelled(
                label: l10n.trim_lead_side,
                child: DropdownButton<TrimLateral>(
                  key: sideKey(row.id),
                  value: row.lateral,
                  isDense: true,
                  onChanged: (side) {
                    if (side != null) controller.setLeadSide(row.id, side);
                  },
                  items: [
                    DropdownMenuItem(
                      value: TrimLateral.left,
                      child: Text(l10n.diveLog_weight_side_left),
                    ),
                    DropdownMenuItem(
                      value: TrimLateral.right,
                      child: Text(l10n.diveLog_weight_side_right),
                    ),
                    DropdownMenuItem(
                      value: TrimLateral.centre,
                      child: Text(l10n.trim_lead_splitEvenly),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// A control with the name of what it sets above it.
class _Labelled extends StatelessWidget {
  const _Labelled({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: Spacing.s4),
        child,
      ],
    );
  }
}
