import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A small count of fills (issue #6093) with a button on each side: how many
/// a cylinder took from a card, or how many were used off the log.
class FillCountStepper extends StatelessWidget {
  const FillCountStepper({
    super.key,
    required this.value,
    required this.min,
    required this.onChanged,
    this.disabledReason,
  });

  final int value;

  /// The lowest count; the minus button is disabled at it.
  final int min;

  /// Null while the count cannot be changed.
  final ValueChanged<int>? onChanged;

  /// Why the count cannot be changed, said by both buttons in place of what
  /// they do.
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final onChanged = this.onChanged;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.remove_circle_outline),
          tooltip: disabledReason ?? l10n.equipment_fillCard_removeFill,
          onPressed: onChanged != null && value > min
              ? () => onChanged(value - 1)
              : null,
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: Spacing.s24),
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        IconButton(
          icon: const Icon(Icons.add_circle_outline),
          tooltip: disabledReason ?? l10n.equipment_fillCard_addFill,
          onPressed: onChanged == null ? null : () => onChanged(value + 1),
        ),
      ],
    );
  }
}
