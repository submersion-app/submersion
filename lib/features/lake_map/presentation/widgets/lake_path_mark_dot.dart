import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// A marker the diver set on the recording device along a path: its number
/// in a dot centred on the spot.
class LakePathMarkDot extends StatelessWidget {
  const LakePathMarkDot({super.key, required this.label});

  final String label;

  /// Wide enough for the ring to read as a dot around one digit; a longer
  /// number widens it.
  static const double _minSize = 18;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return FractionalTranslation(
      // The view puts a marker's bottom on its spot: half its height down
      // centres it there.
      translation: const Offset(0, 0.5),
      child: Container(
        constraints: const BoxConstraints(
          minWidth: _minSize,
          minHeight: _minSize,
        ),
        padding: const EdgeInsets.symmetric(horizontal: Spacing.s4),
        decoration: ShapeDecoration(
          color: scheme.secondaryContainer,
          shape: StadiumBorder(side: BorderSide(color: scheme.secondary)),
        ),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSecondaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}
