import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Which side a piece is carried on (issue #5249): Left, Split, Right for a
/// weight, or Left and Right alone for gear, which is never split. Every
/// choice is in sight, where a dropdown hid two of the three.
class TrimSideSwitch extends StatelessWidget {
  const TrimSideSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.canSplit = true,
  });

  /// The side chosen; null for gear logged with no side, until one is.
  final TrimLateral? value;
  final ValueChanged<TrimLateral> onChanged;

  /// Whether Split (half on each side) is offered.
  final bool canSplit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sides = [
      (TrimLateral.left, l10n.diveLog_weight_side_left),
      if (canSplit) (TrimLateral.centre, l10n.trim_side_split),
      (TrimLateral.right, l10n.diveLog_weight_side_right),
    ];
    final chosen = sides.any((s) => s.$1 == value) ? value : null;
    return SegmentedButton<TrimLateral>(
      showSelectedIcon: false,
      emptySelectionAllowed: true,
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      segments: [
        for (final (side, label) in sides)
          ButtonSegment(
            value: side,
            // A long word at large text is cut with an ellipsis, never
            // clipped, and named in full on hover or a long press.
            tooltip: label,
            label: Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      selected: {?chosen},
      onSelectionChanged: (picked) {
        // Tapping the chosen side again leaves it chosen.
        if (picked.isNotEmpty) onChanged(picked.single);
      },
    );
  }
}
