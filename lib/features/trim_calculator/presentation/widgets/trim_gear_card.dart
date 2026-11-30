import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/domain/trim_lead_row.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_section_card.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_test_item_form.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_sliders.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Gear on this rig (issue #5028): every item that is not a lead row, as
/// worn, saying whether it sinks or floats. Gear on a spot with sides swaps
/// between Left and Right; cylinders and the rest show where they are.
/// Test items, added at the foot, move like lead and can be removed. The
/// cylinder height and time sliders sit here with the rig they change.
class TrimGearCard extends StatelessWidget {
  const TrimGearCard({
    super.key,
    required this.controller,
    required this.moments,
    required this.units,
  });

  final TrimTryoutController controller;
  final List<TrimMoment> moments;
  final UnitFormatter units;

  static ValueKey<String> rowKey(String id) => ValueKey('trim-gear-$id');
  static ValueKey<String> spotKey(String id) => ValueKey('trim-gear-spot-$id');
  static ValueKey<String> sideKey(String id) => ValueKey('trim-gear-side-$id');
  static ValueKey<String> removeKey(String id) =>
      ValueKey('trim-gear-remove-$id');

  /// From this width the rows run in two columns, so a long rig stays as
  /// compact as the cards around it.
  static const double twoColumnWidth = 640;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => _card(context),
  );

  Widget _card(BuildContext context) {
    final l10n = context.l10n;
    final items = [
      for (final e in controller.scene.elements)
        if (!TrimLeadRow.standsFor(e)) e,
    ];
    return TrimSectionCard(
      icon: Icons.backpack_outlined,
      title: l10n.trim_gear_title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= twoColumnWidth ? 2 : 1;
              final rows = [
                for (var i = 0; i < items.length; i += columns)
                  if (columns == 1)
                    _row(context, items[i])
                  else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _row(context, items[i])),
                        const SizedBox(width: Spacing.s24),
                        Expanded(
                          child: i + 1 < items.length
                              ? _row(context, items[i + 1])
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
              ];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < rows.length; i++) ...[
                    if (i > 0) const Divider(height: Spacing.s16),
                    rows[i],
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: Spacing.s16),
          TrimTryoutSliders(
            controller: controller,
            moments: moments,
            units: units,
            group: TrimSliderGroup.rig,
          ),
          const SizedBox(height: Spacing.s8),
          TrimTestItemForm(units: units, onAdd: controller.addTestItem),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, TrimElement e) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final kg = trimShownKg(e.totalSinkKg);
    final amount = units.formatWeight(kg.abs());
    final pull = kg < 0
        ? l10n.trim_weights_floats(amount)
        : l10n.trim_weights_sinks(amount);
    final isTest = e.kind == TrimElementKind.test;
    final controls = <Widget>[
      if (controller.canMove(e))
        _labelled(
          context,
          l10n.trim_lead_carriedIn,
          DropdownButton<TrimSpot>(
            key: spotKey(e.id),
            value: e.spot,
            isDense: true,
            onChanged: (s) {
              if (s != null) controller.move(e.id, s);
            },
            items: [
              for (final s in controller.spotsFor(e))
                DropdownMenuItem(value: s, child: Text(s.label(l10n))),
            ],
          ),
        )
      else
        Text(trimSpotLabelFor(e, l10n), style: muted),
      if (e.spot.sided && e.kind != TrimElementKind.tank)
        _labelled(
          context,
          l10n.trim_lead_side,
          DropdownButton<TrimLateral>(
            key: sideKey(e.id),
            // Gear logged with no side has none chosen until one is.
            value: controller.canSplit(e) || e.lateral != TrimLateral.centre
                ? e.lateral
                : null,
            isDense: true,
            onChanged: (side) {
              if (side != null) controller.setSide(e.id, side);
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
              if (controller.canSplit(e))
                DropdownMenuItem(
                  value: TrimLateral.centre,
                  child: Text(l10n.trim_lead_splitEvenly),
                ),
            ],
          ),
        ),
    ];
    return Column(
      key: rowKey(e.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                trimElementName(e, l10n),
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Text(pull, style: muted),
            if (isTest)
              IconButton(
                key: removeKey(e.id),
                tooltip: l10n.trim_gear_removeTest,
                visualDensity: VisualDensity.compact,
                onPressed: () => controller.removeTestItem(e.id),
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        const SizedBox(height: Spacing.s4),
        Wrap(
          spacing: Spacing.s16,
          runSpacing: Spacing.s8,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: controls,
        ),
      ],
    );
  }

  static Widget _labelled(BuildContext context, String label, Widget child) {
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
