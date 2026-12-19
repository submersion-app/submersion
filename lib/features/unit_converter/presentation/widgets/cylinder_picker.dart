import 'package:flutter/material.dart';

import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Quick picks of common cylinders, plus an optional Custom choice.
///
/// Chips wrap rather than scroll, so every cylinder stays visible on a phone
/// and the choice reads at a glance.
class CylinderPicker extends StatelessWidget {
  const CylinderPicker({
    super.key,
    required this.selected,
    required this.choices,
    required this.onPreset,
    this.onCustom,
    this.customSelected = false,
  });

  /// The preset the current values describe, or null.
  final TankPreset? selected;
  final List<TankPreset> choices;
  final ValueChanged<TankPreset> onPreset;

  /// Shows a Custom chip when non-null.
  final VoidCallback? onCustom;
  final bool customSelected;

  @override
  Widget build(BuildContext context) {
    final custom = onCustom;
    return Wrap(
      spacing: Spacing.s8,
      runSpacing: Spacing.s8,
      children: [
        for (final preset in choices)
          ChoiceChip(
            label: Text(preset.displayName),
            selected: !customSelected && preset.name == selected?.name,
            onSelected: (_) => onPreset(preset),
          ),
        if (custom != null)
          ChoiceChip(
            label: Text(context.l10n.unitConverter_cylinder_custom),
            selected: customSelected,
            onSelected: (_) => custom(),
          ),
      ],
    );
  }
}
