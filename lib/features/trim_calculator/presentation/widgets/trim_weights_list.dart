import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Every weight on the diver in the try-out (issue #5028): lead, cylinders,
/// gear and test items. Each row says whether it sinks or floats and by how
/// much, with where it is carried and, on a spot with sides, which side,
/// both changeable in place. It does what dragging does on the figures, for
/// a screen reader, a keyboard, or a piece another one covers.
class TrimWeightsList extends StatelessWidget {
  const TrimWeightsList({
    super.key,
    required this.controller,
    required this.units,
  });

  final TrimTryoutController controller;
  final UnitFormatter units;

  static ValueKey<String> rowKey(String id) => ValueKey('trim-weight-$id');
  static ValueKey<String> spotKey(String id) =>
      ValueKey('trim-weight-spot-$id');
  static ValueKey<String> sideKey(String id) =>
      ValueKey('trim-weight-side-$id');

  /// From this width the rows run in two columns, so a long rig stays as
  /// short as the cards beside it.
  static const double twoColumnWidth = 640;

  @override
  Widget build(BuildContext context) {
    final elements = controller.scene.elements;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= twoColumnWidth ? 2 : 1;
        final rows = [
          for (var i = 0; i < elements.length; i += columns)
            if (columns == 1)
              _row(context, elements[i])
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _row(context, elements[i])),
                  const SizedBox(width: Spacing.s24),
                  Expanded(
                    child: i + 1 < elements.length
                        ? _row(context, elements[i + 1])
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              rows[i],
            ],
          ],
        );
      },
    );
  }

  Widget _row(BuildContext context, TrimElement e) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final kg = trimShownKg(e.totalSinkKg);
    final amount = units.formatWeight(kg.abs());
    final pull = kg < 0
        ? l10n.trim_weights_floats(amount)
        : l10n.trim_weights_sinks(amount);
    final spot = trimSpotLabelFor(e, l10n);
    return Padding(
      key: rowKey(e.id),
      padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  trimElementName(e, l10n),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              const SizedBox(width: Spacing.s8),
              Text(
                pull,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: Spacing.s4),
          Wrap(
            spacing: Spacing.s8,
            runSpacing: Spacing.s4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (controller.canMove(e))
                _spotButton(context, e, spot)
              else
                Text(
                  spot,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              if (e.spot.sided) _sideToggle(context, e),
            ],
          ),
        ],
      ),
    );
  }

  Widget _spotButton(BuildContext context, TrimElement e, String spot) {
    final l10n = context.l10n;
    return PopupMenuButton<TrimSpot>(
      key: spotKey(e.id),
      tooltip: l10n.trim_tryout_moveTo,
      initialValue: e.spot,
      onSelected: (s) => controller.move(e.id, s),
      itemBuilder: (context) => [
        for (final s in controller.spotsFor(e))
          PopupMenuItem(value: s, child: Text(s.label(l10n))),
      ],
      child: IgnorePointer(
        child: OutlinedButton.icon(
          onPressed: () {},
          style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
          icon: const Icon(Icons.arrow_drop_down),
          iconAlignment: IconAlignment.end,
          label: Text(spot),
        ),
      ),
    );
  }

  /// Left, Split and Right for lead and test items; Left and Right for gear,
  /// which is carried on one side. Gear logged with no side has neither
  /// chosen until one is picked.
  Widget _sideToggle(BuildContext context, TrimElement e) {
    final l10n = context.l10n;
    final split = controller.canSplit(e);
    return Semantics(
      label: l10n.trim_weights_side,
      child: SegmentedButton<TrimLateral>(
        key: sideKey(e.id),
        showSelectedIcon: false,
        emptySelectionAllowed: !split,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [
          ButtonSegment(
            value: TrimLateral.left,
            label: Text(l10n.diveLog_weight_side_left),
          ),
          if (split)
            ButtonSegment(
              value: TrimLateral.centre,
              label: Text(l10n.trim_side_split),
            ),
          ButtonSegment(
            value: TrimLateral.right,
            label: Text(l10n.diveLog_weight_side_right),
          ),
        ],
        selected: {if (split || e.lateral != TrimLateral.centre) e.lateral},
        onSelectionChanged: (s) {
          if (s.isNotEmpty) controller.setSide(e.id, s.single);
        },
      ),
    );
  }
}
