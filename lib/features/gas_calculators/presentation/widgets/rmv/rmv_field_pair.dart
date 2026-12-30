import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';

/// Two fields side by side, or stacked where half the width would cut their
/// labels short: a phone in a long language, or large text.
class RmvFieldPair extends StatelessWidget {
  const RmvFieldPair({super.key, required this.first, required this.second});

  final Widget first;
  final Widget second;

  /// The narrowest width, at normal text size, that holds two labelled fields.
  static const double _sideBySideWidth = 380;

  @override
  Widget build(BuildContext context) {
    // Scaled by how much the label text grows, not as if 380 were a font
    // size: Android 14 and later scale large text nonlinearly, and a size
    // near 380 barely moves while the labels nearly double.
    final labelSize =
        Theme.of(context).textTheme.bodyLarge?.fontSize ?? kDefaultFontSize;
    final growth =
        MediaQuery.textScalerOf(context).scale(labelSize) / labelSize;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _sideBySideWidth * growth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Spacing.s12,
            children: [first, second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Spacing.s12,
          children: [
            Expanded(child: first),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}
