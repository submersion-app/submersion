import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/domain/trim_lead_row.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_fit_dropdown.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_panel_row.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_side_switch.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_test_item_form.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Gear (issue #5249): every item that is not a weight row, as worn, saying
/// whether it sinks or floats. Gear on a spot with sides swaps Left and
/// Right; cylinders and the rest show where they are. Items too light to
/// trim anyone ([trimIsNamed]) sit behind one row that opens in place. Try
/// an item adds a test item, which moves like a weight and can be removed.
class TrimGearSection extends StatefulWidget {
  const TrimGearSection({
    super.key,
    required this.controller,
    required this.units,
  });

  final TrimTryoutController controller;
  final UnitFormatter units;

  static ValueKey<String> rowKey(String id) => ValueKey('trim-gear-$id');
  static ValueKey<String> spotKey(String id) => ValueKey('trim-gear-spot-$id');
  static ValueKey<String> sideKey(String id) => ValueKey('trim-gear-side-$id');
  static ValueKey<String> removeKey(String id) =>
      ValueKey('trim-gear-remove-$id');
  // Not 'trim-gear-<word>': a row's key is 'trim-gear-<element id>'.
  static const lightKey = ValueKey('trim-gear:light-items');
  static const tryKey = ValueKey('trim-gear:try');

  @override
  State<TrimGearSection> createState() => _TrimGearSectionState();
}

class _TrimGearSectionState extends State<TrimGearSection> {
  bool _lightOpen = false;
  bool _trying = false;

  TrimTryoutController get _c => widget.controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) => _section(context),
  );

  Widget _section(BuildContext context) {
    final l10n = context.l10n;
    final items = [
      for (final e in _c.scene.elements)
        if (!TrimLeadRow.standsFor(e)) e,
    ];
    final named = [
      for (final e in items)
        if (trimIsNamed(e)) e,
    ];
    final light = [
      for (final e in items)
        if (!trimIsNamed(e)) e,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TrimPanelHeading(title: l10n.trim_gear_heading),
        for (final e in named) _row(context, e),
        if (light.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: TrimGearSection.lightKey,
              onPressed: () => setState(() => _lightOpen = !_lightOpen),
              icon: Icon(_lightOpen ? Icons.expand_less : Icons.expand_more),
              label: Text(l10n.trim_gear_light(light.length)),
            ),
          ),
        // Open, or a light item was picked on a diver: show where it is.
        if (_lightOpen || light.any((e) => e.id == _c.selectedId))
          for (final e in light) _row(context, e),
        const SizedBox(height: Spacing.s8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: TrimGearSection.tryKey,
            onPressed: () => setState(() => _trying = !_trying),
            icon: Icon(_trying ? Icons.close : Icons.add),
            label: Text(l10n.trim_gear_try),
          ),
        ),
        if (_trying) ...[
          const SizedBox(height: Spacing.s8),
          TrimTestItemForm(units: widget.units, onAdd: _c.addTestItem),
        ],
      ],
    );
  }

  Widget _row(BuildContext context, TrimElement e) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final kg = trimShownKg(e.totalSinkKg);
    final amount = widget.units.formatWeight(kg.abs());
    final floats = kg < 0;
    final isTest = e.kind == TrimElementKind.test;
    final where = Text(
      trimSpotLabelFor(e, l10n),
      style: theme.textTheme.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    );
    return TrimPanelRow(
      key: TrimGearSection.rowKey(e.id),
      selected: _c.selectedId == e.id,
      onTap: () => _c.select(e.id),
      name: trimElementName(e, l10n),
      // The words say it; the colour is a second cue.
      reading: floats
          ? l10n.trim_weights_floats(amount)
          : l10n.trim_weights_sinks(amount),
      readingColor: floats ? scheme.tertiary : scheme.onSurfaceVariant,
      trailing: [
        if (isTest)
          IconButton(
            key: TrimGearSection.removeKey(e.id),
            tooltip: l10n.trim_gear_removeTest,
            visualDensity: VisualDensity.compact,
            onPressed: () => _c.removeTestItem(e.id),
            icon: const Icon(Icons.close),
          ),
      ],
      controls: [
        if (_c.canMove(e))
          TrimLabelled(
            label: l10n.trim_lead_carriedIn,
            child: TrimFitDropdown<TrimSpot>(
              key: TrimGearSection.spotKey(e.id),
              value: e.spot,
              onChanged: (s) => _c.move(e.id, s),
              choices: [for (final s in _c.spotsFor(e)) (s, s.label(l10n))],
            ),
          )
        else
          where,
        if (e.spot.sided && e.kind != TrimElementKind.tank)
          TrimLabelled(
            label: l10n.trim_lead_side,
            child: TrimSideSwitch(
              key: TrimGearSection.sideKey(e.id),
              canSplit: _c.canSplit(e),
              // Gear logged with no side has none chosen until one is.
              value: _c.canSplit(e) || e.lateral != TrimLateral.centre
                  ? e.lateral
                  : null,
              onChanged: (side) => _c.setSide(e.id, side),
            ),
          ),
      ],
    );
  }
}
